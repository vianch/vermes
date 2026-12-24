import Foundation
import Testing

@testable import InboxCore

private struct ClaudeFixture {
  let home = FileManager.default.temporaryDirectory.appending(path: "Claude tests \(UUID())")
  var binary: URL { home.appending(path: ".local/bin/claude") }
  let folder = ".claude-O'Brien $HOME"
  var plugin: URL { home.appending(path: ".claude/plugins/cache/vistack/0.41") }

  init() throws {
    try write(".claude/skills/review-pr/SKILL.md")
    try write(".claude/commands/help.md")
    try write(".claude/skills/not-a-skill/README.md")
    try write("\(folder)/skills/local-review/SKILL.md")
    try write(".claude-worktrees/checkouts/ignored.md")
    try write(
      ".claude/plugins/cache/vistack/0.41/.claude-plugin/plugin.json", #"{"name":"vistack"}"#)
    try write(".claude/plugins/cache/vistack/0.41/skills/review-pr/SKILL.md")
    try write(".claude/plugins/cache/vistack/0.41/commands/assist.md")
    try write(".claude/plugins/cache/disabled/commands/never.md")
    let other = home.appending(path: ".claude/plugins/cache/disabled").path
    try write(
      ".claude/plugins/installed_plugins.json",
      """
      {"version":2,"plugins":{
        "vistack@store":[{"installPath":"\(plugin.path)","scope":"user"}],
        "disabled@other":[{"installPath":"\(other)","scope":"user"}],
        "project@other":[{"installPath":"\(other)","scope":"project"}]}}
      """)
    try write(
      ".claude/settings.json",
      """
      {"enabledPlugins":{"vistack@store":true,"disabled@other":false,"project@other":true}}
      """)
    try write(
      ".local/bin/claude",
      """
      #!/bin/sh
      if [ "$1" = plugin ] && [ "$2" = details ] && [ "$3" = vistack ] && [ "$#" = 3 ]; then
        printf '  review-pr   ~110   ~3.3k\\n'
        exit 0
      fi
      printf '%s\\n' "${CLAUDE_CONFIG_DIR-unset}" "$#" "$@"
      """, executable: true)
    try write("other/claude", "#!/bin/sh\nexit 1", executable: true)
  }

  func write(_ path: String, _ text: String = "", executable: Bool = false) throws {
    let file = home.appending(path: path)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: file, atomically: true, encoding: .utf8)
    if executable {
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    }
  }

  func scan(_ options: ClaudeOptions = .init()) -> ClaudeCatalog {
    ClaudeCatalog(
      folder: options.folder, home: home,
      environment: [
        "PATH": home.appending(path: "other").path,
        "CLAUDE_CONFIG_DIR": home.appending(path: folder).path,
      ])
  }

  func invokeStub(_ options: ClaudeOptions) throws -> [String] {
    let catalog = scan(options)
    let launch = try ClaudeLaunch(options, catalog: catalog)
    // A regression in auto-detection must never run a real review.
    guard launch.prefix.contains(binary.path) else { throw Problem("Expected test executable") }
    let command = try TerminalCommand.review(pull(sample())).shell(
      claude: options, catalog: catalog)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/zsh")
    process.arguments = ["-f", "-c", command]
    process.environment = ["CLAUDE_CONFIG_DIR": "/wrong/profile"]
    let output = Pipe()
    process.standardOutput = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
  }
}

@Test func claudeDiscoversUserSkillsAndPrefersNativeInstall() throws {
  let fixture = try ClaudeFixture()
  defer { try? FileManager.default.removeItem(at: fixture.home) }
  let detected = fixture.scan()
  #expect(detected.folders.first == "~/.claude")
  #expect(detected.folders.count == 2)
  #expect(detected.executables.first == fixture.binary.path)
  #expect(detected.executables.contains(fixture.home.appending(path: "other/claude").path))
  #expect(
    detected.skills == [
      "": ["/help", "/review-pr"], "vistack": ["/vistack:assist", "/vistack:review-pr"],
    ])
  #expect(detected.automatic == "/vistack:review-pr")
  #expect(
    try fixture.invokeStub(.init()) == [
      "unset", "1", "/vistack:review-pr https://github.com/Org/Repo/pull/23",
    ])
  try fixture.write(".claude/settings.json", #"{"enabledPlugins":{"vistack@store":false}}"#)
  #expect(fixture.scan().automatic == "/review-pr")
  #expect(
    try fixture.invokeStub(.init()) == [
      "unset", "1", "/review-pr https://github.com/Org/Repo/pull/23",
    ])
}

