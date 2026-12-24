import Foundation

struct Snapshot: Sendable {
  var rows: [PullRequest] = []
  var warnings: [String] = []
}

private struct SearchPage: Decodable {
  struct Page: Decodable {
    let hasNextPage: Bool
    let endCursor: String?
  }
  struct Match: Decodable { let id: String }
  let nodes: [Match?]
  let pageInfo: Page
  let issueCount: Int
}

private struct ExtraMetadata: Decodable {
  struct Connections: Decodable {
    let reviewRequests: PullRequest.Nodes<PullRequest.Request>?
    let projectItems: PullRequest.Nodes<PullRequest.Item>?
  }
  let viewer: PullRequest.User
  let node: Connections
}

private struct Details: Decodable {
  let viewer: PullRequest.User
  let nodes: [PullRequest?]
}

private func literal<T: Encodable>(_ value: T) throws -> String {
  String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
}

extension GitHub {
  private func find(_ filters: [String], login: String) async throws -> (
    ids: Set<String>, mentions: Set<String>, warnings: [String]
  ) {
    var pending = filters.map { (filter: $0, after: "null") }
    var matches = Set<String>()
    var mentions = Set<String>()
    var warnings = Set<String>()
    while !pending.isEmpty {
      try Task.checkCancellation()
      let batch = Array(pending.prefix(10))
      pending.removeFirst(batch.count)
      let queries = try batch.enumerated().map { index, item in
        // Pin mention matches to the account whose inbox will receive the alert.
        let filter = item.filter == Sources.mentions ? "mentions:\(login)" : item.filter
        let term = try literal("is:pr is:open sort:updated-desc " + filter)
        return """
          s\(index):search(type:ISSUE, query:\(term), first:100, after:\(item.after)){
            issueCount nodes{... on PullRequest{id}} pageInfo{hasNextPage endCursor}
          }
          """
      }
      let pages: [String: SearchPage] = try await graph(
        "query { \(queries.joined(separator: "\n")) }")
      for (index, item) in batch.enumerated() {
        guard let page = pages["s\(index)"] else {
          throw Problem("Incomplete GitHub search. Retry to refresh.")
        }
        let ids = page.nodes.compactMap { $0?.id }
        matches.formUnion(ids)
        if item.filter == Sources.mentions { mentions.formUnion(ids) }
        if page.issueCount > 1000 {
          warnings.insert(
            "GitHub limits \(item.filter) to 1,000 results. Deselect this source and select smaller repositories for full coverage."
          )
        }
        if page.pageInfo.hasNextPage, let cursor = page.pageInfo.endCursor {
          let next = try literal(cursor)
          guard next != item.after else { throw Problem("GitHub returned a repeated page.") }
          pending.append((item.filter, next))
        }
      }
    }
    return (matches, mentions, Array(warnings))
  }

