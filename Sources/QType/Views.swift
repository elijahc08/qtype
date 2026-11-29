import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Settings")
                    .font(.title2.weight(.semibold))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Notes folder").font(.headline)
                    HStack {
                        Text(model.rootURL?.path ?? "Choose where QType will keep your notes.")
                            .lineLimit(2)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(model.rootURL == nil ? "Choose Folder…" : "Change…") { model.chooseFolder() }
                    }
                    Text("QType creates general. Add other folders in Finder.")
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
                    Text("Select Test to check a new shortcut.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("QType can check its own keys and macOS registration. It cannot inspect every other app’s shortcuts.")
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
                    Toggle("Show Dock icon when notes are closed", isOn: Binding(get: { model.showDockIcon }, set: { model.setDockIcon($0) }))
                    Toggle("Start QType at login", isOn: Binding(get: { model.startsAtLogin }, set: { model.setStartsAtLogin($0) }))
                    Text("Web images stay hidden in Preview. Extended Markdown may look different in other apps.")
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
        .onAppear { model.refreshFolders() }
    }
}

struct NoteBrowserView: View {
    @ObservedObject var model: AppModel
    let openNote: (URL) -> Void
    @State private var query = ""
    @State private var folder = ""
    @State private var selectedURL: URL?
    @State private var keyboardMonitor: Any?
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open Note")
                .font(.title2.weight(.semibold))
            TextField("Search names and note text", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .onSubmit {
                    openSelectedNote()
                }
                .accessibilityLabel("Search notes")
            HStack {
                Text(query.isEmpty ? "Recent notes" : "Search results")
                    .font(.headline)
                Spacer()
                Picker("Folder", selection: $folder) {
                    Text("All folders").tag("")
                    ForEach(model.folders, id: \.self) { name in Text(name).tag(name) }
                }
                .frame(maxWidth: 190)
                .accessibilityLabel("Filter notes by folder")
                if model.isSearchingNotes {
                    ProgressView().controlSize(.small).accessibilityLabel("Searching notes")
                }
                Button("Refresh") { model.refreshLocalFiles() }
            }
            if model.noteResults.isEmpty && !model.isSearchingNotes {
                Text(query.isEmpty ? "No notes yet. Use a shortcut or New Note to create one." : "No matching notes.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.noteResults, selection: $selectedURL) { result in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.name).font(.body.weight(.medium))
                            HStack {
                                Text(result.folder.isEmpty ? "QType" : result.folder)
                                Spacer()
                                Text(result.modified.formatted(date: .abbreviated, time: .shortened))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            if let excerpt = result.excerpt {
                                Text(excerpt)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { selectedURL = result.url; openNote(result.url) }
                    .tag(result.url)
                    .accessibilityLabel("Open \(result.name) in \(result.folder.isEmpty ? "QType" : result.folder)")
                }
            }
            if let message = model.message {
                Text(message).foregroundStyle(.red).font(.caption)
            }
        }
        .padding(20)
        .frame(minWidth: 440, minHeight: 360)
        .onAppear {
            model.searchNotes(query, folder: folder.isEmpty ? nil : folder)
            searchFocused = true
            keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard event.window?.title == "Open Note — \(AppIdentity.name)",
                      event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return event }
                switch event.keyCode {
                case 125: moveSelection(1); return nil
                case 126: moveSelection(-1); return nil
                case 36: openSelectedNote(); return nil
                case 53: event.window?.performClose(nil); return nil
                default: return event
                }
            }
        }
        .onDisappear {
            if let keyboardMonitor { NSEvent.removeMonitor(keyboardMonitor) }
            keyboardMonitor = nil
        }
        .onChange(of: query) { model.searchNotes($0, folder: folder.isEmpty ? nil : folder) }
        .onChange(of: folder) { model.searchNotes(query, folder: $0.isEmpty ? nil : $0) }
        .onChange(of: model.noteResults) { results in
            if !results.contains(where: { $0.url == selectedURL }) { selectedURL = results.first?.url }
        }
    }

    private func openSelectedNote() {
        if let url = selectedURL ?? model.noteResults.first?.url { openNote(url) }
    }

    private func moveSelection(_ direction: Int) {
        guard !model.noteResults.isEmpty else { return }
        let index = model.noteResults.firstIndex(where: { $0.url == selectedURL }) ?? 0
        let next = min(max(index + direction, 0), model.noteResults.count - 1)
        selectedURL = model.noteResults[next].url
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
    let onDelete: () -> Void
    let onTogglePin: () -> Void
    let onOpenNote: () -> Void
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
                if !note.isPinned {
                    Text(".md")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Picker("Folder", selection: Binding(get: { note.folder }, set: { folder in
                        note.moveOrRename(to: note.title, folder: folder)
                    })) {
                        Text("QType").tag("")
                        ForEach(model.folders, id: \.self) { folder in Text(folder).tag(folder) }
                    }
                    .labelsHidden()
                    .frame(width: 155)
                    .accessibilityLabel("Destination folder")
                } else {
                    Menu {
                        Button("QType") { note.moveOrRename(to: note.title, folder: "") }
                        ForEach(model.folders, id: \.self) { folder in
                            Button(folder) { note.moveOrRename(to: note.title, folder: folder) }
                        }
                    } label: {
                        Text(note.displayFolder).lineLimit(1).frame(maxWidth: 90)
                    }
                    .menuStyle(.borderlessButton)
                    .help("Current folder: \(note.displayFolder)")
                    .accessibilityLabel("Current folder: \(note.displayFolder). Choose a folder")
                }
                Button(action: { note.togglePreview() }) {
                    if note.isPinned { Image(systemName: note.isPreview ? "square.and.pencil" : "text.book.closed") }
                    else { Text(note.isPreview ? "Edit" : "Preview") }
                }
                    .accessibilityLabel(note.isPreview ? "Edit Markdown source" : "Preview Markdown")
                if note.isPinned {
                    Menu {
                        Button("Open Note…") { onOpenNote() }
                        Button("New Note in General") { model.createNote() }
                        Button("Reveal in Finder") { note.revealInFinder() }
                        Divider()
                        Button("Toggle Task  ⌘⇧L") { note.toggleTask() }
                        Divider()
                        Section("Basic") {
                            ForEach(MarkdownInsert.allCases.filter(\.isBasic), id: \.rawValue) { feature in
                                Button(feature.menuLabel) { note.requestMarkdownInsert(feature) }
                            }
                            Button("Image from File…") { note.chooseImageFile() }
                        }
                        Section("Extended") {
                            ForEach(MarkdownInsert.allCases.filter { !$0.isBasic }, id: \.rawValue) { feature in
                                Button(feature.menuLabel) { note.requestMarkdownInsert(feature) }
                            }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .help("Insert Markdown")
                    .accessibilityLabel("Insert Markdown")
                }
                Button(action: onTogglePin) { Image(systemName: note.isPinned ? "pin.fill" : "pin") }
                    .buttonStyle(.borderless)
                    .foregroundColor(note.isPinned ? (note.isActive ? .accentColor : .secondary) : .secondary)
                    .help(note.isPinned ? "Unpin floating note" : "Pin as floating note")
                    .accessibilityLabel(note.isPinned ? "Unpin floating note" : "Pin as floating note")
                Button(action: onDelete) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("Move note to Trash")
                    .accessibilityLabel("Delete note")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, note.isPinned ? 8 : 12)
            .background(note.isPinned ? Color(nsColor: .controlBackgroundColor) : Color(nsColor: .windowBackgroundColor))

            Divider()

            if note.isPreview && note.hasRemoteImages {
                Text("Web images stay hidden in Preview. Select Edit to see their links.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
            }

            Group {
                if note.isPreview {
                    MarkdownPreviewView(note: note)
                } else {
                    EditorTextView(note: note)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack {
                if let error = note.error ?? note.previewError {
                    Text(error).foregroundStyle(.red).lineLimit(1)
                } else {
                    Text(note.displayFolder)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(note.saveState)
                    .foregroundStyle(note.saveState == "Saved" ? .secondary : .primary)
                    .accessibilityLabel("Save status: \(note.saveState)")
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(model.$folders) { note.availableFolders = $0 }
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
        let editor = MarkdownTextView(frame: .zero)
        editor.isRichText = false
        editor.allowsUndo = true
        editor.usesFindPanel = true
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainerInset = NSSize(width: 2, height: 12)
        editor.textContainer?.lineFragmentPadding = 4
        editor.font = .systemFont(ofSize: 16)
        editor.textColor = .labelColor
        editor.backgroundColor = .textBackgroundColor
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.string = note.text
        let length = (editor.string as NSString).length
        let start = min(note.editorSelection.location, length)
        editor.setSelectedRange(NSRange(location: start, length: min(note.editorSelection.length, length - start)))
        editor.delegate = context.coordinator
        editor.onInsertMarkdown = { [weak note] feature in note?.requestMarkdownInsert(feature) }
        editor.onToggleTask = { [weak note] in note?.toggleTask() }
        scroll.documentView = editor
        note.editor = editor
        DispatchQueue.main.async { [weak note, weak editor] in
            guard let note, let editor, note.editor === editor else { return }
            editor.enclosingScrollView?.contentView.scroll(to: note.editorScrollOrigin)
            note.performPendingMarkdownInsert()
            if note.focusEditorWhenAvailable {
                editor.window?.makeFirstResponder(editor)
                note.focusEditorWhenAvailable = false
            }
        }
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

final class MarkdownTextView: NSTextView {
    var onInsertMarkdown: ((MarkdownInsert) -> Void)?
    var onToggleTask: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers?.lowercased() == "l",
           event.modifierFlags.intersection([.command, .option, .control, .shift]) == [.command, .shift] {
            onToggleTask?()
            return
        }
        if let feature = MarkdownInsert.matching(event), let onInsertMarkdown {
            onInsertMarkdown(feature)
            return
        }
        super.keyDown(with: event)
    }

    private func currentLine() -> (NSRange, String) {
        let source = string as NSString
        let caret = min(selectedRange().location, source.length)
        let range = source.lineRange(for: NSRange(location: caret, length: 0))
        return (range, source.substring(with: range).trimmingCharacters(in: .newlines))
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        if let input = insertString as? String, input == " ", selectedRange().length == 0 {
            let (lineRange, line) = currentLine()
            let caret = selectedRange().location
            let before = (string as NSString).substring(with: NSRange(location: lineRange.location, length: caret - lineRange.location))
            if before.dropLast().allSatisfy({ $0 == " " || $0 == "\t" }), before.last == ".", line.hasPrefix(before) {
                super.insertText("* ", replacementRange: NSRange(location: caret - 1, length: 1))
                return
            }
        }
        super.insertText(insertString, replacementRange: replacementRange)
    }

    override func insertNewline(_ sender: Any?) {
        guard let edit = MarkdownListEditing.edit(.newline, source: string, selection: selectedRange()) else {
            super.insertNewline(sender)
            return
        }
        super.insertText(edit.replacement, replacementRange: edit.range)
    }

    override func insertTab(_ sender: Any?) {
        if let edit = MarkdownTableEditing.tab(source: string, selection: selectedRange()) {
            if !edit.replacement.isEmpty { super.insertText(edit.replacement, replacementRange: edit.range) }
            if let selection = edit.selection { setSelectedRange(selection) }
            return
        }
        guard let edit = MarkdownListEditing.edit(.indent, source: string, selection: selectedRange()) else {
            super.insertTab(sender)
            return
        }
        super.insertText(edit.replacement, replacementRange: edit.range)
        if let selection = edit.selection { setSelectedRange(selection) }
    }

    override func insertBacktab(_ sender: Any?) {
        guard let edit = MarkdownListEditing.edit(.outdent, source: string, selection: selectedRange()) else {
            super.insertBacktab(sender)
            return
        }
        super.insertText(edit.replacement, replacementRange: edit.range)
        if let selection = edit.selection { setSelectedRange(selection) }
    }
}
