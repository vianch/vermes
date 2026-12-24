import Foundation
import Testing

@testable import InboxCore

private func data(_ text: String) -> Data { Data(text.utf8) }

func sample(
  _ state: String = "OPEN", head: String = "abc", repo: String = "Org/Repo",
  author: String = "ann", draft: Bool = false, reviewers: Bool = true
) -> String {
  let list =
    reviewers
    ? #"{"requestedReviewer":{"login":"me"}},{"requestedReviewer":{"combinedSlug":"Org/web"}}"# : ""
  return """
    {"id":"pr1","number":23,"title":"Add helper $(echo hi)","bodyText":"Long summary",
     "isDraft":\(draft),"headRefOid":"\(head)","state":"\(state)","author":{"login":"\(author)"},
     "updatedAt":"2026-09-18T01:23:45Z","repository":{"nameWithOwner":"\(repo)"},"additions":30,"deletions":9,
     "projectItems":{"nodes":[{"project":{"title":"Tickets"}}]},
     "reviewRequests":{"nodes":[\(list)]},"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"SUCCESS"}}}]}}
    """
}

func pull(_ json: String) throws -> PullRequest {
  try JSONDecoder().decode(PullRequest.self, from: data(json))
}

private actor Stub {
  var answers: [String]
  var calls = [[String]]()
  init(_ answers: [String]) { self.answers = answers }
  func answer(_ arguments: [String]) throws -> Data {
    calls.append(arguments)
    guard !answers.isEmpty else { throw Problem("Unexpected API call") }
    return data(answers.removeFirst())
  }
  nonisolated var api: GitHub { GitHub { try await self.answer($0) } }
}

private func page(_ nodes: String = "", more: Bool = false, mentions: String = "") -> String {
  """
    {"data":{
      "s0":{"issueCount":1,"nodes":[\(nodes)],"pageInfo":{"hasNextPage":\(more),"endCursor":"next"}},
      "s1":{"issueCount":0,"nodes":[],"pageInfo":{"hasNextPage":false}},
      "s2":{"issueCount":1,"nodes":[\(mentions)],"pageInfo":{"hasNextPage":false}}
    }}
  """
}

