import ImageIO
import SwiftUI
import UserNotifications

@MainActor @Observable
final class AccountSettings {
  let preferences: Preferences
  private(set) var avatar: NSImage?
  private(set) var accounts = [String]()
  private(set) var alertsEnabled: Bool
  private(set) var denied = false
  private(set) var requesting = false
  private var checkedPermission = false
  var message: String?
  var claude: ClaudeOptions {
    didSet { preferences.claude = claude }
  }

  init(login: String) {
    let preferences = Preferences(login: login)
    self.preferences = preferences
    claude = preferences.claude
    alertsEnabled = preferences.alertsEnabled
    avatar = preferences.avatar.flatMap(NSImage.init(data:))
  }

  func reload() async {
    let status = await UNUserNotificationCenter.current().notificationSettings()
    denied = status.authorizationStatus == .denied
    do {
      accounts = try await CLI.accounts()
    } catch {
      accounts = []
      message = "Couldn’t list GitHub accounts. \(error.localizedDescription)"
    }
  }

  func requestInitialAlerts(for rows: [PullRequest]) {
    guard !checkedPermission, !requesting else { return }
    checkedPermission = true
    Task {
      let status = await UNUserNotificationCenter.current().notificationSettings()
      denied = status.authorizationStatus == .denied
      guard !denied, !preferences.hasAlertChoice || status.authorizationStatus == .notDetermined
      else { return }
      let ids = Set(rows.filter { $0.state == .open && $0.isForMe(preferences.login) }.map(\.id))
      await setAlerts(true, baseline: ids)
    }
  }

  func setAlerts(_ enabled: Bool, baseline: Set<String>?) async {
    guard !requesting else { return }
    requesting = true
    defer { requesting = false }
    message = nil
    if enabled {
      do {
        let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [
          .alert
        ])
        denied = !allowed
      } catch {
        message =
          "macOS couldn’t enable alerts. Retry Notifications here. \(error.localizedDescription)"
        return
      }
    }
    preferences.personalIDs = enabled ? baseline : nil
    preferences.alertsEnabled = enabled
    alertsEnabled = enabled
  }

  func notify(rows: [PullRequest], dismissed: [String: String]) async {
    guard alertsEnabled else { return }
    let previous = preferences.personalIDs
    let updates = PersonalUpdates(
      rows: rows, login: preferences.login, previous: previous, dismissed: dismissed)
    if !updates.arrivals.isEmpty {
      let status = await UNUserNotificationCenter.current().notificationSettings()
      guard alertsEnabled else { return }
      denied = status.authorizationStatus == .denied
      guard status.authorizationStatus == .authorized || status.authorizationStatus == .provisional
      else {
        return
      }
      let content = UNMutableNotificationContent()
      content.title = "PR List"
      content.body =
        updates.arrivals.count == 1
        ? "A new pull request needs your attention."
        : "\(updates.arrivals.count) new pull requests need your attention."
      content.userInfo = ["login": preferences.login]
      if updates.arrivals.count == 1 { content.userInfo["id"] = updates.arrivals[0] }
      do {
        try await UNUserNotificationCenter.current().add(
          UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
      } catch {
        message = "Couldn’t deliver a notification. \(error.localizedDescription)"
        return
      }
    }
    if alertsEnabled && updates.ids != previous { preferences.personalIDs = updates.ids }
  }

  func setAvatar(_ url: URL?) {
    message = nil
    guard let url else {
      avatar = nil
      preferences.avatar = nil
      return
    }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: 192,
    ]
    // Store just the thumbnail. No bookmark or access to the original file is needed.
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
      let data = NSBitmapImageRep(cgImage: thumbnail).representation(using: .png, properties: [:]),
      let image = NSImage(data: data)
    else {
      message = "This image couldn’t be opened. Choose a different photo."
      return
    }
    preferences.avatar = data
    avatar = image
  }
}
