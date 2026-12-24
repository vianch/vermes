import CryptoKit
import Darwin
import Foundation

@main @MainActor
struct Publisher {
  private static let files = FileManager.default
  private static let root = URL(fileURLWithPath: files.currentDirectoryPath)
  private static let publicFile = root.appendingPathComponent("Sources/UpdateKey.txt")
  private static let secret = UpdateSource.localFolder.deletingLastPathComponent()
    .appendingPathComponent("Signing/ed25519.key")

  static func main() {
    do {
      switch CommandLine.arguments.dropFirst().first {
      case "init": try initialize()
      case "release": try publish()
      default: throw Problem("Expected init or release.")
      }
    } catch {
      FileHandle.standardError.write(Data("Release failed. \(error.localizedDescription)\n".utf8))
      exit(1)
    }
  }

  private static func initialize() throws {
    guard !files.fileExists(atPath: publicFile.path), !files.fileExists(atPath: secret.path) else {
      throw Problem("A public or private key already exists. Existing keys have been left intact.")
    }
    let key = Curve25519.Signing.PrivateKey()
    try files.createDirectory(
      at: secret.deletingLastPathComponent(),
      withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let previous = umask(0o077)
    defer { umask(previous) }
    try key.rawRepresentation.write(to: secret, options: .withoutOverwriting)
    let publicText = key.publicKey.rawRepresentation.base64EncodedString() + "\n"
    try Data(publicText.utf8).write(to: publicFile, options: .withoutOverwriting)
    try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: publicFile.path)
    print(
      "Created the public key and a private key outside the repository. Back up the private key securely."
    )
  }

  private static func publish() throws {
    let dist = root.appendingPathComponent("dist")
    let bundle = dist.appendingPathComponent("PR List.app")
    let app = try AppBuild.read(bundle)
    guard files.fileExists(atPath: secret.path) else {
      throw Problem("The publisher’s private key is missing. Use make package for a local build.")
    }
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: secret))
    guard try AppBuild.verificationKey(in: bundle) == key.publicKey.rawRepresentation else {
      throw Problem("The app does not trust this signing key.")
    }
    let bytes = try Data(contentsOf: dist.appendingPathComponent(Release.archiveName))
    let release = Release(app: app, archive: bytes)
    let signature = try key.signature(for: release.payload())
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let manifest = try encoder.encode(SignedRelease(release: release, signature: signature))
    let local = UpdateSource.localFolder
    let previous = local.appendingPathComponent(Release.manifestName)
    if files.fileExists(atPath: previous.path) {
      let old = try SignedRelease.verify(
        Data(contentsOf: previous), key: key.publicKey.rawRepresentation)
      guard old == release || old.app.number < app.number else {
        throw Problem("Increase CURRENT_PROJECT_VERSION before publishing a new build.")
      }
    }
    for folder in [dist.appendingPathComponent("updates"), local] {
      try files.createDirectory(at: folder, withIntermediateDirectories: true)
      try bytes.write(to: folder.appendingPathComponent(Release.archiveName), options: .atomic)
      try manifest.write(to: folder.appendingPathComponent(Release.manifestName), options: .atomic)
      print("\(app.label) → \(folder.path)")
    }
  }
}
