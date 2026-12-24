import Foundation

extension PullRequest {
  enum StatusLabel: String {
    case merged = "Merged"
    case closed = "Closed"
    case draft = "Draft"
    case changes = "Changes"
    case failed = "Failed"
    case pending = "Pending"
    case approved = "Approved"
    case passed = "Passed"
    case open = "Open"
  }

  var status: StatusLabel {
    if state == .merged { return .merged }
    if state == .closed { return .closed }
    if isDraft { return .draft }
    if reviewDecision == "CHANGES_REQUESTED" { return .changes }
    if ["ERROR", "FAILURE"].contains(checks ?? "") { return .failed }
    if ["PENDING", "EXPECTED"].contains(checks ?? "") { return .pending }
    if approvedByMe || reviewDecision == "APPROVED" { return .approved }
    if checks == "SUCCESS" { return .passed }
    return .open
  }
}

struct TableOrder: Equatable {
  enum Column: String, CaseIterable {
    case title = "Pull request"
    case updated = "Updated"
    case author = "Author"
    case status = "Status"
    case changes = "Changes"
    case actions = "Actions"
  }

  var column: Column = .updated
  var ascending = false

  mutating func toggle(_ selected: Column) {
    ascending =
      selected == column ? !ascending : ![.updated, .changes, .actions].contains(selected)
    column = selected
  }

  func sorted(_ rows: [PullRequest], login: String) -> [PullRequest] {
    rows.sorted { first, second in
      let (a, b) = ascending ? (first, second) : (second, first)
      let result: ComparisonResult
      switch column {
      case .title: result = a.title.localizedStandardCompare(b.title)
      case .updated: result = a.updatedAt.compare(b.updatedAt)
      case .author: result = a.byline.localizedStandardCompare(b.byline)
      case .status: result = a.status.rawValue.compare(b.status.rawValue)
      case .changes:
        let left = a.additions + a.deletions
        let right = b.additions + b.deletions
        if left != right { return left < right }
        result = .orderedSame
      case .actions:
        if a.canApprove(login) != b.canApprove(login) { return b.canApprove(login) }
        result = .orderedSame
      }
      return result == .orderedSame
        ? (a.updatedAt, a.id) < (b.updatedAt, b.id) : result == .orderedAscending
    }
  }
}

struct Page {
  static let sizes = [10, 15, 25, 50, 100]
  let count: Int
  let number: Int
  let range: Range<Int>

  init(total: Int, size: Int, requested: Int) {
    let size = Self.sizes.contains(size) ? size : 25
    count = max(1, (total + size - 1) / size)
    number = min(max(1, requested), count)
    let start = (number - 1) * size
    range = start..<min(start + size, total)
  }
}
