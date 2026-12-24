import SwiftUI

struct RequestRow: View {
  let inbox: Inbox
  let pr: PullRequest
  @State private var hovered = false

  var body: some View {
    HStack(spacing: 14) {
      Button {
        inbox.selectedID = pr.id
      } label: {
        HStack(spacing: 14) {
          VStack(alignment: .leading, spacing: 5) {
            Text("\(pr.repo)  #\(String(pr.number))").foregroundStyle(Color.accent)
              .font(.system(size: 11, weight: .medium))
              .lineLimit(1)
            Text(pr.title).font(.system(size: 14, weight: .semibold))
              .lineLimit(1)
              .help(pr.title)
            let preview = pr.preview
            Text(preview.isEmpty ? "No description" : preview)
              .font(.system(size: 12)).foregroundStyle(Color.quiet)
              .multilineTextAlignment(.leading)
              .lineSpacing(2)
              .lineLimit(3)
              .fixedSize(horizontal: false, vertical: true)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          Group {
            if let date = try? Date(pr.updatedAt, strategy: .iso8601) {
              Text(date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                .help(date.formatted())
            } else {
              Text("—")
            }
          }
          .lineLimit(1).font(.system(size: 12)).foregroundStyle(Color.quiet)
          .frame(width: 77, alignment: .leading)
          HStack(spacing: 7) {
            Avatar(login: pr.byline, photo: pr.byline == inbox.login ? inbox.account.avatar : nil)
            Text(pr.byline).lineLimit(1).font(.system(size: 12))
          }.frame(width: 125, alignment: .leading).help(pr.byline)
          Status(pr: pr).frame(width: 87, alignment: .leading)
          Changes(pr: pr).frame(width: 90, alignment: .leading)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      Actions(inbox: inbox, pr: pr)
    }
    .padding(.horizontal, 22)
    .padding(.vertical, 14)
    .frame(minHeight: 86)
    .background(hovered ? Color.wash.opacity(0.85) : .white)
    .onHover { hovered = $0 }
    .contextMenu {
      Button("View details") { inbox.selectedID = pr.id }
      Button("Open in GitHub") { inbox.open(pr) }
      Button("Copy URL") {
        guard let url = pr.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
      }
    }
    .overlay(alignment: .bottom) { Color.line.frame(height: 1) }
  }
}

struct Changes: View {
  let pr: PullRequest

  var body: some View {
    HStack(spacing: 6) {
      Text("+\(String(pr.additions))").foregroundStyle(Color.success)
      Text("−\(String(pr.deletions))").foregroundStyle(Color.danger)
    }
    .lineLimit(1).minimumScaleFactor(0.7)
    .font(.system(size: 12, weight: .medium, design: .monospaced))
    .help("\(pr.additions) additions and \(pr.deletions) deletions")
  }
}

struct Actions: View {
  let inbox: Inbox
  let pr: PullRequest

  var body: some View {
    let dismissed = inbox.dismissed[pr.id] == pr.headRefOid
    HStack(spacing: 3) {
      IconButton(name: "Open in GitHub", symbol: "arrow.up.right.square") { inbox.open(pr) }
      IconButton(name: "Review with Claude Code", symbol: "asterisk", tint: .orange) {
        inbox.launch(.review(pr))
      }
      IconButton(
        name: pr.approvedByMe ? "Already approved" : "Approve on GitHub…",
        symbol: pr.approvedByMe ? "checkmark.circle.fill" : "checkmark.circle", tint: .success
      ) {
        inbox.pendingApproval = pr
      }
      .disabled(!pr.canApprove(inbox.login) || inbox.approving || inbox.busy || inbox.error != nil)
      IconButton(
        name: dismissed ? "Restore to inbox" : "Dismiss locally",
        symbol: dismissed ? "arrow.uturn.backward" : "archivebox"
      ) {
        inbox.toggleDismissal(pr)
      }
    }.frame(width: 121)
  }
}

struct DetailsView: View {
  let inbox: Inbox
  let pr: PullRequest
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("\(pr.repo)  #\(String(pr.number))").foregroundStyle(Color.accent).fontWeight(.medium)
        Spacer()
        Status(pr: pr)
        Changes(pr: pr)
      }
      Text(pr.title).font(.title2.bold()).textSelection(.enabled)
      if let url = pr.url {
        Link(url.absoluteString, destination: url).textSelection(.enabled)
      }
      Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 7) {
        entry("Author", pr.byline)
        entry("Requested", pr.reviewers.joined(separator: ", "))
        if !pr.assignedLogins.isEmpty {
          entry("Assigned", pr.assignedLogins.joined(separator: ", "))
        }
        if pr.mentionsViewer == true { entry("Mentioned", "@\(inbox.login)") }
        entry("Projects", pr.projects.joined(separator: ", "))
        entry("Checks", pr.checks ?? "No checks")
        entry(
          "Reviews",
          pr.reviewDecision?.replacingOccurrences(of: "_", with: " ").capitalized ?? "No decision")
        entry("Commit", String(pr.headRefOid.prefix(10)))
      }
      Divider()
      ScrollView {
        Text(pr.bodyText.isEmpty ? "No description" : pr.bodyText)
          .frame(maxWidth: .infinity, alignment: .leading).lineSpacing(4).textSelection(.enabled)
      }
      Divider()
      HStack {
        Button("Open in GitHub") { inbox.open(pr) }
        Button("Review with Claude") {
          dismiss()
          inbox.launch(.review(pr))
        }
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
    }
    .frame(width: 610, height: 520)
    .padding(26).background(.white)
  }

  private func entry(_ label: String, _ value: String) -> some View {
    GridRow {
      Text(label).foregroundStyle(Color.quiet)
      Text(value.isEmpty ? "None" : value).textSelection(.enabled).lineLimit(3)
    }
  }
}
