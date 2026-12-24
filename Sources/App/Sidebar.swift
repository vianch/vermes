import SwiftUI

extension Folder {
  var icon: String {
    switch self {
    case .open: "tray"
    case .mine: "person"
    case .teams: "person.2"
    case .all: "square.stack"
    case .merged: "arrow.triangle.merge"
    case .closed: "xmark.circle"
    case .dismissed: "archivebox"
    }
  }
}

struct Brand: View {
  var body: some View {
    HStack(spacing: 9) {
      Image("Octopus")
        .resizable()
        .interpolation(.high)
        .frame(width: 36, height: 36)
        // Match the artwork bounds in AppIcon.icon without the system's Dock margins.
        .scaleEffect(1.14)
        .offset(y: -0.35)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
      Text("PR List").font(.system(size: 18, weight: .bold))
    }
  }
}

struct Sidebar: View {
  let inbox: Inbox

  var body: some View {
    let open = inbox.rows(.open)
    let repos = Dictionary(grouping: open, by: \.repo)
    VStack(alignment: .leading, spacing: 0) {
      Brand().padding(.leading, 11).padding(.bottom, 30)
      ScrollView {
        VStack(alignment: .leading, spacing: 3) {
          section("Inbox")
          ForEach(Folder.allCases) { folder in
            item(
              folder.rawValue, folder.icon, inbox.rows(folder).count,
              selected: inbox.folder == folder && inbox.filters.repository.isEmpty
            ) {
              inbox.select(folder)
            }
          }
          section("Repositories").padding(.top, 19)
          ForEach(Set(repos.keys).union(inbox.sources.repositories).sorted(), id: \.self) { repo in
            let short = String(repo.split(separator: "/").last ?? "")
            let duplicate = repos.keys.contains { $0 != repo && $0.hasSuffix("/" + short) }
            item(
              duplicate ? repo : short, "book.closed", repos[repo]?.count ?? 0,
              selected: inbox.folder == .open && inbox.filters.repository == repo
            ) {
              inbox.select(.open, repository: repo)
            }.help(repo)
          }
        }
      }.scrollIndicators(.hidden)
      Divider().padding(.vertical, 12)
      HStack(spacing: 9) {
        Avatar(login: inbox.login, size: 30, photo: inbox.account.avatar)
        VStack(alignment: .leading, spacing: 1) {
          Text(inbox.login).lineLimit(1).fontWeight(.medium)
          Text("GitHub").font(.caption).foregroundStyle(Color.quiet)
        }
        Spacer()
        IconButton(name: "Settings", symbol: "ellipsis", tint: .accent) {
          inbox.showingSettings = true
        }
        .disabled(!inbox.canNavigate)
      }
      .padding(.horizontal, 9).padding(.top, 4)
    }
    .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 20)
    .frame(width: 211).background(Color.wash)
  }

  private func section(_ label: String) -> some View {
    Text(label.uppercased()).font(.system(size: 10, weight: .semibold))
      .tracking(0.9).foregroundStyle(Color.quiet).padding(.leading, 11).padding(.bottom, 5)
  }

  private func item(
    _ title: String, _ icon: String, _ count: Int,
    selected: Bool, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 9) {
        Image(systemName: icon).frame(width: 17)
        Text(title).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 2)
        Text("\(count)").font(.system(size: 11, weight: .medium)).monospacedDigit()
      }
      .font(.system(size: 13, weight: selected ? .semibold : .regular))
      .foregroundStyle(selected ? Color.accent : Color.quiet)
      .padding(.horizontal, 10).frame(height: 33)
      .background(
        selected ? Color.accent.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 7)
      )
      .contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}
