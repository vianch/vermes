import SwiftUI

@main
struct PRListApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var app

  var body: some Scene {
    WindowGroup("PR List", id: "inbox", for: String.self) { _ in
      InboxWindow(inbox: app.inbox, app: app)
    } defaultValue: {
      "main"
    }
    .defaultSize(width: 1280, height: 820)
    .windowResizability(.contentMinSize)
    .windowStyle(.hiddenTitleBar)
    .commands {
      CommandGroup(replacing: .newItem) {}
      CommandGroup(replacing: .appSettings) {
        Button("Settings…") { app.settings() }
          .keyboardShortcut(",", modifiers: .command)
          .disabled(!app.inbox.canNavigate || app.inbox.selectedID != nil)
        Button("Check for Updates…") { app.settings(updates: true) }
          .disabled(!app.inbox.canNavigate || app.inbox.selectedID != nil)
      }
    }
  }
}

struct InboxWindow: View {
  @Bindable var inbox: Inbox
  let app: AppDelegate
  @Environment(\.openWindow) private var openWindow
  @Environment(\.dismissWindow) private var dismissWindow

  var body: some View {
    VStack(spacing: 0) {
      if inbox.login.isEmpty {
        connect
      } else {
        HStack(spacing: 0) {
          Sidebar(inbox: inbox)
          Color.line.frame(width: 1)
          PRTable(inbox: inbox)
        }
      }
    }
    .frame(minWidth: 1060, minHeight: 655)
    .background(.white)
    .foregroundStyle(Color.ink)
    .tint(Color.accent)
    .preferredColorScheme(.light)
    .sheet(
      isPresented: $inbox.showingSettings,
      onDismiss: {
        inbox.updates.presented = false
        if inbox.onboarding {
          inbox.showingSettings = true
        } else {
          inbox.showingSources = false
        }
      }
    ) {
      if inbox.updates.presented {
        UpdateView(updates: inbox.updates)
      } else if inbox.showingSources {
        SourcePicker(inbox: inbox, selection: inbox.sources)
      } else {
        SettingsView(inbox: inbox).id(inbox.login)
      }
    }
    .sheet(
      isPresented: Binding(
        get: { inbox.selectedID != nil }, set: { if !$0 { inbox.selectedID = nil } })
    ) {
      if let pr = inbox.snapshot.rows.first(where: { $0.id == inbox.selectedID }) {
        DetailsView(inbox: inbox, pr: pr).id(pr.id)
      }
    }
    .alert(
      "Approve on GitHub?",
      isPresented: Binding(
        get: { inbox.pendingApproval != nil },
        set: { if !$0 { inbox.pendingApproval = nil } }
      ), presenting: inbox.pendingApproval
    ) { pr in
      Button("Cancel", role: .cancel) {}
      Button("Approve") { Task { await inbox.approve(pr) } }
    } message: { pr in
      Text(
        "Approve \(pr.repo) #\(String(pr.number)) as @\(inbox.login)?\n\n\(pr.title)\n\nCommit \(pr.headRefOid.prefix(10))"
      )
    }
    .onAppear {
      inbox.windowVisible = true
      app.open = { [openWindow] in openWindow(id: "inbox", value: "main") }
      app.close = { [dismissWindow] in dismissWindow(id: "inbox") }
    }
    .onDisappear { inbox.windowVisible = false }
  }

  private var connect: some View {
    VStack(spacing: 18) {
      Brand()
      if inbox.busy || inbox.error == nil {
        ProgressView().controlSize(.small)
        Text("Connecting to GitHub…")
      } else {
        Text("Connect your GitHub account").font(.title2.bold())
        Text(inbox.notice ?? inbox.error ?? "").foregroundStyle(Color.quiet)
          .multilineTextAlignment(.center).textSelection(.enabled)
        HStack {
          Button("Try again") { Task { await inbox.refresh() } }
          Button("Sign in with GitHub") { inbox.launch(.signIn) }.buttonStyle(.borderedProminent)
        }.controlSize(.large)
        Text("Sign in through GitHub CLI in Terminal, then return here.")
          .foregroundStyle(Color.quiet)
        Link("Get GitHub CLI", destination: URL(string: "https://cli.github.com/")!)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
