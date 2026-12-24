import Foundation

struct Problem: LocalizedError, Sendable {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

enum CLI {
  static func accounts() async throws -> [String] {
    let data = try await run([
      "auth", "status", "--hostname", "github.com", "--json", "hosts", "--jq",
      #".hosts["github.com"][] | select(.state == "success") | .login"#,
    ])
    return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).sorted()
  }

  static func activate(_ login: String) async throws {
    _ = try await run(["auth", "switch", "--hostname", "github.com", "--user", login])
  }

  static func locate(_ name: String) throws -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let paths = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "/usr/bin"]
    guard
      let path = paths.map({ "\($0)/\(name)" }).first(where: FileManager.default.isExecutableFile)
    else {
      throw Problem(
        name == "gh"
          ? "Install GitHub CLI to connect this Mac." : "Install Claude Code to start a review.")
    }
    return path
  }

  static func run(_ arguments: [String], credential: String? = nil) async throws -> Data {
    try await Task.detached {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: try locate("gh"))
      process.arguments = arguments
      process.environment = ProcessInfo.processInfo.environment.merging(
        ["GH_PROMPT_DISABLED": "1", "GH_PAGER": "cat", "GH_HOST": "github.com"]
      ) { _, new in new }
      if let credential { process.environment?["GH_TOKEN"] = credential }
      process.standardInput = FileHandle.nullDevice
      let output = Pipe()
      let errors = Pipe()
      process.standardOutput = output
      process.standardError = errors
      try process.run()
      let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
      DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: deadline)
      defer { deadline.cancel() }
      let stderr = Task.detached { errors.fileHandleForReading.readDataToEndOfFile() }
      let data = output.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      let detail = String(decoding: await stderr.value, as: UTF8.self)
      guard process.terminationStatus == 0 else {
        if arguments.contains("graphql"),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          json["errors"] != nil
        {
          return data
        }
        let message = detail.split(separator: "\n").first.map(String.init)
        throw Problem(message ?? "GitHub did not respond. Check your connection and retry.")
      }
      return data
    }.value
  }
}

struct GitHub: Sendable {
  typealias Transport = @Sendable ([String]) async throws -> Data
  let call: Transport
  private let usesCLI: Bool

  init(call: Transport? = nil) {
    usesCLI = call == nil
    self.call = call ?? { try await CLI.run(["api", "--hostname", "github.com"] + $0) }
  }

  func approvalSession(_ account: String) async throws -> GitHub {
    guard usesCLI else { return self }
    guard try await login() == account else { throw Problem("GitHub account changed.") }
    let data = try await CLI.run(["auth", "token", "--hostname", "github.com", "--user", account])
    let credential = String(decoding: data, as: UTF8.self).trimmingCharacters(
      in: .whitespacesAndNewlines)
    guard !credential.isEmpty else { throw Problem("Please reconnect to GitHub.") }
    return GitHub { args in
      try await CLI.run(["api", "--hostname", "github.com"] + args, credential: credential)
    }
  }

  func login() async throws -> String {
    let data = try await call(["user", "--jq", ".login"])
    let login = String(decoding: data, as: UTF8.self).trimmingCharacters(
      in: .whitespacesAndNewlines)
    guard !login.isEmpty else { throw Problem("Connect to GitHub to continue.") }
    return login
  }

  private func list(_ path: String, _ field: String) async throws -> [String] {
    let data = try await call(["\(path)?per_page=100", "--paginate", "--jq", ".[] | \(field)"])
    return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).sorted {
      $0.localizedStandardCompare($1) == .orderedAscending
    }
  }

  func directory() async -> Directory {
    async let repos = list("user/repos", ".full_name")
    async let teams = list("user/teams", #".organization.login + "/" + .slug"#)
    async let orgs = list("user/orgs", ".login")
    var directory = Directory()
    do { directory.organizations = try await orgs } catch {
      directory.warnings.append("Organizations unavailable. \(error.localizedDescription)")
    }
    do { directory.teams = try await teams } catch {
      directory.warnings.append("Teams unavailable. \(error.localizedDescription)")
    }
    do { directory.repositories = try await repos } catch {
      directory.warnings.append("Repositories unavailable. \(error.localizedDescription)")
    }
    return directory
  }

  func graph<T: Decodable>(_ query: String, allowMissingNodes: Bool = false) async throws -> T {
    let data = try await call(["graphql", "-f", "query=\(query)"])
    let envelope = try JSONDecoder().decode(Response<T>.self, from: data)
    if let error = envelope.errors?.first(where: { !allowMissingNodes || !$0.missingNode }) {
      throw Problem(error.message)
    }
    guard let result = envelope.data else { throw Problem("GitHub returned an empty result.") }
    return result
  }

  private struct Response<T: Decodable>: Decodable {
    struct Issue: Decodable {
      let message: String
      let missingNode: Bool
      enum Keys: String, CodingKey { case message, type, path }

      init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        message = try fields.decode(String.self, forKey: .message)
        let type = try fields.decodeIfPresent(String.self, forKey: .type)
        var path = try? fields.nestedUnkeyedContainer(forKey: .path)
        let root = try? path?.decode(String.self)
        missingNode =
          ["NOT_FOUND", "FORBIDDEN"].contains(type ?? "") && root == "nodes" && path?.count == 2
      }
    }
    let data: T?
    let errors: [Issue]?
  }
}
