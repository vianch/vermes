import CryptoKit
import Foundation
import Testing

@testable import InboxCore

private func build(_ number: Int = 4, minimum: String = "14.0", id: String = "dev.vianch.PRList")
  -> AppBuild
{
  AppBuild(bundleID: id, version: "1.\(number)", number: number, minimumOS: minimum)
}

private func manifest(_ release: Release, _ publisher: Curve25519.Signing.PrivateKey) throws -> Data
{
  let signature = try publisher.signature(for: release.payload())
  return try JSONEncoder().encode(SignedRelease(release: release, signature: signature))
}

@Test func updateTrustAndCompatibility() throws {
  let key = Curve25519.Signing.PrivateKey()
  let data = Data("release".utf8)
  let release = Release(app: build(5), archive: data)
  let document = try manifest(release, key)
  let trusted = key.publicKey.rawRepresentation
  #expect(try SignedRelease.verify(document, key: trusted) == release)
  #expect(try release.isNewer(than: build(4)))
  #expect(try !release.isNewer(than: build(5)))
  #expect(try !release.isNewer(than: build(6)))
  let stranger = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
  #expect(throws: Problem.self) { try SignedRelease.verify(document, key: stranger) }
  let other = Release(app: build(6), archive: data)
  let altered = try JSONEncoder().encode(
    SignedRelease(release: other, signature: key.signature(for: release.payload())))
  #expect(throws: Problem.self) { try SignedRelease.verify(altered, key: trusted) }
  #expect(throws: Problem.self) { try release.verify(archive: Data("Release".utf8)) }
  #expect(throws: Problem.self) { try release.verify(archive: Data()) }
  #expect(throws: Problem.self) { try release.isNewer(than: build(id: "other.example")) }
  let future = Release(app: build(6, minimum: "99.1"), archive: data)
  #expect(throws: Problem.self) { try future.isNewer(than: build()) }
}

@Test func releaseLocations() throws {
  #expect(try UpdateSource("").directory == UpdateSource.localFolder)
  let https = try UpdateSource("https://updates.example.org/mac/update.json")
  #expect(https.directory.absoluteString == "https://updates.example.org/mac/")
  #expect(try UpdateSource("/tmp/test folder").directory.isFileURL)
  for invalid in [
    "http://example.org", "file:///var", "../updates", "https://name@host/a",
    "https://host/?token=abc",
  ] {
    #expect(throws: Problem.self) { try UpdateSource(invalid) }
  }
}

private func command(_ path: String, _ arguments: [String]) throws {
  let task = Process()
  task.executableURL = URL(fileURLWithPath: path)
  task.arguments = arguments
  try task.run()
  task.waitUntilExit()
  guard task.terminationStatus == 0 else { throw Problem("Failed to prepare the test app.") }
}

private func makeApp(at url: URL, build: AppBuild, key: Data, executable: URL) throws {
  let files = FileManager.default
  let contents = url.appendingPathComponent("Contents")
  for name in ["MacOS", "Resources"] {
    try files.createDirectory(
      at: contents.appendingPathComponent(name), withIntermediateDirectories: true)
  }
  try files.copyItem(at: executable, to: contents.appendingPathComponent("MacOS/PR List"))
  let plist = [
    "CFBundleExecutable": "PR List", "CFBundleIdentifier": build.bundleID,
    "CFBundleShortVersionString": build.version, "CFBundleVersion": String(build.number),
    "LSMinimumSystemVersion": build.minimumOS, "CFBundlePackageType": "APPL",
  ]
  try PropertyListEncoder().encode(plist).write(to: contents.appendingPathComponent("Info.plist"))
  try key.base64EncodedData().write(to: contents.appendingPathComponent("Resources/UpdateKey.txt"))
  try command("/usr/bin/codesign", ["--force", "--sign", "-", url.path])
}

@Test func signedUpdateAndLaunchRollback() async throws {
  let files = FileManager.default
  let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
  try files.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? files.removeItem(at: root) }
  let input = root.appendingPathComponent("fixture.swift")
  let executable = root.appendingPathComponent("fixture")
  try Data("print(\"fixture\")".utf8).write(to: input)
  try command("/usr/bin/xcrun", ["swiftc", input.path, "-o", executable.path])
  let key = Curve25519.Signing.PrivateKey()
  let current = root.appendingPathComponent("Managed Apps/PR List.app")
  let next = root.appendingPathComponent("Next/PR List.app")
  try makeApp(
    at: current, build: build(4), key: key.publicKey.rawRepresentation, executable: executable)
  try makeApp(
    at: next, build: build(5), key: key.publicKey.rawRepresentation, executable: executable)
  let zip = root.appendingPathComponent(Release.archiveName)
  try command("/usr/bin/ditto", ["-c", "-k", "--keepParent", next.path, zip.path])
  let archive = try Data(contentsOf: zip)
  let release = Release(app: build(5), archive: archive)
  let document = root.appendingPathComponent(Release.manifestName)
  try manifest(release, key).write(to: document)
  let updater = try UpdateInstaller(installed: current)
  let source = try UpdateSource(root.path)
  #expect(try await updater.check(source) == release)
  try Data("invalid".utf8).write(to: zip)
  await #expect(throws: Problem.self) {
    try await updater.install(release, from: source) { _ in
      Issue.record("Installed invalid archive")
    }
  }
  try archive.write(to: zip)
  let changed = Release(app: build(6), archive: archive)
  try manifest(changed, key).write(to: document)
  await #expect(throws: Problem.self) {
    try await updater.install(release, from: source) { _ in
      Issue.record("Installed different release")
    }
  }
  await #expect(throws: Problem.self) {
    try await updater.install(changed, from: source) { _ in Issue.record("Installed mislabeled app")
    }
  }
  try manifest(release, key).write(to: document)
  await #expect(throws: Problem.self) {
    try await updater.install(release, from: source) { target in
      #expect(try AppBuild.read(target) == build(5))
      throw Problem("Simulated launch failure")
    }
  }
  #expect(try AppBuild.read(current) == build(4))
  try await updater.install(release, from: source) { target in
    #expect(try AppBuild.read(target) == build(5))
    try command(target.appendingPathComponent("Contents/MacOS/PR List").path, [])
  }
  #expect(try AppBuild.read(current) == build(5))
  let updated = try UpdateInstaller(installed: current)
  #expect(try await updated.check(source) == nil)
}
