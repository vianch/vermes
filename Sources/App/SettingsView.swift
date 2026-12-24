import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
  @Bindable var inbox: Inbox
  @State private var pickingAvatar = false
  @State private var editingClaude = false
  @State private var avatarOwner: AccountSettings?
  @Environment(\.controlActiveState) private var activity

  private var account: AccountSettings { inbox.account }
  private var connected: Bool { !inbox.login.isEmpty }

  var body: some View {
    if editingClaude {
      ClaudeSettingsView(account: account) { editingClaude = false }
    } else {
      general
    }
  }

  private var general: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack {
        Text("Settings").font(.system(size: 23, weight: .semibold))
        Spacer()
        Button("Done") { inbox.showingSettings = false }
          .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
      }
      profile
      VStack(spacing: 0) {
        Button {
          Task { await inbox.editSources() }
        } label: {
          row("slider.horizontal.3", "Manage sources", sourcesSummary) {
            Image(systemName: "chevron.right").foregroundStyle(Color.quiet)
          }
        }
        .buttonStyle(.plain).disabled(!connected || inbox.busy)
        Divider().padding(.leading, 46)
        row("arrow.clockwise", "Refresh interval", inbox.interval.hint) {
          Picker("Refresh interval", selection: $inbox.interval) {
            ForEach(RefreshInterval.allCases, id: \.self) { interval in
              Text(interval.label).tag(interval)
            }
          }.labelsHidden().fixedSize().disabled(!connected)
        }
        Divider().padding(.leading, 46)
        row("bell", "Notifications", "Direct reviews, assignments and @mentions.") {
          Toggle("Notifications", isOn: alertBinding)
            .labelsHidden().toggleStyle(.switch)
            .disabled(!connected || account.requesting)
        }
        Divider().padding(.leading, 46)
        Button {
          editingClaude = true
        } label: {
          row("asterisk", "Claude reviews", "Choose a folder, executable and review skill.") {
            Image(systemName: "chevron.right").foregroundStyle(Color.quiet)
          }
        }.buttonStyle(.plain).disabled(!connected)
      }
      .background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
      if account.denied {
        Text("To receive alerts, allow PR List in System Settings → Notifications.")
          .foregroundStyle(Color.amber)
      }
      if let problem = account.message ?? inbox.error {
        Text(problem).foregroundStyle(Color.danger).lineLimit(3).textSelection(.enabled)
      }
      HStack {
        Text(inbox.updates.version).foregroundStyle(Color.quiet)
        Spacer()
        Button("Check for Updates…") { inbox.updates.presented = true }
      }
      Text("PR List keeps checking when you close the window. Quit PR List to stop.")
        .font(.callout).foregroundStyle(Color.quiet)
    }
    .padding(24).frame(width: 540)
    .background(.white).foregroundStyle(Color.ink)
    .task(id: inbox.login) { await account.reload() }
    .onChange(of: activity) {
      if activity != .inactive { Task { await account.reload() } }
    }
    .onExitCommand { inbox.showingSettings = false }
    .fileImporter(isPresented: $pickingAvatar, allowedContentTypes: [.image]) { result in
      guard avatarOwner === account else { return }
      switch result {
      case .success(let url): account.setAvatar(url)
      case .failure(let error): account.message = error.localizedDescription
      }
    }
  }

  private var profile: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 14) {
        Avatar(login: connected ? inbox.login : "GH", size: 52, photo: account.avatar)
        VStack(alignment: .leading, spacing: 5) {
          Text(connected ? "@\(inbox.login)" : "Connect GitHub").font(.headline).lineLimit(1)
          if connected {
            HStack(spacing: 12) {
              Button("Change avatar…") {
                avatarOwner = account
                pickingAvatar = true
              }
              if account.avatar != nil {
                Button("Use initials") { account.setAvatar(nil) }
              }
            }.buttonStyle(.link).font(.callout)
          }
        }
        Spacer()
        if account.accounts.contains(where: { $0 != inbox.login }) {
          Menu("Switch account") {
            ForEach(account.accounts.filter { $0 != inbox.login }, id: \.self) { user in
              Button("@\(user)") { Task { await inbox.switchAccount(to: user) } }
            }
          }.fixedSize().disabled(inbox.busy)
        }
      }
      HStack {
        Button("Add account…") { inbox.launch(.signIn) }
        Button("Refresh account") {
          Task {
            await inbox.refresh()
            await inbox.account.reload()
          }
        }
        Spacer()
        if inbox.busy {
          ProgressView().controlSize(.small)
        } else if let time = inbox.lastSync {
          Text("Updated \(time, style: .time)").font(.caption).foregroundStyle(Color.quiet)
        }
      }.disabled(inbox.busy)
      if account.accounts.count > 1 {
        Text("Switching also changes the active GitHub CLI account on this Mac.")
          .font(.caption).foregroundStyle(Color.quiet)
      }
    }
  }

  private var sourcesSummary: String {
    let sources = inbox.sources
    return [
      sources.repositories.count == 1
        ? "1 repository" : "\(sources.repositories.count) repositories",
      sources.teams.count == 1 ? "1 team" : "\(sources.teams.count) teams",
      sources.organizations.count == 1
        ? "1 organization" : "\(sources.organizations.count) organizations",
    ].joined(separator: " · ")
  }

  private var alertBinding: Binding<Bool> {
    Binding(
      get: { account.alertsEnabled && !account.denied },
      set: { enabled in
        let baseline =
          inbox.lastSync == nil
          ? nil
          : Set(
            inbox.snapshot.rows.filter { $0.state == .open && $0.isForMe(inbox.login) }.map(\.id))
        let current = account
        Task { await current.setAlerts(enabled, baseline: baseline) }
      })
  }

  private func row<Control: View>(
    _ symbol: String, _ title: String, _ hint: String, @ViewBuilder control: () -> Control
  ) -> some View {
    HStack(spacing: 12) {
      Image(systemName: symbol).foregroundStyle(Color.accent).frame(width: 18)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).fontWeight(.medium)
        Text(hint).font(.callout).foregroundStyle(Color.quiet)
          .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 4)
      control()
    }
    .padding(.horizontal, 16).padding(.vertical, 14).contentShape(Rectangle())
  }
}
