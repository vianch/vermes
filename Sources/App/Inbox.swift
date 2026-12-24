import SwiftUI

@MainActor @Observable
final class Inbox {
  let updates = AppUpdates()
  private let github = GitHub()
  private var schedule = RefreshSchedule()
  private var preferences: Preferences { account.preferences }
  private var returningFromLogin = false
  private(set) var account = AccountSettings(login: "")

  var login: String { preferences.login }
  var interval: RefreshInterval {
    get { schedule.interval }
    set {
      schedule.interval = newValue
      preferences.interval = newValue
    }
  }
  var windowVisible = false
  var showingSettings = false
  var onboarding: Bool { showingSources && preferences.sources == nil }
  var canNavigate: Bool {
    !showingSources && !approving && pendingApproval == nil && !updates.installing
  }
  var directory = Directory()
  var sources = Sources()
  var folder: Folder = .open
  var filters = Filters()
  var snapshot = Snapshot()
  var dismissed: [String: String] = [:]
  var showingSources = false
  var selectedID: String?
  var pendingApproval: PullRequest?
  var lastSync: Date?
  var busy = false
  private(set) var syncing = false
  var approving = false
  var error: String?
  var notice: String?

  func rows(_ section: Folder) -> [PullRequest] {
    snapshot.rows.filter {
      section.includes($0, login: login, teams: sources.teams, dismissed: dismissed)
    }
  }

  func select(_ section: Folder, repository: String = "") {
    folder = section
    filters = Filters(repository: repository)
  }

  private var active: Bool { NSApp.isActive && windowVisible }

  var refreshDelay: TimeInterval {
    // Recheck changes to the selected interval within the shortest available period.
    min(15, max(1, schedule.delay(active: active)))
  }

  func refreshIfDue(returning: Bool = false) async {
    if returningFromLogin && (returning || active) && !busy {
      returningFromLogin = false
      await refresh()
    } else if schedule.due(active: active, returning: returning) {
      await refresh()
    }
  }

  func refresh() async {
    guard !busy, canNavigate else { return }
    busy = true
    syncing = true
    defer {
      busy = false
      syncing = false
    }
    do {
      let user = try await github.login()
      if user != login {
        clear()
        account = AccountSettings(login: user)
        schedule.interval = preferences.interval
        dismissed = preferences.dismissals
        if let saved = preferences.sources {
          sources = saved
        } else {
          let available = await github.directory()
          guard try await github.login() == user else {
            throw Problem("GitHub account changed.")
          }
          directory = available
          sources = .suggested(directory)
          updates.presented = false
          showingSources = true
          showingSettings = true
          return
        }
      }
      let updated = try await github.snapshot(
        login: login, sources: sources, previous: snapshot.rows)
      let previouslyOpen = Set(snapshot.rows.filter { $0.state == .open }.map(\.id))
      let finished = updated.rows.filter { $0.state != .open && previouslyOpen.contains($0.id) }
      if let first = finished.first {
        notice =
          finished.count == 1
          ? "\(first.repo) #\(first.number) was \(first.state.rawValue.lowercased())."
          : "\(finished.count) pull requests were merged or closed. See All activity."
      }
      snapshot = updated
      if let selectedID, !updated.rows.contains(where: { $0.id == selectedID }) {
        self.selectedID = nil
      }
      lastSync = Date()
      error = nil
      schedule.finish(success: true)
      if windowVisible { account.requestInitialAlerts(for: updated.rows) }
      await account.notify(rows: updated.rows, dismissed: dismissed)
    } catch {
      let message = error.localizedDescription.lowercased()
      if (lastSync == nil && preferences.sources == nil)
        || ["401", "bad credentials", "gh auth login", "account changed", "not logged"].contains(
          where: message.contains)
      {
        disconnect()
      }
      self.error = error.localizedDescription
      schedule.finish(success: false)
    }
  }

  private func disconnect() {
    clear()
    showingSources = false
    account = AccountSettings(login: "")
    schedule.interval = .automatic
    sources = Sources()
    dismissed = [:]
  }

  private func clear() {
    directory = Directory()
    snapshot = Snapshot()
    lastSync = nil
    pendingApproval = nil
    selectedID = nil
    notice = nil
    error = nil
    select(.open)
  }

  func editSources() async {
    guard !busy, canNavigate else { return }
    showingSettings = true
    busy = true
    let available = await github.directory()
    guard (try? await github.login()) == login else {
      await reconnect()
      return
    }
    directory = available
    showingSources = showingSettings
    busy = false
  }

  private func reconnect() async {
    disconnect()
    busy = false
    await refresh()
  }

  func save(_ selection: Sources) async {
    guard !busy else { return }
    busy = true
    guard (try? await github.login()) == login else {
      await reconnect()
      return
    }
    busy = false
    let firstSetup = onboarding
    if sources != selection || firstSetup {
      clear()
      sources = selection
      preferences.personalIDs = nil
    }
    preferences.save(selection)
    showingSources = false
    if firstSetup { showingSettings = false }
    await refresh()
  }

  func switchAccount(to user: String) async {
    guard !busy, canNavigate, account.accounts.contains(user), user != login else { return }
    busy = true
    do {
      try await CLI.activate(user)
      await reconnect()
    } catch {
      busy = false
      account.message = error.localizedDescription
    }
  }

  func toggleDismissal(_ pr: PullRequest) {
    dismissed[pr.id] = dismissed[pr.id] == pr.headRefOid ? nil : pr.headRefOid
    preferences.dismissals = dismissed
    selectedID = nil
  }

  func approve(_ pr: PullRequest) async {
    guard !approving, !busy else {
      notice = "Sync in progress. Please confirm again."
      return
    }
    approving = true
    do {
      try await github.approve(pr, login: login)
      notice = "Approved \(pr.repo) #\(pr.number) on GitHub."
    } catch {
      notice =
        "Approval wasn’t confirmed. \(error.localizedDescription) Check GitHub before retrying."
    }
    approving = false
    await refresh()
  }

  func open(_ pr: PullRequest) {
    if let url = pr.url, NSWorkspace.shared.open(url) { return }
    notice = "Couldn’t open this pull request in your browser."
  }

  func launch(_ command: TerminalCommand) {
    let owner = account
    let options = owner.claude
    Task {
      do {
        let shell = try await Task.detached { try command.shell(claude: options) }.value
        guard owner === account else { return }
        try openTerminal(shell)
        if case .signIn = command { returningFromLogin = true }
      } catch {
        guard owner === account else { return }
        if showingSettings {
          account.message = error.localizedDescription
        } else {
          notice = error.localizedDescription
        }
      }
    }
  }

  private func openTerminal(_ command: String) throws {
    let shell =
      command
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
    let source = """
      tell application "Terminal"
          do script "\(shell)"
          activate
      end tell
      """
    guard let script = NSAppleScript(source: source) else {
      throw Problem("Couldn’t open Terminal.")
    }
    var details: NSDictionary?
    script.executeAndReturnError(&details)
    if let details {
      throw Problem(
        details[NSAppleScript.errorMessage] as? String
          ?? "Allow Terminal in System Settings → Privacy & Security → Automation.")
    }
  }
}
