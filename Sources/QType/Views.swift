import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("QType")
                    .font(.title2.weight(.semibold))
                Text("Make a note with a shortcut. QType saves each note in your chosen folder.")
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Notes folder").font(.headline)
                    HStack {
                        Text(model.rootURL?.path ?? "Choose where QType will keep your notes.")
                            .lineLimit(2)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(model.rootURL == nil ? "Choose Folder…" : "Change…") { model.chooseFolder() }
                    }
                    Text("Choose an existing QType folder, or choose its parent. QType creates only general. Choose a local folder if you do not want macOS to sync your notes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if model.rootURL != nil {
                        HStack {
                            Text("Destinations: \(model.folders.isEmpty ? "None" : model.folders.joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Refresh") { model.refreshFolders() }
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Shortcut rules").font(.headline)
                        Spacer()
                        Button("Add Rule") { model.addRule() }
                            .disabled(model.rootURL == nil)
                    }
                    if model.rules.isEmpty {
                        Text("Add a rule, record a key combination, and choose a destination.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.rules) { rule in
                        RuleRow(model: model, rule: rule)
                        Divider()
                    }
                    Text("QType checks whether macOS accepts each global shortcut. It cannot inspect every app shortcut or all Apple Shortcuts conflicts.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let testMessage = model.testMessage {
                        Text(testMessage)
                            .font(.caption)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("App behavior").font(.headline)
                    Toggle("Show Dock icon", isOn: Binding(get: { model.showDockIcon }, set: { model.setDockIcon($0) }))
                    Toggle("Start QType at login", isOn: Binding(get: { model.startsAtLogin }, set: { model.setStartsAtLogin($0) }))
                    Text("The menu bar icon stays available while QType runs. Quit QType from its menu when you finish.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let message = model.message {
                    Text(message)
                        .foregroundStyle(.red)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 520, minHeight: 390)
    }
}

private struct RuleRow: View {
    @ObservedObject var model: AppModel
    let rule: ShortcutRule

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(model.recordingRuleID == rule.id ? "Press Shortcut…" : rule.label) {
                    model.record(rule.id)
                }
                .accessibilityLabel("Record shortcut for \(rule.folder)")
                Picker("Folder", selection: Binding(get: { rule.folder }, set: { newFolder in
                    var updated = rule
                    updated.folder = newFolder
                    model.updateRule(updated)
                })) {
                    ForEach(model.folders, id: \.self) { folder in Text(folder).tag(folder) }
                }
                .frame(maxWidth: 230)
                Spacer()
            }
            HStack {
                Text(model.statusByRule[rule.id] ?? "Unavailable")
                    .foregroundStyle(model.statusByRule[rule.id] == "Active" ? .green : .secondary)
                    .font(.caption)
                    .accessibilityLabel("Shortcut status: \(model.statusByRule[rule.id] ?? "Unavailable")")
                Spacer()
                Button("Test") { model.test(rule.id) }
                    .disabled(model.statusByRule[rule.id] != "Active")
                Button(rule.paused ? "Resume" : "Pause") {
                    var updated = rule
                    updated.paused.toggle()
                    model.updateRule(updated)
                }
                Button("Remove") { model.removeRule(rule.id) }
            }
        }
    }
}

struct NoteView: View {
    @ObservedObject var note: NoteModel
    @ObservedObject var model: AppModel
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                TextField("Note name", text: $note.title)
                    .font(.headline)
                    .textFieldStyle(.plain)
                    .focused($nameFocused)
                    .onSubmit { commitName() }
                    .onChange(of: nameFocused) { focused in if !focused { commitName() } }
                    .accessibilityLabel("Note file name")
                Text(".md")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Picker("Folder", selection: Binding(get: { note.folder }, set: { folder in
                    note.moveOrRename(to: note.title, folder: folder)
                })) {
                    ForEach(model.folders, id: \.self) { folder in Text(folder).tag(folder) }
                }
                .labelsHidden()
                .frame(width: 155)
                .accessibilityLabel("Destination folder")
                Button(note.isPreview ? "Edit" : "Preview") { note.isPreview.toggle() }
                    .accessibilityLabel(note.isPreview ? "Edit Markdown source" : "Preview Markdown")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            Group {
                if note.isPreview {
                    ScrollView {
                        Text(previewText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(24)
                    }
                    .background(Color(nsColor: .textBackgroundColor))
                } else {
                    EditorTextView(note: note)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack {
                if let error = note.error {
                    Text(error).foregroundStyle(.red).lineLimit(1)
                } else {
                    Text(note.folder)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(note.saveState)
                    .foregroundStyle(note.saveState == "Saved" ? .secondary : .primary)
                    .accessibilityLabel("Save status: \(note.saveState)")
            }
            .font(.caption)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(model.$folders) { note.availableFolders = $0 }
    }

    private var previewText: AttributedString {
        (try? AttributedString(markdown: note.text)) ?? AttributedString(note.text)
    }

    private func commitName() {
        note.moveOrRename(to: note.title, folder: note.folder)
    }
}

private struct EditorTextView: NSViewRepresentable {
    @ObservedObject var note: NoteModel

    func makeCoordinator() -> Coordinator { Coordinator(note: note) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        let editor = NSTextView(frame: .zero)
        editor.isRichText = false
        editor.allowsUndo = true
        editor.usesFindPanel = true
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainerInset = NSSize(width: 20, height: 20)
        editor.font = .systemFont(ofSize: 16)
        editor.textColor = .labelColor
        editor.backgroundColor = .textBackgroundColor
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.string = note.text
        editor.delegate = context.coordinator
        scroll.documentView = editor
        note.editor = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? NSTextView else { return }
        if editor.string != note.text { editor.string = note.text }
        editor.textColor = .labelColor
        editor.backgroundColor = .textBackgroundColor
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let note: NoteModel
        init(note: NoteModel) { self.note = note }
        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            note.changed(editor.string)
        }
    }
}