@Test func mentionsOutsideSelectedProjects() async throws {
  let stub = Stub([page(mentions: #"{"id":"pr1"}"#), details(sample(reviewers: false))])
  let result = try await stub.api.snapshot(login: "me", sources: Sources(), previous: [])
  let pr = try #require(result.rows.first)
  #expect(pr.mentionsViewer == true)
  #expect(Folder.mine.includes(pr, login: "me", teams: [], dismissed: [:]))
  #expect(!Sources(direct: false).includes(pr, login: "me"))
  #expect(await stub.calls.first?.last?.contains("mentions:me") == true)
  #expect(await stub.calls.last?.last?.contains("assignees(") == true)
}
private func details(_ pr: String, viewer: String = "me") -> String {
  #"{"data":{"viewer":{"login":"\#(viewer)"},"nodes":[\#(pr)]}}"#
}

@Test func previewKeepsLineBreaksAndLetsTheViewWrapLongText() throws {
  let paragraph = String(repeating: "A long description. ", count: 24)
  let json = sample().replacingOccurrences(
    of: "Long summary", with: "First line\\n\\nSecond line\\n\(paragraph)")
  let pr = try pull(json)
  #expect(pr.preview == "First line\nSecond line\n\(paragraph.dropLast())")
  #expect(pr.bodyText == "First line\n\nSecond line\n\(paragraph)")
}

@Test func rowsAndFilters() throws {
  let pr = try pull(sample())
  #expect(pr.checks == "SUCCESS")
  #expect(pr.reviewers == ["me", "Org/web"])
  #expect(
    Filters(query: "long", repository: "Org/Repo", project: "Tickets", reviewer: "Org/web").matches(
      pr))
  #expect(!Filters(reviewer: "Org/other").matches(pr))
  #expect(Sources(teams: ["Org/web"], direct: false).includes(pr, login: "other"))
  #expect(!Sources(teams: ["Org/other"], direct: false).includes(pr, login: "me"))
  #expect(Folder.mine.includes(pr, login: "me", teams: [], dismissed: [:]))
  #expect(Folder.teams.includes(pr, login: "me", teams: ["Org/web"], dismissed: [:]))
  #expect(!Folder.open.includes(pr, login: "me", teams: [], dismissed: ["pr1": "abc"]))
  #expect(Folder.dismissed.includes(pr, login: "me", teams: [], dismissed: ["pr1": "abc"]))
  #expect(Folder.open.includes(pr, login: "me", teams: [], dismissed: ["pr1": "old"]))
}

@Test func paginationDeduplicationAndUpdates() async throws {
  let id = #"{"id":"pr1"}"#
  let stub = Stub([page(id, more: true), page(id), details(sample(head: "def"))])
  let snapshot = try await stub.api.snapshot(
    login: "me", sources: Sources(), previous: [pull(sample())])
  #expect(snapshot.rows.map(\.headRefOid) == ["def"])
  #expect(await stub.calls[1].last?.contains("next") == true)
}

@Test(arguments: ["CLOSED", "MERGED", "OPEN"])
func disappearanceIsReconciled(_ state: String) async throws {
  let stub = Stub([page(), details(sample(state, reviewers: false))])
  let snapshot = try await stub.api.snapshot(
    login: "me", sources: Sources(), previous: [pull(sample())])
  #expect(snapshot.rows.map(\.state.rawValue) == (state == "OPEN" ? [] : [state]))
}

@Test func permissionsFallback() async throws {
  let stub = Stub([
    page(#"{"id":"pr1"}"#), #"{"errors":[{"message":"Missing read:project"}]}"#, details(sample()),
  ])
  let result = try await stub.api.snapshot(login: "me", sources: Sources(), previous: [])
  #expect(result.rows.count == 1 && result.warnings.count == 1)
  #expect(await stub.calls.last?.last?.contains("projectItems") == false)
}

@Test func approvalIsPinned() async throws {
  let stub = Stub([details(sample()), ""])
  try await stub.api.approve(pull(sample()), login: "me")
  let calls = await stub.calls
  #expect(
    calls.last == [
      "repos/Org/Repo/pulls/23/reviews", "--method", "POST",
      "-f", "event=APPROVE", "-f", "commit_id=abc", "--silent",
    ])
}

@Test func unsafeApprovalsDoNotWrite() async throws {
  for response in [
    details(sample(head: "other")), details(sample("CLOSED")), details(sample(author: "me")),
    details(sample(), viewer: "other"), details(sample(draft: true)),
    details(sample(repo: "Different/R")),
  ] {
    let stub = Stub([response])
    await #expect(throws: Problem.self) { try await stub.api.approve(pull(sample()), login: "me") }
    #expect(await stub.calls.count == 1)
  }
}

@Test func commandContainsOnlyCanonicalURL() throws {
  let options = ClaudeOptions(folder: "/tmp", executable: "/bin/echo", skill: "/review-pr")
  let args = try TerminalCommand.review(pull(sample())).arguments(claude: options)
  #expect(args.suffix(2) == ["/bin/echo", "/review-pr https://github.com/Org/Repo/pull/23"])
  #expect(throws: Problem.self) {
    try TerminalCommand.review(pull(sample(repo: "org/$(other)"))).arguments(claude: options)
  }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PR_LIST_LIVE"] == "1"))
func liveReadOnly() async throws {
  let api = GitHub()
  let login = try await api.login()
  let directory = await api.directory()
  let sources = Sources.suggested(directory)
  let feed = try await api.snapshot(login: login, sources: sources, previous: [])
  print(
    "Repos \(directory.repositories.count), teams \(directory.teams.count), orgs \(directory.organizations.count), default repos \(sources.repositories.count), rows \(feed.rows.count), warnings \(directory.warnings + feed.warnings)"
  )
  #expect(Set(feed.rows.map(\.id)).count == feed.rows.count)
  #expect(feed.rows.allSatisfy { $0.url != nil })
}

@Test func visiblePagesAndBounds() {
  #expect(Page.sizes == [10, 15, 25, 50, 100])
  for size in Page.sizes {
    #expect(Page(total: 0, size: size, requested: 2).range.isEmpty)
    #expect(Page(total: size + 2, size: size, requested: 2).range == size..<(size + 2))
    #expect(Page(total: size, size: size, requested: 5).number == 1)
    #expect(Page(total: 2 * size, size: size, requested: 0).range == 0..<size)
  }
}

@Test func allHeadersReverseAcrossPages() throws {
  let rows = try (1...16).map { index in
    try pull(
      sample(author: "dev\(index)")
        .replacingOccurrences(of: "pr1", with: "id\(index)")
        .replacingOccurrences(of: "Add helper", with: "Title \(index)")
        .replacingOccurrences(of: "\"additions\":30", with: "\"additions\":\(index)"))
  }
  for column in TableOrder.Column.allCases {
    var sort = TableOrder()
    sort.toggle(column)
    let first = sort.sorted(rows, login: "me")
    sort.toggle(column)
    let second = sort.sorted(rows, login: "me")
    #expect(first.map(\.id) == Array(second.map(\.id).reversed()))
    if column == .changes {
      #expect(first.first?.additions == 16)
      #expect(second[10].additions == 11)
    }
    if column == .author { #expect(first[1].byline == "dev2") }
  }
}

@Test func inaccessibleNodeDoesNotBlockRemainingRows() async throws {
  let json = """
    {"data":{"viewer":{"login":"me"},"nodes":[null,\(sample())]},
     "errors":[{"message":"No access","type":"NOT_FOUND","path":["nodes",0]}]}
    """
  let stub = Stub([page(#"{"id":"pr1"},{"id":"missing"}"#), json])
  let snapshot = try await stub.api.snapshot(login: "me", sources: Sources(), previous: [])
  #expect(snapshot.rows.map(\.id) == ["pr1"])
  #expect(snapshot.warnings.count == 1)
}

@Test func requestedReviewerAndProjectOnSecondPage() async throws {
  let partial = sample(reviewers: false).replacingOccurrences(
    of: #""reviewRequests":{"nodes":[]"#,
    with: #""reviewRequests":{"pageInfo":{"hasNextPage":true,"endCursor":"r"},"nodes":[]"#
  ).replacingOccurrences(
    of: #""projectItems":{"nodes""#,
    with: #""projectItems":{"pageInfo":{"hasNextPage":true,"endCursor":"p"},"nodes""#
  )
  let next = """
    {"data":{"viewer":{"login":"me"},"node":{
        "reviewRequests":{"nodes":[{"requestedReviewer":{"login":"me"}}]},
        "projectItems":{"nodes":[{"project":{"title":"Second"}}]}
    }}}
    """
  let stub = Stub([page(#"{"id":"pr1"}"#), details(partial), next])
  let snapshot = try await stub.api.snapshot(login: "me", sources: Sources(), previous: [])
  #expect(snapshot.rows.first?.projects == ["Tickets", "Second"])
  #expect(snapshot.rows.first?.reviewers == ["me"])
}
