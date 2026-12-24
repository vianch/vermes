import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
  let inbox = Inbox()
  var open: (() -> Void)?
  var close: (() -> Void)?
  private var menu: InboxMenu?
  private var polling: Task<Void, Never>?
  private var pendingAlert: (login: String, id: String?)?

  func applicationWillFinishLaunching(_ notification: Notification) {
    UNUserNotificationCenter.current().delegate = self
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    menu = InboxMenu(app: self)
    // One loop for the whole app, including when only the menu bar is visible.
    polling = Task {
      while !Task.isCancelled {
        await inbox.refreshIfDue()
        routeAlertIfReady()
        let delay = pendingAlert == nil ? inbox.refreshDelay : 1
        do { try await Task.sleep(for: .seconds(delay)) } catch { break }
      }
    }
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    Task { await inbox.refreshIfDue(returning: true) }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    inbox.updates.installing ? .terminateCancel : .terminateNow
  }

  func applicationWillTerminate(_ notification: Notification) {
    polling?.cancel()
  }

  func show(_ folder: Folder? = nil, id: String? = nil) {
    open?()
    NSApp.activate()
    guard let folder, inbox.canNavigate, !inbox.showingSettings else { return }
    inbox.select(folder)
    inbox.selectedID = id.flatMap { wanted in
      inbox.rows(folder).first { $0.id == wanted }?.id
    }
  }

  func settings(updates: Bool = false) {
    show()
    guard inbox.canNavigate, inbox.selectedID == nil else { return }
    inbox.updates.presented = updates
    inbox.showingSettings = true
  }

  private func routeAlertIfReady() {
    guard let pendingAlert, open != nil, inbox.lastSync != nil, inbox.canNavigate,
      !inbox.showingSettings
    else { return }
    self.pendingAlert = nil
    guard pendingAlert.login == inbox.login else { return }
    show(.mine, id: pendingAlert.id)
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    [.banner, .list]
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
    let data = response.notification.request.content.userInfo
    guard let login = data["login"] as? String else { return }
    let id = data["id"] as? String
    await MainActor.run {
      self.pendingAlert = (login, id)
      self.show()
      self.routeAlertIfReady()
    }
  }
}
