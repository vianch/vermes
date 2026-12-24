import SwiftUI

struct PRTable: View {
  @Bindable var inbox: Inbox

  @State private var order = TableOrder()
  @State private var requested = 1
  @AppStorage("rowsPerPage") private var size = 25

  var body: some View {
    let folderRows = inbox.rows(inbox.folder)
    let rows = order.sorted(folderRows.filter(inbox.filters.matches), login: inbox.login)
    let page = Page(total: rows.count, size: size, requested: requested)
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Text(inbox.folder == .open ? "Open pull requests" : inbox.folder.rawValue)
          .font(.system(size: 23, weight: .semibold))
        Text("\(rows.count)").monospacedDigit().fontWeight(.medium)
          .foregroundStyle(Color.quiet)
          .padding(.horizontal, 8).padding(.vertical, 3)
          .background(Color.wash, in: Capsule())
        Spacer()
        SyncSignal(inbox: inbox)
        IconButton(name: "Refresh now", symbol: "arrow.clockwise") {
          Task { await inbox.refresh() }
        }
        .disabled(inbox.busy || inbox.approving).keyboardShortcut("r", modifiers: .command)
      }.padding(.horizontal, 23).padding(.top, 15)
      HStack(spacing: 9) {
        HStack(spacing: 7) {
          Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
          TextField("Search pull requests", text: $inbox.filters.query).textFieldStyle(.plain)
          if !inbox.filters.query.isEmpty {
            Button {
              inbox.filters.query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain).foregroundStyle(Color.quiet)
          }
        }.frame(minWidth: 140).fieldStyle()
        dropdown("Repository", values: folderRows.map(\.repo), value: $inbox.filters.repository)
        dropdown("Project", values: folderRows.flatMap(\.projects), value: $inbox.filters.project)
        dropdown(
          "Reviewer", values: folderRows.flatMap(\.reviewers), value: $inbox.filters.reviewer)
        if inbox.filters != Filters() {
          IconButton(name: "Clear filters", symbol: "xmark") { inbox.filters = Filters() }
        }
      }.padding(.horizontal, 23).padding(.vertical, 21)
      if let warning = inbox.error ?? inbox.snapshot.warnings.first {
        HStack {
          Image(systemName: "exclamationmark.triangle")
          Text(warning).textSelection(.enabled)
          Spacer()
          Button("Reconnect") { inbox.launch(.signIn) }
        }
        .foregroundStyle(Color.amber).padding(.horizontal, 23).padding(.bottom, 12)
      }
      if let message = inbox.notice {
        HStack {
          Text(message).textSelection(.enabled)
          Spacer()
          IconButton(name: "Close", symbol: "xmark") { inbox.notice = nil }
        }
        .padding(.horizontal, 23).padding(.bottom, 8)
      }
      ColumnHeaders(order: $order)
      Color.line.frame(height: 1)
      if rows.isEmpty {
        VStack(spacing: 13) {
          if inbox.busy {
            ProgressView()
            Text("Loading pull requests from GitHub…")
          } else {
            Image(systemName: "tray").font(.largeTitle)
            Text(inbox.filters == Filters() ? "No pull requests here" : "No matches")
            if inbox.filters != Filters() {
              Button("Clear filters") { inbox.filters = Filters() }
            } else {
              Button("Manage sources") { Task { await inbox.editSources() } }
            }
          }
        }.foregroundStyle(Color.quiet).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(Array(rows[page.range])) { pr in RequestRow(inbox: inbox, pr: pr) }
          }
        }.id("\(inbox.folder.rawValue)-\(inbox.filters)-\(order)-\(page.number)-\(size)")
      }
      TableFooter(page: page, total: rows.count, requested: $requested, size: $size)
    }
    .onChange(of: inbox.folder) { requested = 1 }
    .onChange(of: inbox.filters) { requested = 1 }
    .onChange(of: order) { requested = 1 }
    .onChange(of: size) { requested = 1 }
    .onChange(of: page.count) { requested = min(requested, page.count) }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }

  private func dropdown(_ label: String, values: [String], value: Binding<String>) -> some View {
    Menu {
      Button("All") { value.wrappedValue = "" }
      Divider()
      ForEach(Set(values).sorted(), id: \.self) { item in
        Button {
          value.wrappedValue = item
        } label: {
          if item == value.wrappedValue {
            Label(item, systemImage: "checkmark")
          } else {
            Text(item)
          }
        }
      }
      if values.isEmpty { Text("None available") }
    } label: {
      HStack(spacing: 7) {
        Text(value.wrappedValue.isEmpty ? label : value.wrappedValue)
          .lineLimit(1).truncationMode(.middle)
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
      }
      .foregroundStyle(value.wrappedValue.isEmpty ? Color.ink : Color.accent)
      .fieldStyle()
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden)
    .fixedSize(horizontal: value.wrappedValue.isEmpty, vertical: true)
    .frame(maxWidth: value.wrappedValue.isEmpty ? nil : 145)
    .help(label)
  }
}

extension View {
  fileprivate func fieldStyle() -> some View {
    padding(.horizontal, 11).frame(height: 32)
      .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.line))
  }
}
