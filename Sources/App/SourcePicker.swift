import SwiftUI

struct SourcePicker: View {
  let inbox: Inbox
  @State var selection: Sources
  @State private var tab = 0
  @State private var query = ""
  @State private var pickedOnly = false

  private var scope: Binding<Set<String>> {
    switch tab {
    case 0: $selection.repositories
    case 1: $selection.teams
    default: $selection.organizations
    }
  }

  private var items: [String] {
    let all = [inbox.directory.repositories, inbox.directory.teams, inbox.directory.organizations][
      tab]
    let chosen = scope.wrappedValue
    return Array(Set(all).union(chosen)).filter {
      (!pickedOnly || chosen.contains($0))
        && (query.isEmpty || $0.localizedCaseInsensitiveContains(query))
    }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }

  private var hint: String {
    switch tab {
    case 0: "Show every open pull request in the repositories you select."
    case 1: "Include reviews requested from these teams across repositories."
    default: "Include every open pull request in these GitHub organizations."
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        VStack(alignment: .leading, spacing: 5) {
          Text("Choose your sources").font(.title2.bold())
          Text("Connected to GitHub as @\(inbox.login)").foregroundStyle(Color.quiet)
        }
        Spacer()
        Button("Use suggested") { selection = .suggested(inbox.directory) }
      }
      Toggle("Include my reviews, assignments and @mentions across GitHub", isOn: $selection.direct)
      Picker("Sources", selection: $tab) {
        Text("Repositories  \(selection.repositories.count)").tag(0)
        Text("Teams  \(selection.teams.count)").tag(1)
        Text("Organizations  \(selection.organizations.count)").tag(2)
      }
      .labelsHidden().pickerStyle(.segmented)
      .onChange(of: tab) {
        query = ""
        pickedOnly = false
      }
      Text(hint).foregroundStyle(Color.quiet)
      if let warning = inbox.directory.warnings.first {
        Text(warning).foregroundStyle(Color.danger).font(.callout)
      }
      HStack(spacing: 12) {
        TextField("Search", text: $query).textFieldStyle(.roundedBorder)
        Toggle("Selected only", isOn: $pickedOnly)
        Button("Clear") { scope.wrappedValue = [] }.disabled(scope.wrappedValue.isEmpty)
      }
      List(items, id: \.self) { name in
        let binding = scope
        Toggle(
          name,
          isOn: Binding(
            get: { binding.wrappedValue.contains(name) },
            set: { checked in
              if checked {
                binding.wrappedValue.insert(name)
              } else {
                binding.wrappedValue.remove(name)
              }
            }
          )
        ).padding(.vertical, 4)
      }
      .listStyle(.inset)
      .overlay { if items.isEmpty { Text("No matching sources").foregroundStyle(Color.quiet) } }
      .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.line))
      HStack {
        Text("Selections are combined.").font(.callout).foregroundStyle(Color.quiet)
        Spacer()
        if !inbox.onboarding {
          Button("Cancel") { inbox.showingSources = false }.keyboardShortcut(.cancelAction)
        }
        Button(inbox.onboarding ? "View pull requests" : "Save sources") {
          Task { await inbox.save(selection) }
        }
        .keyboardShortcut(.defaultAction)
        .disabled(selection.searches.isEmpty)
      }
    }
    .padding(24)
    .frame(width: 565, height: 555)
    .foregroundStyle(Color.ink)
    .background(.white)
    .disabled(inbox.busy)
    .interactiveDismissDisabled(inbox.onboarding || inbox.busy)
  }
}