@Test func claudeDoesNotAutomaticallyUseBrokenForwardingAlias() throws {
  let fixture = try ClaudeFixture()
  defer { try? FileManager.default.removeItem(at: fixture.home) }
  try fixture.write(
    ".claude/skills/review-pr/SKILL.md",
    "<!-- vistack-alias target=vistack:review-pr mode=skill -->")
  #expect(fixture.scan().automatic == "/vistack:review-pr")
  #expect(fixture.scan().aliasWarning == nil)
  try fixture.write(".claude/settings.json", #"{"enabledPlugins":{"vistack@store":false}}"#)
  let missing = fixture.scan()
  #expect(missing.hasViStackAlias && missing.automatic == nil)
  #expect(missing.aliasWarning?.contains("viStack") == true)
  #expect(throws: Problem.self) { try ClaudeLaunch(.init(), catalog: missing) }
  #expect(
    try ClaudeLaunch(.init(skill: "/another-review"), catalog: missing).skill == "/another-review")
}

@Test func claudeCustomProfileAndManualSkillAreLiteralArguments() throws {
  let fixture = try ClaudeFixture()
  defer { try? FileManager.default.removeItem(at: fixture.home) }
  let options = ClaudeOptions(
    folder: "~/\(fixture.folder)", executable: "~/.local/bin/claude", skill: "my-plugin:review.now")
  let detected = fixture.scan(options)
  #expect(detected.automatic == nil)
  #expect(detected.skills == ["": ["/local-review"]])
  #expect(
    try fixture.invokeStub(options) == [
      fixture.home.appending(path: fixture.folder).path, "1",
      "/my-plugin:review.now https://github.com/Org/Repo/pull/23",
    ])
  #expect(throws: Problem.self) {
    try ClaudeLaunch(ClaudeOptions(folder: options.folder), catalog: detected)
  }
  let plugin = ClaudeOptions(folder: fixture.plugin.path)
  #expect(
    try fixture.invokeStub(plugin) == [
      "unset", "3", "--plugin-dir", fixture.plugin.path,
      "/vistack:review-pr https://github.com/Org/Repo/pull/23",
    ])
}

@Test func claudeChecksSelectedBinaryWithoutStartingReview() throws {
  let fixture = try ClaudeFixture()
  defer { try? FileManager.default.removeItem(at: fixture.home) }
  let found = fixture.scan()
  let launch = try ClaudeLaunch(.init(), catalog: found)
  try #require(launch.prefix.last == fixture.binary.path)
  #expect(try launch.checkPlugin() == "Claude found /vistack:review-pr.")
  #expect(throws: Problem.self) {
    try ClaudeLaunch(.init(executable: "~/other/claude"), catalog: found).checkPlugin()
  }
  #expect(throws: Problem.self) {
    try ClaudeLaunch(.init(skill: "/vistack:review"), catalog: found).checkPlugin()
  }
  #expect(throws: Problem.self) {
    try ClaudeLaunch(.init(skill: "/review-pr"), catalog: found).checkPlugin()
  }
}

@Test func claudeRejectsMissingChoicesAndExtraArguments() throws {
  let fixture = try ClaudeFixture()
  defer { try? FileManager.default.removeItem(at: fixture.home) }
  for invalid in [
    "", "/", "//review-pr", " /one", "one:two /three", "plugin:", "-p", "x;open", "bad\nline",
    "/$(id)", "a'b",
  ] {
    #expect(throws: Problem.self) { try ClaudeOptions.command(invalid) }
  }
  for path in ["~/gone", "relative", "~/.claude", "~/.claude/settings.json", "~/bin/claude\n"] {
    #expect(throws: Problem.self) {
      try ClaudeLaunch(.init(executable: path), catalog: fixture.scan())
    }
  }
  let missing = ClaudeOptions(folder: "~/bad", skill: "valid")
  #expect(throws: Problem.self) { try ClaudeLaunch(missing, catalog: fixture.scan(missing)) }
}

@Test func claudePreferencesAreScopedByLoginAndCanReset() throws {
  let suite = "pr-list.claude.\(UUID())"
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let me = Preferences(login: "user1", defaults: defaults)
  let other = Preferences(login: "user2", defaults: defaults)
  let choice = ClaudeOptions(
    folder: "~/.claude-company", executable: "~/bin/claude", skill: "/tools:check")
  me.claude = choice
  #expect(Preferences(login: "user1", defaults: defaults).claude == choice)
  #expect(other.claude == ClaudeOptions())
  me.claude = ClaudeOptions()
  #expect(
    me.claude.folder == "~/.claude" && me.claude.executable.isEmpty && me.claude.skill.isEmpty)
}
