import Foundation

struct UpdateSource: Equatable, Sendable {
  static var localFolder: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("PR List/Updates", isDirectory: true)
  }

  let directory: URL

  init(_ input: String) throws {
    let source = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if source.isEmpty {
      directory = Self.localFolder
    } else if source.hasPrefix("/") || source.hasPrefix("~/") {
      directory = URL(fileURLWithPath: (source as NSString).expandingTildeInPath, isDirectory: true)
    } else {
      guard let url = URL(string: source), url.scheme?.lowercased() == "https",
        let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
        url.query == nil, url.fragment == nil
      else { throw Problem("Choose a folder or enter an HTTPS address without credentials.") }
      directory =
        url.lastPathComponent == Release.manifestName ? url.deletingLastPathComponent() : url
    }
  }

  func check(current: AppBuild, key: Data) async throws -> Release? {
    let data = try await download(Release.manifestName, limit: 64 * 1024)
    let release = try SignedRelease.verify(data, key: key)
    return try release.isNewer(than: current) ? release : nil
  }

  func archive(for release: Release) async throws -> Data {
    let data = try await download(Release.archiveName, limit: release.bytes)
    try release.verify(archive: data)
    return data
  }

  private func download(_ name: String, limit: Int) async throws -> Data {
    let location = directory.appendingPathComponent(name)
    let tooLarge = Problem("The update file is larger than expected.")
    if location.isFileURL {
      guard let file = try? FileHandle(forReadingFrom: location) else {
        throw Problem(
          "Can’t read \(name). Choose a release folder containing update.json and the ZIP.")
      }
      defer { try? file.close() }
      let data = try file.read(upToCount: limit + 1) ?? Data()
      guard data.count <= limit else { throw tooLarge }
      return data
    }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.timeoutIntervalForRequest = 30
    configuration.timeoutIntervalForResource = 120
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    let (stream, response) = try await session.bytes(from: location)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200,
      http.url?.scheme?.lowercased() == "https"
    else { throw Problem("Couldn’t fetch \(name) from the update server.") }
    guard response.expectedContentLength <= Int64(limit) else { throw tooLarge }
    var data = Data()
    for try await byte in stream {
      guard data.count < limit else { throw tooLarge }
      data.append(byte)
    }
    return data
  }
}
