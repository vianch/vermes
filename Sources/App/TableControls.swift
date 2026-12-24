import SwiftUI

struct ColumnHeaders: View {
  @Binding var order: TableOrder

  var body: some View {
    HStack(spacing: 14) {
      heading(.title).frame(maxWidth: .infinity, alignment: .leading)
      heading(.updated).frame(width: 77, alignment: .leading)
      heading(.author).frame(width: 125, alignment: .leading)
      heading(.status).frame(width: 87, alignment: .leading)
      heading(.changes).frame(width: 90, alignment: .leading)
        .help("Sort by additions plus deletions")
      heading(.actions).frame(width: 121)
        .help("Sort by whether you can approve")
    }
    .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
    .padding(.horizontal, 22).frame(height: 36).background(Color.wash)
  }

  private func heading(_ column: TableOrder.Column) -> some View {
    let selected = order.column == column
    return Button {
      order.toggle(column)
    } label: {
      HStack(spacing: 4) {
        Text(column.rawValue)
        Image(
          systemName: selected
            ? (order.ascending ? "arrow.up" : "arrow.down") : "arrow.up.arrow.down"
        )
        .font(.system(size: 10, weight: .semibold)).opacity(selected ? 1 : 0.45)
      }
      .foregroundStyle(selected ? Color.accent : Color.quiet)
      .frame(height: 34).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Sort by \(column.rawValue)")
    .accessibilityValue(selected ? (order.ascending ? "Ascending" : "Descending") : "Not sorted")
  }
}

struct TableFooter: View {
  let page: Page
  let total: Int
  @Binding var requested: Int
  @Binding var size: Int

  var body: some View {
    HStack(spacing: 8) {
      Text(
        total == 0
          ? "0 results" : "\(page.range.lowerBound + 1)–\(page.range.upperBound) of \(total)"
      )
      .monospacedDigit()
      Spacer()
      Text("Rows per page")
      Picker("Rows per page", selection: $size) {
        ForEach(Page.sizes, id: \.self) { Text("\($0)").tag($0) }
      }.labelsHidden().frame(width: 65)
      Divider().frame(height: 16).padding(.horizontal, 6)
      IconButton(name: "First page", symbol: "chevron.left.to.line") { requested = 1 }
        .disabled(page.number == 1)
      IconButton(name: "Previous page", symbol: "chevron.left") { requested = page.number - 1 }
        .disabled(page.number == 1)
      Text("Page \(page.number) of \(page.count)").monospacedDigit()
      IconButton(name: "Next page", symbol: "chevron.right") { requested = page.number + 1 }
        .disabled(page.number == page.count)
      IconButton(name: "Last page", symbol: "chevron.right.to.line") { requested = page.count }
        .disabled(page.number == page.count)
    }
    .foregroundStyle(Color.quiet).font(.system(size: 12))
    .padding(.horizontal, 22).frame(height: 48)
    .overlay(alignment: .top) { Color.line.frame(height: 1) }
  }
}
