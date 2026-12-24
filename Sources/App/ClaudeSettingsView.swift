import SwiftUI
import UniformTypeIdentifiers

struct ClaudeSettingsView: View {
  let account: AccountSettings
  let close: () -> Void
  @State private var draft: ClaudeOptions
  @State private var catalog: ClaudeCatalog?
  @State private var choosingFolder = false
  @State private var picking = false
  @State private var checking = false
  @State private var version = 0
  @State private var problem: String?
  @State private var result: String?

  init(account: AccountSettings, close: @escaping () -> Void) {
    self.account = account
    self.close = close
    _draft = State(initialValue: account.claude)
  }

  private var command: String {
    if draft.skill.isEmpty { return catalog?.automatic ?? "" }
    return (try? ClaudeOptions.command(draft.skill)) ?? ""
  }

  private var usesAlias: Bool { command == "/review-pr" && catalog?.hasViStackAlias == true }

  private var skillHint: String {
    if draft.skill.isEmpty || command == "/review-pr", let warning = catalog?.aliasWarning {
      return warning
    }
    if command.isEmpty { return "Select a skill or type /plugin:skill or /skill." }
    if usesAlias { return "Your /review-pr shortcut calls /vistack:review-pr." }
    return "Claude will receive \(command) followed by the PR URL."
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text("Claude reviews").font(.system(size: 23, weight: .semibold))
        Spacer()
        Button("Cancel", action: close).keyboardShortcut(.cancelAction)
        Button("Save") { run(check: false) }.keyboardShortcut(.defaultAction)
          .buttonStyle(.borderedProminent).disabled(catalog == nil)
      }
      VStack(alignment: .leading, spacing: 10) {
        Text("Claude folder").fontWeight(.medium)
        pathField(folder: true)
        Text(
          catalog?.plugin != nil
            ? "This plugin will load from disk with your default Claude profile."
            : "Use your Claude configuration folder or a local plugin folder."
        )
        .font(.callout).foregroundStyle(Color.quiet)
        Divider().padding(.vertical, 2)
        Text("Claude executable").fontWeight(.medium)
        pathField(folder: false)
        if draft.executable.isEmpty {
          Text(
            catalog?.executables.first
              ?? (catalog == nil ? "Detecting…" : "Choose a Claude Code executable.")
          )
          .font(.callout).foregroundStyle(Color.quiet).textSelection(.enabled)
          .lineLimit(1).truncationMode(.middle)
        }
      }
      .padding(16).background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Review skill").fontWeight(.medium)
          Spacer()
          Button("Rescan") { version += 1 }.buttonStyle(.link).disabled(catalog == nil)
        }
        HStack {
          TextField("Automatic", text: $draft.skill).accessibilityLabel("Review skill")
          skillMenu
        }
        Text(skillHint)
          .font(.callout).foregroundStyle(Color.quiet).lineLimit(2)
      }
      .padding(16).background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
      HStack {
        Button("Restore defaults") {
          draft = ClaudeOptions()
          version += 1
        }
        Spacer()
        if checking { ProgressView().controlSize(.small) }
        Button("Check plugin") { run(check: true) }
          .disabled(catalog == nil || (!command.contains(":") && !usesAlias))
          .help(
            "Check that this executable lists the selected plugin skill without running a review.")
      }
      Text(problem ?? result ?? "Checking a plugin doesn’t start a review or send a PR to Claude.")
        .foregroundStyle(problem != nil ? Color.danger : result != nil ? Color.accent : Color.quiet)
        .font(.callout).fixedSize(horizontal: false, vertical: true)
    }
    .disabled(checking)
    .padding(24).frame(width: 540)
    .background(.white).foregroundStyle(Color.ink)
    .onChange(of: draft) {
      problem = nil
      result = nil
    }
    .task(id: "\(version) \(draft.folder)") {
      catalog = nil
      problem = nil
      result = nil
      let folder = draft.folder
      try? await Task.sleep(for: .milliseconds(150))
      guard !Task.isCancelled else { return }
      let found = await Task.detached { ClaudeCatalog(folder: folder) }.value
      if !Task.isCancelled { catalog = found }
    }
    .fileImporter(isPresented: $picking, allowedContentTypes: choosingFolder ? [.folder] : [.item])
    { value in
      do {
        let path = try value.get().path
        if choosingFolder { draft.folder = path } else { draft.executable = path }
      } catch { problem = error.localizedDescription }
    }
  }

  private func pathField(folder: Bool) -> some View {
    let binding = folder ? $draft.folder : $draft.executable
    let paths = folder ? catalog?.folders : catalog?.executables
    return HStack {
      TextField(folder ? "~/.claude" : "Automatic", text: binding)
        .accessibilityLabel(folder ? "Claude folder" : "Claude executable")
      Menu("Detected") {
        if !folder { Button("Automatic") { draft.executable = "" } }
        ForEach(paths ?? [], id: \.self) { path in
          Button(path) { binding.wrappedValue = path }
        }
      }.fixedSize().disabled(catalog == nil)
        .accessibilityLabel(folder ? "Detected Claude folders" : "Detected Claude executables")
      Button {
        choosingFolder = folder
        picking = true
      } label: {
        Image(systemName: "folder")
      }
      .help(folder ? "Choose folder…" : "Choose executable…")
      .accessibilityLabel(folder ? "Choose Claude folder" : "Choose Claude executable")
    }
  }

  private var skillMenu: some View {
    let groups = catalog?.skills ?? [:]
    let reviews = groups.values.flatMap { $0 }.filter { $0.hasSuffix(":review-pr") }.sorted()
    return Menu("Installed skills") {
      Button("Automatic") { draft.skill = "" }
      ForEach(reviews, id: \.self) { skill in
        Button(skill) { draft.skill = skill }
      }
      Divider()
      ForEach(groups.keys.sorted(), id: \.self) { name in
        Menu(name.isEmpty ? "Personal" : name) {
          ForEach(groups[name] ?? [], id: \.self) { skill in
            let alias = skill == "/review-pr" && catalog?.hasViStackAlias == true
            Button(alias ? "/review-pr (viStack alias)" : skill) { draft.skill = skill }
          }
        }
      }
      if groups.isEmpty { Text("No local skills found") }
    }.fixedSize().disabled(catalog == nil)
  }

  private func run(check: Bool) {
    guard let catalog, !checking else { return }
    var selection = draft
    if check && usesAlias { selection.skill = "/vistack:review-pr" }
    let options = selection
    problem = nil
    result = nil
    checking = true
    Task {
      defer { checking = false }
      do {
        let launch = try await Task.detached { try ClaudeLaunch(options, catalog: catalog) }.value
        if check {
          result = try await Task.detached { try launch.checkPlugin() }.value
        } else {
          if !draft.skill.isEmpty { draft.skill = launch.skill }
          account.claude = draft
          close()
        }
      } catch { problem = error.localizedDescription }
    }
  }
}
