import Darwin
import Foundation

struct UpdateInstaller: Sendable {
  let installed: URL
  let current: AppBuild
  let key: Data

  init(installed: URL) throws {
    self.installed = installed
    current = try AppBuild.read(installed)
    key = try AppBuild.verificationKey(in: installed)
  }

  func check(_ source: UpdateSource) async throws -> Release? {
    try await source.check(current: current, key: key)
  }

  func install(
    _ release: Release, from source: UpdateSource,
    relaunch: @MainActor @Sendable (URL) async throws -> Void
  ) async throws {
    let files = FileManager.default
    guard try release.isNewer(than: current),
      try installed.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
      files.isWritableFile(atPath: installed.deletingLastPathComponent().path)
    else { throw Problem("Move PR List to a writable Applications folder and try again.") }
    // The document might have changed since the user saw the update offer.
    guard try await check(source) == release else {
      throw Problem("The available release changed. Check for updates again.")
    }
    let data = try await source.archive(for: release)
    let staging = try files.url(
      for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: installed, create: true)
    var keepBackup = false
    defer { if !keepBackup { try? files.removeItem(at: staging) } }
    let zip = staging.appendingPathComponent(Release.archiveName)
    try data.write(to: zip, options: .atomic)
    try run("/usr/bin/ditto", ["-x", "-k", zip.path, staging.path])
    let candidate = staging.appendingPathComponent("PR List.app", isDirectory: true)
    try run(
      "/usr/bin/codesign",
      ["--verify", "--strict", "--deep", "--all-architectures", candidate.path])
    guard try AppBuild.read(candidate) == release.app,
      try AppBuild.verificationKey(in: candidate) == key,
      try AppBuild.read(installed) == current,
      try AppBuild.verificationKey(in: installed) == key
    else { throw Problem("The app identity, version or publisher changed. Installation stopped.") }
    try Task.checkCancellation()
    // Both directories are on the same volume. Keep the old bundle until the new one launches.
    try exchange(with: candidate)
    do {
      try await relaunch(installed)
    } catch {
      do {
        try exchange(with: candidate)
      } catch {
        keepBackup = true
        throw Problem("Couldn’t restore PR List. The previous copy is at \(candidate.path).")
      }
      throw Problem("The new version couldn’t start. PR List restored the previous version.")
    }
  }

  private func exchange(with candidate: URL) throws {
    guard renamex_np(installed.path, candidate.path, UInt32(RENAME_SWAP)) == 0 else {
      throw Problem("Can’t replace PR List here. Check write access to the Applications folder.")
    }
  }

  private func run(_ executable: String, _ arguments: [String]) throws {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: executable)
    task.arguments = arguments
    task.standardInput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    task.standardOutput = FileHandle.nullDevice
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else {
      throw Problem("Couldn’t unpack or verify the new app. Your installed copy is unchanged.")
    }
  }
}
