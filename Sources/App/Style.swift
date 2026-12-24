import SwiftUI

extension Color {
  static let ink = Color(red: 0.11, green: 0.14, blue: 0.20)
  static let quiet = Color(red: 0.36, green: 0.40, blue: 0.48)
  static let line = Color(red: 0.89, green: 0.90, blue: 0.93)
  static let wash = Color(red: 0.966, green: 0.972, blue: 0.982)
  static let accent = Color(red: 0.25, green: 0.31, blue: 0.83)
  static let success = Color(red: 0.03, green: 0.49, blue: 0.33)
  static let danger = Color(red: 0.78, green: 0.23, blue: 0.27)
  static let amber = Color(red: 0.68, green: 0.40, blue: 0.02)
}

struct IconButton: View {
  let name: String
  let symbol: String
  var tint: Color = .quiet
  var action: () -> Void
  @State private var hovered = false
  @Environment(\.isEnabled) private var enabled

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(tint.opacity(enabled ? 1 : 0.35))
        .frame(width: 28, height: 28)
        .background(
          hovered && enabled ? tint.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
    .accessibilityLabel(name)
    .help(name)
  }
}

struct Avatar: View {
  let login: String
  var size: CGFloat = 26
  var photo: NSImage?

  var body: some View {
    let colors: [Color] = [.accent, .success, .purple, .amber, .teal, .indigo]
    let color = colors[login.utf8.reduce(0) { $0 + Int($1) } % colors.count]
    Group {
      if let photo {
        Image(nsImage: photo).resizable().scaledToFill()
      } else {
        Text(login.prefix(2).uppercased())
          .font(.system(size: size * 0.38, weight: .semibold))
          .foregroundStyle(color)
      }
    }
    .frame(width: size, height: size)
    .background(color.opacity(0.11))
    .clipShape(Circle())
    .accessibilityHidden(true)
  }
}

struct SyncSignal: View {
  let inbox: Inbox
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    if inbox.syncing {
      Group {
        if reduceMotion {
          dot
        } else {
          PhaseAnimator([false, true]) { dim in
            dot.opacity(dim ? 0.35 : 1)
              .background(Circle().fill(Color.success.opacity(0.14)).scaleEffect(dim ? 1 : 2))
          } animation: { _ in
            .easeInOut(duration: 0.75)
          }
        }
      }
      .accessibilityElement()
      .accessibilityLabel("Refreshing GitHub")
      .help("Refreshing GitHub")
    } else if inbox.approving {
      Text("Approving…").font(.callout).foregroundStyle(Color.quiet)
    } else if let date = inbox.lastSync {
      Text("Synced \(date, style: .time)").font(.callout).foregroundStyle(Color.quiet)
        .help(inbox.interval.hint)
      dot
    }
  }

  private var dot: some View {
    Circle().fill(inbox.syncing || inbox.error == nil ? Color.success : Color.amber)
      .frame(width: 8, height: 8)
  }
}

struct Status: View {
  let pr: PullRequest

  private var info: (String, Color) {
    switch pr.status {
    case .merged: ("arrow.triangle.merge", .purple)
    case .closed: ("xmark.circle", .danger)
    case .draft: ("circle.dashed", .quiet)
    case .changes: ("exclamationmark.circle", .danger)
    case .failed: ("xmark.circle.fill", .danger)
    case .pending: ("clock", .amber)
    case .approved: ("checkmark.seal.fill", .success)
    case .passed: ("checkmark.circle.fill", .success)
    case .open: ("circle", .success)
    }
  }

  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: info.0)
      Text(pr.status.rawValue)
    }
    .font(.system(size: 12, weight: .medium))
    .foregroundStyle(info.1)
    .help("Checks \(pr.checks ?? "unavailable") · Review \(pr.reviewDecision ?? "pending")")
  }
}
