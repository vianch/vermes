import Foundation

enum RefreshInterval: Int, CaseIterable {
  case automatic = 0
  case fifteenSeconds = 15
  case thirtySeconds = 30
  case minute = 60
  case twoMinutes = 120
  case fiveMinutes = 300
  case fifteenMinutes = 900

  var label: String {
    switch self {
    case .automatic: "Automatic"
    case .fifteenSeconds, .thirtySeconds: "Every \(rawValue) seconds"
    case .minute: "Every minute"
    default: "Every \(rawValue / 60) minutes"
    }
  }

  var hint: String {
    self == .automatic
      ? "Every 30s while active, every minute in the background, and on return."
      : "\(label), even with the window closed."
  }
}

struct RefreshSchedule {
  var interval: RefreshInterval = .automatic
  private var completed: Date?
  private var failures = 0

  mutating func finish(success: Bool, at date: Date = .now) {
    completed = date
    failures = success ? 0 : min(failures + 1, 4)
  }

  func due(active: Bool, returning: Bool = false, at date: Date = .now) -> Bool {
    delay(active: active, returning: returning, at: date) == 0
  }

  func delay(active: Bool, returning: Bool = false, at date: Date = .now) -> TimeInterval {
    guard let completed else { return 0 }
    var seconds = interval == .automatic ? (active ? 30 : 60) : interval.rawValue
    if failures > 0 {
      seconds = max(seconds, 30 * (1 << failures))
    } else if returning && interval == .automatic {
      seconds = 5
    }
    return max(0, Double(seconds) - date.timeIntervalSince(completed))
  }
}

struct PersonalUpdates {
  let ids: Set<String>
  let arrivals: [String]

  init(
    rows: [PullRequest], login: String, previous: Set<String>?, dismissed: [String: String]
  ) {
    // Remember dismissed requests too, so restoring one never sends a new alert.
    let personal = rows.filter { $0.state == .open && $0.isForMe(login) }
    ids = Set(personal.map(\.id))
    arrivals = personal.compactMap { pr in
      guard let previous, !previous.contains(pr.id), dismissed[pr.id] != pr.headRefOid
      else { return nil }
      return pr.id
    }
  }
}

extension Preferences {
  var hasAlertChoice: Bool { defaults.object(forKey: "alerts.\(login)") != nil }

  var interval: RefreshInterval {
    get { RefreshInterval(rawValue: defaults.integer(forKey: "interval.\(login)")) ?? .automatic }
    nonmutating set { defaults.set(newValue.rawValue, forKey: "interval.\(login)") }
  }

  var alertsEnabled: Bool {
    get { defaults.bool(forKey: "alerts.\(login)") }
    nonmutating set { defaults.set(newValue, forKey: "alerts.\(login)") }
  }

  var avatar: Data? {
    get { defaults.data(forKey: "avatar.\(login)") }
    nonmutating set { defaults.set(newValue, forKey: "avatar.\(login)") }
  }

  var personalIDs: Set<String>? {
    get { defaults.stringArray(forKey: "personalIDs.\(login)").map { Set($0) } }
    nonmutating set { defaults.set(newValue?.sorted(), forKey: "personalIDs.\(login)") }
  }
}
