import SwiftUI

@MainActor @Observable
final class AppUpdates {
  private let installer = try? UpdateInstaller(installed: Bundle.main.bundleURL)
  var presented = false
  var location = UserDefaults.standard.string(forKey: "releaseSource") ?? "" {
    didSet {
      available = nil
      message = nil
      failed = false
    }
  }
  private(set) var checking = false
  private(set) var installing = false
  private(set) var available: Release?
  private(set) var message: String?
  private(set) var failed = false

  var version: String { installer?.current.label ?? "PR List" }
  var busy: Bool { checking || installing }

  func check() async {
    guard !busy else { return }
    checking = true
    failed = false
    available = nil
    message = nil
    defer { checking = false }
    do {
      guard let installer else { throw Problem("Unable to verify this copy of PR List.") }
      let source = try UpdateSource(location)
      let result = try await installer.check(source)
      try Task.checkCancellation()
      UserDefaults.standard.set(location, forKey: "releaseSource")
      available = result
      message = result.map { "\($0.app.label) is available." } ?? "PR List is up to date."
    } catch {
      failed = true
      message = error.localizedDescription
    }
  }

  func install() async {
    guard !busy, let installer, let available else { return }
    installing = true
    failed = false
    message = "Verifying and installing the update…"
    do {
      try await installer.install(available, from: UpdateSource(location)) { target in
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        let app = try await NSWorkspace.shared.openApplication(at: target, configuration: config)
        guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier, !app.isTerminated
        else {
          throw Problem("The updated app didn’t launch.")
        }
      }
      installing = false
      NSApp.terminate(nil)
    } catch {
      failed = true
      message = error.localizedDescription
      self.available = nil
      installing = false
    }
  }
}
