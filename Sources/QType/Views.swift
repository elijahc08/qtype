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
                    Toggle("Show Dock icon when notes are closed", isOn: Binding(get: { model.showDockIcon }, set: { model.setDockIcon($0) }))
                    Text("Pinned notes hide the Dock icon and app menu so they can stay over full-screen apps. The menu bar control stays available.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
    let onDelete: () -> Void
    let onTogglePin: () -> Void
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
                        ForEach(model.folders, id: \.self) { folder in Text(folder).tag(folder) }
                    }
                    .labelsHidden()
                    .frame(width: 155)
                    .accessibilityLabel("Destination folder")
                }
                Button(action: { note.isPreview.toggle() }) {
                    if note.isPinned { Image(systemName: note.isPreview ? "square.and.pencil" : "text.book.closed") }
                    else { Text(note.isPreview ? "Edit" : "Preview") }
                }
                    .accessibilityLabel(note.isPreview ? "Edit Markdown source" : "Preview Markdown")
                if note.isPinned {
                    Menu {
                        ForEach(MarkdownInsert.allCases, id: \.rawValue) { feature in
                            Button(feature.title) { note.requestMarkdownInsert(feature) }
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
        editor.delegate = context.coordinator
        editor.onInsertMarkdown = { [weak note] feature in note?.requestMarkdownInsert(feature) }
        scroll.documentView = editor
        note.editor = editor
        DispatchQueue.main.async { [weak note, weak editor] in
            guard let note, let editor, note.editor === editor else { return }
            note.performPendingMarkdownInsert()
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

    override func keyDown(with event: NSEvent) {
        if let feature = MarkdownInsert.matching(event), let onInsertMarkdown {
            onInsertMarkdown(feature)
            return
        }
        super.keyDown(with: event)
    }

    private struct ListLine {
        let indent: String
        let marker: String
        let content: String

        var nextMarker: String {
            guard let number = Int(marker.dropLast()), let last = marker.last else { return marker }
            return "\(number + 1)\(last)"
        }
    }

    private static let listPattern = try! NSRegularExpression(pattern: "^([ \\t]*)([-*+]|[0-9]+[.)]) (.*)$")

    private func currentLine() -> (NSRange, String) {
        let source = string as NSString
        let caret = min(selectedRange().location, source.length)
        let range = source.lineRange(for: NSRange(location: caret, length: 0))
        return (range, source.substring(with: range).trimmingCharacters(in: .newlines))
    }

    private func listLine(_ text: String) -> ListLine? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = Self.listPattern.firstMatch(in: text, range: range),
              let indentRange = Range(match.range(at: 1), in: text),
              let markerRange = Range(match.range(at: 2), in: text),
              let contentRange = Range(match.range(at: 3), in: text) else { return nil }
        return ListLine(indent: String(text[indentRange]), marker: String(text[markerRange]), content: String(text[contentRange]))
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
        let (range, line) = currentLine()
        guard selectedRange().length == 0, let item = listLine(line) else { super.insertNewline(sender); return }
        if item.content.isEmpty {
            super.insertText("", replacementRange: NSRange(location: range.location, length: (item.indent + item.marker + " ").utf16.count))
        } else {
            super.insertText("\n\(item.indent)\(item.nextMarker) ", replacementRange: selectedRange())
        }
    }

    override func insertTab(_ sender: Any?) {
        let (range, line) = currentLine()
        guard let item = listLine(line) else { super.insertTab(sender); return }
        let spaces = String(repeating: " ", count: item.marker.utf16.count + 1)
        let selection = selectedRange()
        super.insertText(spaces, replacementRange: NSRange(location: range.location, length: 0))
        setSelectedRange(NSRange(location: selection.location + spaces.utf16.count, length: selection.length))
    }

    override func insertBacktab(_ sender: Any?) {
        let (range, line) = currentLine()
        guard let item = listLine(line), !item.indent.isEmpty else { super.insertBacktab(sender); return }
        let count = min(item.indent.utf16.count, item.marker.utf16.count + 1)
        let selection = selectedRange()
        super.insertText("", replacementRange: NSRange(location: range.location, length: count))
        setSelectedRange(NSRange(location: max(range.location, selection.location - count), length: selection.length))
    }
}