  private func details(_ ids: [String], login: String, projects: Bool) async throws -> [PullRequest]
  {
    let result: Details = try await graph(
      """
      query { viewer {login} nodes(ids:\(try literal(ids))) { ... on PullRequest {
        id number title bodyText state isDraft additions deletions headRefOid updatedAt
        repository {nameWithOwner} author {login} assignees(first:100){nodes{login}} reviewDecision
        viewerLatestReview {state commit{oid}}
        reviewRequests(first:100){pageInfo{hasNextPage endCursor} nodes{requestedReviewer{ ... on User{login} ... on Team{combinedSlug} }}}
        \(projects ? "projectItems(first:20){pageInfo{hasNextPage endCursor} nodes{project{title}}}" : "")
        commits(last:1){nodes{commit{statusCheckRollup{state}}}}
      } } }
      """, allowMissingNodes: true)
    guard result.viewer.login == login else {
      throw Problem("GitHub account changed. Reconnect to continue.")
    }
    var rows = result.nodes.compactMap { $0 }
    for index in rows.indices {
      while rows[index].reviewRequests.next != nil || rows[index].projectItems?.next != nil {
        var fields = ""
        if let cursor = rows[index].reviewRequests.next {
          fields +=
            "reviewRequests(first:100,after:\(try literal(cursor))){pageInfo{hasNextPage endCursor} nodes{requestedReviewer{... on User{login} ... on Team{combinedSlug}}}}"
        }
        if let cursor = rows[index].projectItems?.next {
          fields +=
            " projectItems(first:100,after:\(try literal(cursor))){pageInfo{hasNextPage endCursor} nodes{project{title}}}"
        }
        let page: ExtraMetadata = try await graph(
          """
          query {viewer{login} node(id:\(try literal(rows[index].id))) { ... on PullRequest { \(fields) } }}
          """)
        guard page.viewer.login == login else { throw Problem("GitHub account changed.") }
        if let cursor = rows[index].reviewRequests.next {
          guard let more = page.node.reviewRequests, more.next != cursor else {
            throw Problem("Incomplete reviewer list.")
          }
          rows[index].reviewRequests.append(more)
        }
        if let cursor = rows[index].projectItems?.next {
          guard let more = page.node.projectItems, more.next != cursor else {
            throw Problem("Incomplete project list.")
          }
          rows[index].projectItems?.append(more)
        }
      }
    }
    return rows
  }

  func snapshot(login: String, sources: Sources, previous: [PullRequest]) async throws -> Snapshot {
    let found = try await find(sources.searches, login: login)
    let watched = previous.map(\.id)
    let ids = Array(found.ids.union(watched)).sorted()
    var warnings = found.warnings
    var fetched = [PullRequest]()
    var projects = true
    for start in stride(from: 0, to: ids.count, by: 180) {
      try Task.checkCancellation()
      let group = Array(ids[start..<min(start + 180, ids.count)])
      do {
        fetched += try await loadGroup(group, login: login, projects: projects)
      } catch
        where projects && error.localizedDescription.localizedCaseInsensitiveContains("project")
      {
        projects = false
        warnings.append("Project data unavailable. Check GitHub’s read:project permission.")
        fetched += try await loadGroup(group, login: login, projects: false)
      }
    }
    if fetched.count != ids.count {
      warnings.append("Some pull requests are no longer accessible.")
    }
    for index in fetched.indices {
      fetched[index].mentionsViewer = found.mentions.contains(fetched[index].id)
    }
    fetched.sort { ($0.updatedAt, $0.id) > ($1.updatedAt, $1.id) }
    var history = 0
    let rows = fetched.filter {
      if $0.state == .open { return sources.includes($0, login: login) }
      history += 1
      return history <= 100
    }
    return Snapshot(rows: rows, warnings: warnings)
  }

  private func loadGroup(_ ids: [String], login: String, projects: Bool) async throws
    -> [PullRequest]
  {
    try await withThrowingTaskGroup(of: [PullRequest].self) { group in
      for start in stride(from: 0, to: ids.count, by: 60) {
        let batch = Array(ids[start..<min(start + 60, ids.count)])
        group.addTask { try await details(batch, login: login, projects: projects) }
      }
      var result = [PullRequest]()
      for try await batch in group { result += batch }
      return result
    }
  }

  func approve(_ seen: PullRequest, login: String) async throws {
    guard seen.canApprove(login) else { throw Problem("This pull request can’t be approved.") }
    let session = try await approvalSession(login)
    guard let fresh = try await session.details([seen.id], login: login, projects: false).first,
      fresh.id == seen.id, fresh.url == seen.url, fresh.headRefOid == seen.headRefOid,
      fresh.canApprove(login)
    else {
      throw Problem("This pull request changed or can’t be approved. Review the latest version.")
    }
    _ = try await session.call([
      "repos/\(fresh.repo)/pulls/\(fresh.number)/reviews", "--method", "POST",
      "-f", "event=APPROVE", "-f", "commit_id=\(fresh.headRefOid)", "--silent",
    ])
  }
}
