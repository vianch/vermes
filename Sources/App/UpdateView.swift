import SwiftUI
import UniformTypeIdentifiers

struct UpdateView: View {
  @Bindable var updates: AppUpdates
  @Environment(\.dismiss) private var dismiss
  @State private var picking = false
  @State private var pickError: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack {
        Button {
          updates.presented = false
        } label: {
          Label("Settings", systemImage: "chevron.left")
        }.buttonStyle(.plain).foregroundStyle(Color.accent)
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }.disabled(updates.installing)
      VStack(spacing: 9) {
        Brand()
        Text(updates.version).foregroundStyle(Color.quiet)
      }.frame(maxWidth: .infinity)
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Update source").fontWeight(.medium)
          Spacer()
          if !updates.location.isEmpty {
            Button("Use default") {
              updates.location = ""
              pickError = nil
            }.buttonStyle(.link)
          }
        }
        HStack {
          TextField("Local updates folder", text: $updates.location)
            .accessibilityLabel("Folder path or HTTPS address")
            .onSubmit { Task { await updates.check() } }
          Button("Choose folder…") { picking = true }
        }
        Text(
          updates.location.isEmpty
            ? "~/Library/Application Support/PR List/Updates"
            : "Choose a release folder or enter the HTTPS address for update.json."
        )
        .font(.callout).foregroundStyle(Color.quiet).textSelection(.enabled)
      }
      .padding(16).background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
      .disabled(updates.busy)
      HStack(spacing: 12) {
        if updates.busy { ProgressView().controlSize(.small) }
        Text(
          pickError ?? updates.message
            ?? (updates.checking ? "Checking for updates…" : "Ready to check.")
        )
        .foregroundStyle(updates.failed || pickError != nil ? Color.danger : Color.quiet)
        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        Spacer()
        if updates.available != nil {
          Button("Install & Relaunch") { Task { await updates.install() } }
            .buttonStyle(.borderedProminent).disabled(updates.busy)
        } else {
          Button("Check now") {
            pickError = nil
            Task { await updates.check() }
          }.buttonStyle(.borderedProminent).disabled(updates.busy)
        }
      }
    }
    .frame(width: 492).padding(24)
    .foregroundStyle(Color.ink).background(.white)
    .interactiveDismissDisabled(updates.installing)
    .task { await updates.check() }
    .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
      do {
        updates.location = try result.get().path
        pickError = nil
        Task { await updates.check() }
      } catch { pickError = error.localizedDescription }
    }
  }
}
