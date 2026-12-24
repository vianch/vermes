import Foundation

struct ClaudeOptions: Codable, Equatable, Sendable {
  var folder = "~/.claude"
  var executable = ""
  var skill = ""

  static func command(_ value: String) throws -> String {
    let name = value.hasPrefix("/") ? String(value.dropFirst()) : value
    guard name.wholeMatch(of: /[a-zA-Z0-9][a-zA-Z0-9_-]*(?:[:.][a-zA-Z0-9][a-zA-Z0-9_-]*)*/) != nil
    else {
      throw Problem("Enter one skill like /review-pr or /vistack:review-pr, without arguments.")
    }
    return "/" + name
  }
}

extension Preferences {
  var claude: ClaudeOptions {
    get {
      guard let data = defaults.data(forKey: "claude.\(login)"),
        let value = try? JSONDecoder().decode(ClaudeOptions.self, from: data)
      else { return ClaudeOptions() }
      return value
    }
    nonmutating set {
      defaults.set(try? JSONEncoder().encode(newValue), forKey: "claude.\(login)")
    }
  }
}

/// Detect installed files without executing Claude, loading hooks or reading login data.
struct ClaudeCatalog: Sendable {
  let home: URL
  let folders: [String]
  let executables: [String]
  let root: URL?
  let plugin: String?
  let skills: [String: [String]]
  let hasViStackAlias: Bool

  var aliasWarning: String? {
    guard hasViStackAlias, skills["vistack"]?.contains("/vistack:review-pr") != true else {
      return nil
    }
    return
      "The /review-pr alias needs viStack. Enable it or choose another skill in Settings → Claude reviews."
  }

  var automatic: String? {
    let name = plugin ?? "vistack"
    if skills[name]?.contains("/\(name):review-pr") == true { return "/\(name):review-pr" }
    if !hasViStackAlias && skills[""]?.contains("/review-pr") == true { return "/review-pr" }
    return nil
  }

  init(
    folder: String, home: URL = FileManager.default.homeDirectoryForCurrentUser,
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) {
    self.home = home
    let root = Self.path(folder, home: home).flatMap { Self.isDirectory($0) ? $0 : nil }
    self.root = root
    let plugin = root.flatMap { Self.manifest($0) }
    self.plugin = plugin
    skills = root.map { Self.discover(in: $0, plugin: plugin) } ?? [:]
    hasViStackAlias = plugin == nil && root.map(Self.isAlias) == true

    let local = Self.children(home).filter { $0.hasPrefix(".claude-") }.sorted().map { "~/\($0)" }
    var profiles = ["~/.claude"]
    for path in [environment["CLAUDE_CONFIG_DIR"] ?? "", "~/.config/claude"] + local {
      guard let url = Self.path(path, home: home),
        !profiles.contains(where: { Self.path($0, home: home) == url }),
        ["settings.json", "plugins/installed_plugins.json", "skills", "commands"].contains(
          where: { FileManager.default.fileExists(atPath: url.appending(path: $0).path) })
      else { continue }
      profiles.append(path)
    }
    folders = profiles
    let path = (environment["PATH"] ?? "").split(separator: ":").filter { $0.hasPrefix("/") }
    let candidates =
      ["~/.local/bin", "~/.claude/local", "~/.npm-global/bin"]
      + path.map(String.init) + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
    var binaries = [String]()
    for directory in candidates {
      guard let url = Self.path(directory + "/claude", home: home),
        Self.canRun(url), !binaries.contains(url.path)
      else { continue }
      binaries.append(url.path)
    }
    executables = binaries
  }

  static func path(_ value: String, home: URL) -> URL? {
    guard value.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
    if value.hasPrefix("~/") {
      return home.appending(path: String(value.dropFirst(2))).standardizedFileURL
    }
    guard value.hasPrefix("/") else { return nil }
    return URL(fileURLWithPath: value).standardizedFileURL
  }

  static func canRun(_ url: URL) -> Bool {
    FileManager.default.isExecutableFile(atPath: url.path)
      && (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey])
        .isRegularFile) == true
  }

  private static func isDirectory(_ url: URL) -> Bool {
    var directory: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
      && directory.boolValue
  }

  private static func children(_ url: URL) -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
  }

  private struct Manifest: Decodable { let name: String }
  private struct Settings: Decodable { let enabledPlugins: [String: Bool] }
  private struct Install: Decodable {
    let scope: String
    let installPath: String
  }
  private struct Registry: Decodable { let plugins: [String: [Install]] }

  private static func read<T: Decodable>(_ type: T.Type, _ file: URL) -> T? {
    guard let data = try? Data(contentsOf: file) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }

  private static func manifest(_ root: URL) -> String? {
    read(Manifest.self, root.appending(path: ".claude-plugin/plugin.json"))?.name
  }

  private static func isAlias(_ root: URL) -> Bool {
    let file = root.appending(path: "skills/review-pr/SKILL.md")
    guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
      let handle = try? FileHandle(forReadingFrom: file)
    else { return false }
    defer { try? handle.close() }
    guard let header = try? handle.read(upToCount: 4096) else { return false }
    return String(decoding: header, as: UTF8.self).contains(
      "<!-- vistack-alias target=vistack:review-pr ")
  }

  private static func discover(in root: URL, plugin: String?) -> [String: [String]] {
    if let plugin { return [plugin: commands(at: root, namespace: plugin)] }
    var groups = [String: [String]]()
    groups[""] = commands(at: root, namespace: "")
    let enabled = read(Settings.self, root.appending(path: "settings.json"))?.enabledPlugins
    let registry = read(Registry.self, root.appending(path: "plugins/installed_plugins.json"))
    for (id, installs) in registry?.plugins ?? [:] where enabled?[id] == true {
      guard let item = installs.first(where: { $0.scope == "user" }),
        item.installPath.hasPrefix("/"), let name = id.split(separator: "@").first
      else { continue }
      let directory = URL(fileURLWithPath: item.installPath)
      let namespace = manifest(directory) ?? String(name)
      groups[namespace] = commands(at: directory, namespace: namespace)
    }
    return groups.filter { !$0.value.isEmpty }
  }

  private static func commands(at root: URL, namespace: String) -> [String] {
    let skills = root.appending(path: "skills")
    let names = children(skills).filter {
      FileManager.default.fileExists(atPath: skills.appending(path: "\($0)/SKILL.md").path)
    }
    let legacy = children(root.appending(path: "commands")).filter { $0.hasSuffix(".md") }
      .map { String($0.dropLast(3)) }
    let prefix = namespace.isEmpty ? "" : namespace + ":"
    return Set((names + legacy).compactMap { try? ClaudeOptions.command(prefix + $0) }).sorted()
  }
}
