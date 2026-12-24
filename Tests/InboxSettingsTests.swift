import Foundation
import Testing

@testable import InboxCore

@Test func newPersonalRequestsUseIdentityNotCount() throws {
  let mine = try pull(sample())
  let other = try pull(sample().replacingOccurrences(of: "pr1", with: "pr2"))
  let existing = PersonalUpdates(rows: [mine], login: "me", previous: nil, dismissed: [:])
  #expect(existing.arrivals.isEmpty)
  #expect(existing.ids == ["pr1"])
  let changed = PersonalUpdates(rows: [other], login: "me", previous: existing.ids, dismissed: [:])
  #expect(changed.arrivals == ["pr2"])
  let edited = try pull(sample(head: "def"))
  #expect(
    PersonalUpdates(rows: [edited], login: "me", previous: existing.ids, dismissed: [:]).arrivals
      .isEmpty)
  let closed = try pull(sample("CLOSED"))
  #expect(PersonalUpdates(rows: [closed], login: "me", previous: [], dismissed: [:]).ids.isEmpty)
}

@Test func alertsExcludeTeamOnlyAndDismissedReviews() throws {
  let mine = try pull(sample())
  let team = try pull(sample().replacingOccurrences(of: #""login":"me""#, with: #""login":"else""#))
  #expect(Folder.teams.includes(team, login: "me", teams: ["Org/web"], dismissed: [:]))
  let previous = PersonalUpdates(rows: [team], login: "me", previous: [], dismissed: [:])
  #expect(previous.ids.isEmpty)
  #expect(
    PersonalUpdates(rows: [mine], login: "me", previous: previous.ids, dismissed: [:]).arrivals == [
      "pr1"
    ])
  let hidden = PersonalUpdates(rows: [mine], login: "me", previous: [], dismissed: ["pr1": "abc"])
  #expect(hidden.arrivals.isEmpty)
  #expect(
    PersonalUpdates(rows: [mine], login: "me", previous: hidden.ids, dismissed: [:]).arrivals
      .isEmpty)
}

@Test func assignmentAndMentionAreIncludedEvenWithoutReviewRequests() throws {
  let assigned = try pull(
    sample(reviewers: false).replacingOccurrences(
      of: #""id":"pr1""#, with: #""id":"pr1","assignees":{"nodes":[{"login":"me"}]}"#))
  var tagged = try pull(sample(reviewers: false).replacingOccurrences(of: "pr1", with: "pr2"))
  tagged.mentionsViewer = true
  #expect(assigned.isForMe("me") && !assigned.isForMe("other"))
  #expect(Sources().includes(assigned, login: "me"))
  #expect(Folder.mine.includes(assigned, login: "me", teams: [], dismissed: [:]))
  let batch = PersonalUpdates(rows: [assigned, tagged], login: "me", previous: [], dismissed: [:])
  #expect(batch.arrivals == ["pr1", "pr2"])
}

@Test func automaticRefreshRespectsFocusAndBackoff() {
  var schedule = RefreshSchedule()
  let initial = Date(timeIntervalSince1970: 10)
  #expect(schedule.due(active: false, at: initial))
  schedule.finish(success: true, at: initial)
  #expect(!schedule.due(active: true, returning: true, at: initial + 1))
  #expect(schedule.due(active: true, returning: true, at: initial + 6))
  #expect(!schedule.due(active: true, at: initial + 29))
  #expect(schedule.due(active: true, at: initial + 30))
  #expect(!schedule.due(active: false, at: initial + 30))
  #expect(schedule.due(active: false, at: initial + 60))
  schedule.finish(success: false, at: initial)
  #expect(!schedule.due(active: true, returning: true, at: initial + 59))
  schedule.finish(success: false, at: initial)
  #expect(!schedule.due(active: true, at: initial + 119))
  #expect(schedule.due(active: false, at: initial + 120))
}

@Test(arguments: RefreshInterval.allCases.filter { $0 != .automatic })
func fixedRefreshPersistsWhenClosed(_ interval: RefreshInterval) {
  var schedule = RefreshSchedule()
  let initial = Date(timeIntervalSince1970: 10)
  schedule.interval = interval
  schedule.finish(success: true, at: initial)
  #expect(!schedule.due(active: true, returning: true, at: initial + Double(interval.rawValue - 1)))
  #expect(schedule.due(active: false, at: initial + Double(interval.rawValue)))
  schedule.interval = .fifteenSeconds
  #expect(schedule.due(active: false, at: initial + 15))
}
