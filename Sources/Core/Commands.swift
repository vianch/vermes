import Foundation

struct ClaudeLaunch: Sendable {
  let prefix: [String]
  let skill: String

  init(_ options: ClaudeOptions, catalog: ClaudeCatalog? = nil) throws {
    let found = catalog ?? ClaudeCatalog(folder: options.folder)
    guard let root = found.root else {
      throw Problem("Choose an existing folder in Settings → Claude reviews.")
    }
    let path = options.executable.isEmpty ? found.executables.first ?? "" : options.executable
    guard let executable = ClaudeCatalog.path(path, home: found.home),
      ClaudeCatalog.canRun(executable)
    else { throw Problem("Choose a Claude executable in Settings → Claude reviews.") }

    // Setting CLAUDE_CONFIG_DIR even for ~/.claude changes where Claude looks for ~/.claude.json.
    let isDefault =
      root.resolvingSymlinksInPath().path
      == found.home.appending(path: ".claude").resolvingSymlinksInPath().path
    let environment =
      isDefault || found.plugin != nil
      ? ["-u", "CLAUDE_CONFIG_DIR"] : ["CLAUDE_CONFIG_DIR=\(root.path)"]
    let plugin = found.plugin == nil ? [] : ["--plugin-dir", root.path]
    prefix = ["/usr/bin/env"] + environment + [executable.path] + plugin

    if !options.skill.isEmpty {
      skill = try ClaudeOptions.command(options.skill)
    } else if let automatic = found.automatic {
      skill = automatic
    } else {
      throw Problem(
        found.aliasWarning ?? "No review skill found. Choose one in Settings → Claude reviews.")
    }
  }

  /// Ask the selected CLI to load its plugin inventory without sending a prompt or PR.
  func checkPlugin() throws -> String {
    let parts = skill.dropFirst().split(separator: ":", maxSplits: 1)
    guard parts.count == 2 else { throw Problem("Choose a namespaced plugin skill to check.") }
    let name = String(parts[0])
    let process = Process()
    process.executableURL = URL(fileURLWithPath: prefix[0])
    process.arguments = Array(prefix.dropFirst()) + ["plugin", "details", name]
    process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    process.standardInput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    let output = Pipe()
    process.standardOutput = output
    try process.run()
    let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 12, execute: deadline)
    defer { deadline.cancel() }
    let inventory = String(
      decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      throw Problem(
        "Claude couldn’t load \(name). Try another executable or check the plugin installation.")
    }
    guard
      inventory.split(whereSeparator: \.isNewline).contains(where: {
        $0.split(whereSeparator: \.isWhitespace).first == parts[1]
      })
    else { throw Problem("Claude loaded \(name) but didn’t list \(skill). Check the skill name.") }
    return "Claude found \(skill)."
  }
}

enum TerminalCommand: Sendable {
  case signIn
  case review(PullRequest)

  func arguments(claude: ClaudeOptions, catalog: ClaudeCatalog? = nil) throws -> [String] {
    switch self {
    case .signIn:
      return [
        try CLI.locate("gh"), "auth", "login", "--hostname", "github.com", "--web", "--scopes",
        "read:project",
      ]
    case .review(let pr):
      guard let url = pr.url else { throw Problem("Invalid GitHub pull request link.") }
      let launch = try ClaudeLaunch(claude, catalog: catalog)
      return launch.prefix + ["\(launch.skill) \(url.absoluteString)"]
    }
  }

  func shell(claude: ClaudeOptions, catalog: ClaudeCatalog? = nil) throws -> String {
    try arguments(claude: claude, catalog: catalog).map {
      "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }.joined(separator: " ")
  }
}
