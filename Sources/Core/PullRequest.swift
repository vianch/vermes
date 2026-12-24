import Foundation

struct PullRequest: Identifiable, Decodable, Sendable {
  enum State: String, Decodable {
    case open = "OPEN"
    case merged = "MERGED"
    case closed = "CLOSED"
  }

  struct Repository: Decodable { let nameWithOwner: String }
  struct User: Decodable { let login: String }
  struct PageInfo: Decodable {
    let hasNextPage: Bool
    let endCursor: String?
  }
  struct Nodes<T: Decodable & Sendable>: Decodable, Sendable {
    var nodes: [T?]
    var pageInfo: PageInfo?
    var next: String? { pageInfo?.hasNextPage == true ? pageInfo?.endCursor : nil }
    mutating func append(_ more: Self) {
      nodes += more.nodes
      pageInfo = more.pageInfo
    }
  }
  struct Request: Decodable {
    struct Reviewer: Decodable {
      let login: String?
      let combinedSlug: String?
    }
    let requestedReviewer: Reviewer?
  }
  struct Item: Decodable {
    struct Project: Decodable { let title: String }
    let project: Project?
  }
  struct Revision: Decodable {
    struct Commit: Decodable {
      struct Checks: Decodable { let state: String }
      let statusCheckRollup: Checks?
    }
    let commit: Commit
  }
  struct Review: Decodable {
    struct Head: Decodable { let oid: String }
    let state: String
    let commit: Head?
  }

  let id: String
  let number: Int
  let repository: Repository
  let title: String
  let bodyText: String
  let author: User?
  let state: State
  let isDraft: Bool
  let headRefOid: String
  let updatedAt: String
  let additions: Int
  let deletions: Int
  let reviewDecision: String?
  let viewerLatestReview: Review?
  let assignees: Nodes<User>?
  var mentionsViewer: Bool?
  var reviewRequests: Nodes<Request>
  var projectItems: Nodes<Item>?
  let commits: Nodes<Revision>

  var preview: String {
    bodyText.replacingOccurrences(
      of: "[🟦🟩🟥🟨🟧🟪⬛⬜]{3,}", with: "", options: .regularExpression
    )
    .split(whereSeparator: \.isNewline)
    .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    .filter { !$0.isEmpty }
    .joined(separator: "\n")
  }
  var repo: String { repository.nameWithOwner }
  var organization: String { String(repo.prefix { $0 != "/" }) }
  var name: String { String(repo.split(separator: "/").last ?? "") }
  var byline: String { author?.login ?? "ghost" }
  var url: URL? {
    guard number > 0, repo.wholeMatch(of: /[a-zA-Z0-9-]+\/[a-zA-Z0-9_.-]+/) != nil,
      name != ".", name != ".."
    else { return nil }
    return URL(string: "https://github.com/\(repo)/pull/\(number)")
  }
  var reviewers: [String] {
    reviewRequests.nodes.compactMap {
      $0?.requestedReviewer?.combinedSlug ?? $0?.requestedReviewer?.login
    }
  }
  var assignedLogins: [String] { assignees?.nodes.compactMap { $0?.login } ?? [] }

  func isForMe(_ login: String) -> Bool {
    !login.isEmpty
      && (reviewers.contains(login) || assignedLogins.contains(login) || mentionsViewer == true)
  }
  var projects: [String] { projectItems?.nodes.compactMap { $0?.project?.title } ?? [] }
  var checks: String? { commits.nodes.first??.commit.statusCheckRollup?.state }
  var approvedByMe: Bool {
    viewerLatestReview?.state == "APPROVED" && viewerLatestReview?.commit?.oid == headRefOid
  }
  func canApprove(_ login: String) -> Bool {
    !login.isEmpty && state == .open && !isDraft && byline != login && !approvedByMe && url != nil
  }
}

enum Folder: String, CaseIterable, Identifiable {
  case open = "Open"
  case mine = "For me"
  case teams = "My teams"
  case all = "All activity"
  case merged = "Merged"
  case closed = "Closed"
  case dismissed = "Dismissed"

  var id: Self { self }

  func includes(_ pr: PullRequest, login: String, teams: Set<String>, dismissed: [String: String])
    -> Bool
  {
    let hidden = dismissed[pr.id] == pr.headRefOid
    if self == .dismissed { return hidden }
    guard !hidden else { return false }
    switch self {
    case .all: return true
    case .open: return pr.state == .open
    case .mine: return pr.state == .open && pr.isForMe(login)
    case .teams: return pr.state == .open && !teams.isDisjoint(with: pr.reviewers)
    case .merged: return pr.state == .merged
    case .closed: return pr.state == .closed
    case .dismissed: return false
    }
  }
}

struct Filters: Equatable {
  var query = ""
  var repository = ""
  var project = ""
  var reviewer = ""

  func matches(_ pr: PullRequest) -> Bool {
    guard repository.isEmpty || repository == pr.repo,
      project.isEmpty || pr.projects.contains(project),
      reviewer.isEmpty || pr.reviewers.contains(reviewer)
    else { return false }
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return needle.isEmpty
      || [pr.title, pr.repo, pr.byline, "#\(pr.number)", pr.bodyText]
        .contains { $0.localizedCaseInsensitiveContains(needle) }
  }
}
