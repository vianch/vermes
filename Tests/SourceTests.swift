import Foundation
import Testing

@testable import InboxCore

@Test func recommendationsOnlyUseAccessibleRepositories() {
  let inventory = Directory(
    organizations: ["Company", "Elsewhere"],
    repositories: ["Company/portal", "Company/calendar-ui", "Elsewhere/portal", "Elsewhere/other"],
    teams: ["Company/web", "Elsewhere/design"])
  let sources = Sources.suggested(inventory)
  #expect(
    sources.repositories == ["Company/portal", "Company/calendar-ui", "Elsewhere/portal"])
  #expect(sources.teams == Set(inventory.teams))
  #expect(sources.direct)
  #expect(sources.organizations.isEmpty)
}

@Test func selectedSourcesAreIndependentAndDeduplicated() {
  let sources = Sources(
    organizations: ["Company"], repositories: ["Company/r", "Other/r"],
    teams: ["Other/web"], direct: false)
  #expect(
    Set(sources.searches) == ["org:Company", "repo:Other/r", "team-review-requested:Other/web"])
  #expect(Sources(direct: false).searches.isEmpty)
  #expect(Sources().searches == ["user-review-requested:@me", "assignee:@me", "mentions:@me"])
}

@Test func preferencesArePerAccount() throws {
  let suite = UUID().uuidString
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let account = Preferences(login: "a", defaults: defaults)
  let other = Preferences(login: "b", defaults: defaults)
  let selected = Sources(teams: ["Org/t"])
  account.save(selected)
  account.dismissals = ["pr1": "old"]
  account.interval = .minute
  account.alertsEnabled = true
  account.personalIDs = ["id"]
  account.avatar = Data("thumbnail".utf8)
  #expect(Preferences(login: "a", defaults: defaults).sources == selected)
  #expect(other.sources == nil)
  #expect(other.dismissals.isEmpty)
  let reloaded = Preferences(login: "a", defaults: defaults)
  #expect(reloaded.avatar == account.avatar && other.avatar == nil)
  #expect(reloaded.alertsEnabled && !other.alertsEnabled)
  #expect(reloaded.hasAlertChoice && !other.hasAlertChoice)
  other.alertsEnabled = false
  #expect(other.hasAlertChoice)
  #expect(reloaded.interval == .minute && other.interval == .automatic)
  #expect(reloaded.personalIDs == ["id"] && other.personalIDs == nil)
  account.personalIDs = []
  #expect(reloaded.personalIDs == [])
  account.personalIDs = nil
  account.avatar = nil
  #expect(reloaded.personalIDs == nil && reloaded.avatar == nil)
}
