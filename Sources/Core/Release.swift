import CryptoKit
import Foundation

struct AppBuild: Codable, Equatable, Sendable {
  let bundleID: String
  let version: String
  let number: Int
  let minimumOS: String

  var label: String { "Version \(version) · Build \(number)" }

  static func read(_ app: URL) throws -> Self {
    let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
    guard
      let info = try PropertyListSerialization.propertyList(from: data, format: nil)
        as? [String: Any],
      let id = info["CFBundleIdentifier"] as? String, id == "dev.vianch.PRList",
      let version = info["CFBundleShortVersionString"] as? String,
      let build = info["CFBundleVersion"] as? String, let number = Int(build), number > 0,
      let minimum = info["LSMinimumSystemVersion"] as? String,
      info["CFBundleExecutable"] as? String == "PR List"
    else { throw Problem("This is not a valid PR List app.") }
    return Self(bundleID: id, version: version, number: number, minimumOS: minimum)
  }

  static func verificationKey(in app: URL) throws -> Data {
    let file = app.appendingPathComponent("Contents/Resources/UpdateKey.txt")
    let text = try String(contentsOf: file, encoding: .utf8)
    guard let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines))
    else { throw Problem("Missing update verification key.") }
    return raw
  }
}

struct Release: Codable, Equatable, Sendable {
  static let archiveName = "PR-List-macOS.zip"
  static let manifestName = "update.json"
  static let maxBytes = 128 * 1024 * 1024

  let app: AppBuild
  let bytes: Int
  let sha256: Data

  init(app: AppBuild, archive: Data) {
    self.app = app
    bytes = archive.count
    sha256 = Data(SHA256.hash(data: archive))
  }

  func payload() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }

  func verify(archive: Data) throws {
    guard archive.count == bytes, Data(SHA256.hash(data: archive)) == sha256 else {
      throw Problem("The download doesn’t match its signed release. Installation stopped.")
    }
  }

  func isNewer(
    than current: AppBuild,
    system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
  ) throws -> Bool {
    guard app.bundleID == current.bundleID, (1...Self.maxBytes).contains(bytes),
      app.number > 0, app.version.wholeMatch(of: /[0-9]+(\.[0-9]+){0,2}/) != nil,
      app.minimumOS.wholeMatch(of: /[0-9]+(\.[0-9]+){0,2}/) != nil
    else { throw Problem("The release metadata is invalid for PR List.") }
    guard app.number > current.number else { return false }
    let os = "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
    guard os.compare(app.minimumOS, options: .numeric) != .orderedAscending else {
      throw Problem("This update requires macOS \(app.minimumOS) or later.")
    }
    return true
  }
}

struct SignedRelease: Codable {
  let release: Release
  let signature: Data

  static func verify(_ document: Data, key: Data) throws -> Release {
    let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: key)
    guard let envelope = try? JSONDecoder().decode(Self.self, from: document),
      publicKey.isValidSignature(envelope.signature, for: try envelope.release.payload())
    else { throw Problem("PR List couldn’t verify the publisher’s signature.") }
    return envelope.release
  }
}
