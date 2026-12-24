import Foundation

struct Directory: Sendable {
  var organizations: [String] = []
  var repositories: [String] = []
  var teams: [String] = []
  var warnings: [String] = []
}

struct Sources: Codable, Equatable, Sendable {
  static let mentions = "mentions:@me"
  var organizations: Set<String> = []
  var repositories: Set<String> = []
  var teams: Set<String> = []
  var direct = true

  static func suggested(_ directory: Directory) -> Sources {
    let names = [
      "portal", "web-monorepo", "platform", "venue-ui", "calendar", "calendar-ui",
      "tt-react-calendar",
    ]
    let defaults = names.map { "todaytix/\($0)" }
    let repositories = directory.repositories.filter { defaults.contains($0.lowercased()) }
    return Sources(repositories: Set(repositories), teams: Set(directory.teams))
  }

  var searches: [String] {
    let repos = repositories.filter { !organizations.contains(String($0.prefix { $0 != "/" })) }
    var filters = organizations.sorted().map { "org:\($0)" }
    filters += repos.sorted().map { "repo:\($0)" }
    filters += teams.sorted().map { "team-review-requested:\($0)" }
    if direct { filters += ["user-review-requested:@me", "assignee:@me", Self.mentions] }
    return filters
  }

  func includes(_ pr: PullRequest, login: String) -> Bool {
    organizations.contains(pr.organization) || repositories.contains(pr.repo)
      || (direct && pr.isForMe(login)) || !teams.isDisjoint(with: pr.reviewers)
  }
}

struct Preferences {
  let login: String
  var defaults = UserDefaults.standard

  var sources: Sources? {
    guard let data = defaults.data(forKey: "sources.\(login)") else { return nil }
    return try? JSONDecoder().decode(Sources.self, from: data)
  }

  func save(_ sources: Sources) {
    defaults.set(try? JSONEncoder().encode(sources), forKey: "sources.\(login)")
  }

  var dismissals: [String: String] {
    get { defaults.dictionary(forKey: "dismissed.\(login)") as? [String: String] ?? [:] }
    nonmutating set { defaults.set(newValue, forKey: "dismissed.\(login)") }
  }
}
