import SwiftUI

struct HomeView: View {
    @ObservedObject var model: AppModel
    let openNote: (URL) -> Void
    let findNotes: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                Text(AppIdentity.name)
                    .font(.title2.weight(.semibold))
                VStack(alignment: .leading, spacing: 8) {
                    Button("New note") { model.createNote() }
                        .disabled(model.rootURL == nil)
                        .accessibilityLabel("New note in general")
                    Button("Find notes…", action: findNotes)
                        .disabled(model.rootURL == nil)
                }
                Divider()
                HStack {
                    Text("Recent notes")
                        .font(.headline)
                    Spacer()
                    Button { model.refreshRecentNotes() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh recent notes")
                    .accessibilityLabel("Refresh recent notes")
                    .disabled(model.rootURL == nil)
                }
                if model.recentNotes.isEmpty {
                    Text(model.rootURL == nil ? "Choose a notes folder to start." : "No notes yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(model.recentNotes) { result in
                                Button { openNote(result.url) } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(result.name)
                                            .lineLimit(1)
                                            .foregroundStyle(.primary)
                                        Text(result.folder.isEmpty ? "QType" : result.folder)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 5)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Open \(result.name) in \(result.folder.isEmpty ? "QType" : result.folder)")
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(width: 230)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            SettingsView(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { model.refreshRecentNotes() }
        .onChange(of: model.rootURL) { _ in model.refreshRecentNotes() }
    }
}
