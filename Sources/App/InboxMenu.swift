import AppKit

@MainActor
final class InboxMenu: NSObject, NSMenuDelegate {
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private unowned let app: AppDelegate
  private var inbox: Inbox { app.inbox }

  init(app: AppDelegate) {
    self.app = app
    super.init()
    let icon =
      NSImage(named: "MenuOctopus")
      ?? NSImage(
        systemSymbolName: "checkmark.circle", accessibilityDescription: "PR List")
    icon?.isTemplate = true
    item.button?.image = icon
    item.button?.setAccessibilityLabel("PR List")
    item.button?.toolTip = "PR List"
    let menu = NSMenu(title: "PR List")
    menu.autoenablesItems = false
    menu.delegate = self
    item.menu = menu
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    if inbox.login.isEmpty {
      add(menu, "Connect GitHub…") { $0.show() }
    } else {
      if inbox.error != nil {
        add(menu, "Refresh failed · Showing last results", enabled: false) { _ in }
      }
      section(.mine, in: menu)
      section(.teams, in: menu)
    }
    add(menu, "Open PR List") { $0.show() }
    if inbox.windowVisible {
      add(
        menu, "Close Window",
        enabled: inbox.canNavigate && !inbox.showingSettings && inbox.selectedID == nil
      ) {
        $0.close?()
      }
    }
    add(menu, "Refresh now", enabled: !inbox.busy && inbox.canNavigate) { app in
      Task { await app.inbox.refresh() }
    }
    add(menu, "Settings…", enabled: inbox.canNavigate && inbox.selectedID == nil) { $0.settings() }
    add(menu, "Check for Updates…", enabled: inbox.canNavigate && inbox.selectedID == nil) {
      $0.settings(updates: true)
    }
    menu.addItem(.separator())
    add(menu, "Quit PR List", enabled: !inbox.updates.installing) { _ in NSApp.terminate(nil) }
  }

  private func section(_ folder: Folder, in menu: NSMenu) {
    let rows = inbox.rows(folder)
    let enabled = inbox.canNavigate && !inbox.showingSettings
    let header = add(menu, "\(folder.rawValue) (\(rows.count))", enabled: enabled) {
      $0.show(folder)
    }
    header.image = NSImage(systemSymbolName: folder.icon, accessibilityDescription: nil)
    header.toolTip = "Show all in \(folder.rawValue)"
    for pr in rows.prefix(4) {
      let title = pr.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      let short = String(title.prefix(46)) + (title.count > 46 ? "…" : "")
      let id = pr.id
      let row = add(menu, "\(pr.name) #\(pr.number)  ·  \(short)", enabled: enabled) {
        $0.show(folder, id: id)
      }
      row.toolTip = "\(pr.repo) · @\(pr.byline)\n\(title)"
      row.indentationLevel = 1
    }
    if rows.count > 4 {
      add(menu, "Show all \(rows.count)…", enabled: enabled) { $0.show(folder) }.indentationLevel =
        1
    }
    menu.addItem(.separator())
  }

  @discardableResult
  private func add(
    _ menu: NSMenu, _ title: String, enabled: Bool = true,
    action: @escaping @MainActor (AppDelegate) -> Void
  ) -> NSMenuItem {
    let entry = menu.addItem(
      withTitle: title, action: #selector(performAction(_:)), keyEquivalent: "")
    entry.isEnabled = enabled
    entry.target = self
    entry.representedObject = action
    return entry
  }

  @objc private func performAction(_ sender: NSMenuItem) {
    let action = sender.representedObject as? @MainActor (AppDelegate) -> Void
    action?(app)
  }
}
