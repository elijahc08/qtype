import AppKit
import Carbon
import Combine
import Foundation
import Darwin
import ServiceManagement

struct ShortcutRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var keyCode: UInt32 = 0
    var modifiers: UInt32 = 0
    var label = "Record shortcut"
    var folder = "general"
    var paused = false

    var isComplete: Bool { modifiers != 0 && label != "Record shortcut" }
}

private struct SavedSettings: Codable {
    var rootPath: String?
    var rules: [ShortcutRule]
    var showDockIcon: Bool
}

@MainActor
final class AppModel: ObservableObject {
    @Published var rootURL: URL?
    @Published var folders: [String] = []
    @Published var rules: [ShortcutRule] = []
    @Published var statusByRule: [UUID: String] = [:]
    @Published var message: String?
    @Published var showDockIcon = false
    @Published var recordingRuleID: UUID?
    @Published var testingRuleID: UUID?
    @Published var testMessage: String?

    var openNote: ((NoteModel) -> Void)?
    var updateDockPolicy: (() -> Void)?
    var shortcuts: ShortcutManager?
    private var refreshTimer: Timer?
    private var localMonitor: Any?
    private var settingsURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("QType", isDirectory: true).appendingPathComponent("settings.json")
    }

    init() {
        if let data = try? Data(contentsOf: settingsURL),
           let saved = try? JSONDecoder().decode(SavedSettings.self, from: data) {
            rootURL = saved.rootPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
            rules = saved.rules
            showDockIcon = saved.showDockIcon
        }
        refreshFolders()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshFolders() }
        }
    }

    func persist() {
        let saved = SavedSettings(rootPath: rootURL?.path, rules: rules, showDockIcon: showDockIcon)
        do {
            try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: settingsURL, options: .atomic)
        } catch {
            message = "Could not save QType settings: \(error.localizedDescription)"
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a place for QType"
        panel.message = "Select an existing QType folder, or select its parent. QType creates only general. Choose a folder outside iCloud for notes that stay on this Mac."
        panel.prompt = "Use Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let selected = panel.url else { return }
        let root = selected.lastPathComponent == "QType" ? selected : selected.appendingPathComponent("QType", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: root.appendingPathComponent("general", isDirectory: true), withIntermediateDirectories: true)
            rootURL = root
            message = nil
            refreshFolders()
            persist()
            shortcuts?.registerAll()
        } catch {
            message = "Could not open the QType folder: \(error.localizedDescription). Choose another location."
        }
    }

    func refreshFolders() {
        guard let root = rootURL else { folders = []; return }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            if !folders.isEmpty { folders = [] }
            message = "The QType folder is unavailable. Connect its drive or choose the folder again."
            shortcuts?.registerAll()
            return
        }
        var found: [String] = []
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        if let enumerator = FileManager.default.enumerator(atPath: root.path) {
            for case let relativePath as String in enumerator {
                let url = root.appendingPathComponent(relativePath)
                if url.lastPathComponent.hasPrefix(".") { enumerator.skipDescendants(); continue }
                guard let values = try? url.resourceValues(forKeys: keys) else { continue }
                if values.isSymbolicLink == true { enumerator.skipDescendants(); continue }
                if values.isDirectory == true {
                    found.append(relativePath)
                }
            }
        }
        found.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        if found != folders {
            folders = found
            shortcuts?.registerAll()
        }
        if message?.hasPrefix("The QType folder is unavailable") == true { message = nil }
    }

    func addRule() {
        rules.append(ShortcutRule())
        persist()
    }

    func updateRule(_ rule: ShortcutRule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[index] = rule
        persist()
        shortcuts?.registerAll()
    }

    func removeRule(_ id: UUID) {
        rules.removeAll { $0.id == id }
        persist()
        shortcuts?.registerAll()
    }

    func record(_ id: UUID) {
        cancelRecording()
        recordingRuleID = id
        testMessage = "Press a key with Command, Option, or Control. Press Escape to cancel."
        shortcuts?.registerAll()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            Task { @MainActor in self.capture(event, for: id) }
            return nil
        }
    }

    private func capture(_ event: NSEvent, for id: UUID) {
        if event.keyCode == 53 { cancelRecording(); return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        guard modifiers & (UInt32(cmdKey) | UInt32(optionKey) | UInt32(controlKey)) != 0 else {
            testMessage = "Add Command, Option, or Control to this key."
            return
        }
        let key = keyName(for: event)
        guard !key.isEmpty else { return }
        guard let index = rules.firstIndex(where: { $0.id == id }) else { cancelRecording(); return }
        let prefix = (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "") + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "")
        rules[index].keyCode = UInt32(event.keyCode)
        rules[index].modifiers = modifiers
        rules[index].label = prefix + key
        cancelRecording()
        persist()
        shortcuts?.registerAll()
    }

    private func keyName(for event: NSEvent) -> String {
        let special: [UInt16: String] = [36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Escape", 123: "←", 124: "→", 125: "↓", 126: "↑", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        if let name = special[event.keyCode] { return name }
        return event.charactersIgnoringModifiers?.uppercased().filter { character in
            character.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value != 127 }
        } ?? ""
    }

    func cancelRecording() {
        if recordingRuleID != nil { testMessage = nil }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
        recordingRuleID = nil
        shortcuts?.registerAll()
    }

    func test(_ id: UUID) {
        testingRuleID = id
        testMessage = "Press \(rules.first(where: { $0.id == id })?.label ?? "the shortcut") now."
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard self?.testingRuleID == id else { return }
            self?.testingRuleID = nil
            self?.testMessage = "QType did not receive that shortcut. Choose another key combination."
        }
    }

    func shortcutPressed(_ id: UUID) {
        if testingRuleID == id {
            testingRuleID = nil
            testMessage = "Shortcut works."
            return
        }
        guard let rule = rules.first(where: { $0.id == id }) else { return }
        createNote(in: rule.folder)
    }

    func createNote(in folder: String = "general") {
        guard let root = rootURL, folders.contains(folder) else {
            message = "The destination folder is unavailable. Choose an existing folder in Settings."
            return
        }
        let destination = root.appendingPathComponent(folder, isDirectory: true)
        var highest = 0
        let expression = try! NSRegularExpression(pattern: "^Note\\s*(\\d+)$")
        if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "md" {
                let stem = url.deletingPathExtension().lastPathComponent
                let range = NSRange(stem.startIndex..<stem.endIndex, in: stem)
                if let match = expression.firstMatch(in: stem, range: range),
                   let numberRange = Range(match.range(at: 1), in: stem),
                   let number = Int(stem[numberRange]) {
                    highest = max(highest, number)
                }
            }
        }
        for number in (highest + 1)...Int.max {
            let title = "Note \(number)"
            let url = destination.appendingPathComponent(title).appendingPathExtension("md")
            let descriptor = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            if descriptor >= 0 {
                Darwin.close(descriptor)
                openNote?(NoteModel(fileURL: url, rootURL: root, folders: folders))
                return
            }
            if errno != EEXIST {
                message = "Could not create a note: \(String(cString: strerror(errno))). Check folder access."
                return
            }
        }
    }

    func setDockIcon(_ show: Bool) {
        showDockIcon = show
        updateDockPolicy?()
        persist()
    }

    var startsAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func setStartsAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            message = nil
            objectWillChange.send()
        } catch {
            message = "Could not change Start at Login: \(error.localizedDescription). Check Login Items in System Settings."
        }
    }
}

@MainActor
final class NoteModel: ObservableObject, Identifiable {
    let id = UUID()
    @Published var title: String
    @Published var folder: String
    @Published var text: String
    @Published var saveState = "Saved"
    @Published var error: String?
    @Published var availableFolders: [String]
    @Published var isPreview = false
    @Published var isPinned = false
    @Published var isActive = false
    let rootURL: URL
    private(set) var fileURL: URL
    weak var editor: NSTextView?
    private var pendingMarkdownInsert: MarkdownInsert?
    private var pendingSave: DispatchWorkItem?
    private var isDeleted = false

    init(fileURL: URL, rootURL: URL, folders: [String]) {
        self.fileURL = fileURL
        self.rootURL = rootURL
        self.title = fileURL.deletingPathExtension().lastPathComponent
        self.folder = String(fileURL.deletingLastPathComponent().path.dropFirst(rootURL.path.count + 1))
        self.availableFolders = folders
        self.text = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
    }

    func changed(_ newText: String) {
        text = newText
        saveState = "Saving…"
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func save() {
        pendingSave?.cancel()
        guard !isDeleted else { return }
        do {
            try Data(text.utf8).write(to: fileURL, options: .atomic)
            saveState = "Saved"
            error = nil
        } catch {
            saveState = "Save failed"
            self.error = "Could not save this note: \(error.localizedDescription)"
        }
    }

    func moveToTrash() -> Bool {
        pendingSave?.cancel()
        guard !isDeleted else { return true }
        save()
        guard saveState == "Saved" else { return false }
        do {
            try FileManager.default.trashItem(at: fileURL, resultingItemURL: nil)
            isDeleted = true
            return true
        } catch {
            self.error = "Could not move this note to Trash: \(error.localizedDescription)"
            saveState = "Delete failed"
            return false
        }
    }

    func moveOrRename(to proposedTitle: String, folder proposedFolder: String) {
        let clean = proposedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != ".", clean != "..", !clean.contains("/"), !clean.contains(":") else {
            title = fileURL.deletingPathExtension().lastPathComponent
            error = "Use a name without slashes or colons."
            return
        }
        guard availableFolders.contains(proposedFolder) else {
            folder = String(fileURL.deletingLastPathComponent().path.dropFirst(rootURL.path.count + 1))
            error = "That folder is unavailable. Choose an existing folder."
            return
        }
        save()
        guard saveState == "Saved" else { return }
        let target = rootURL.appendingPathComponent(proposedFolder, isDirectory: true).appendingPathComponent(clean).appendingPathExtension("md")
        guard target != fileURL else { title = clean; folder = proposedFolder; return }
        guard !FileManager.default.fileExists(atPath: target.path) else {
            title = fileURL.deletingPathExtension().lastPathComponent
            folder = String(fileURL.deletingLastPathComponent().path.dropFirst(rootURL.path.count + 1))
            error = "A note with this name already exists there. Choose another name."
            return
        }
        do {
            try FileManager.default.moveItem(at: fileURL, to: target)
            fileURL = target
            title = clean
            folder = proposedFolder
            error = nil
        } catch {
            title = fileURL.deletingPathExtension().lastPathComponent
            folder = String(fileURL.deletingLastPathComponent().path.dropFirst(rootURL.path.count + 1))
            self.error = "Could not move this note: \(error.localizedDescription)"
        }
    }

    func wrapSelection(prefix: String, suffix: String) {
        guard let editor else { return }
        let selection = editor.selectedRange()
        let source = editor.string as NSString
        let selected = source.substring(with: selection)
        editor.insertText(prefix + selected + suffix, replacementRange: selection)
        editor.setSelectedRange(NSRange(location: selection.location + prefix.utf16.count, length: selected.utf16.count))
        editor.window?.makeFirstResponder(editor)
    }

    func insertPrefix(_ prefix: String) {
        guard let editor else { return }
        let selection = editor.selectedRange()
        let source = editor.string as NSString
        let line = source.lineRange(for: selection)
        editor.insertText(prefix, replacementRange: NSRange(location: line.location, length: 0))
        editor.window?.makeFirstResponder(editor)
    }

    func insertMarkdown(_ feature: MarkdownInsert) {
        guard let editor else { return }
        let selection = editor.selectedRange()
        let source = editor.string as NSString
        let selectedText = source.substring(with: selection)
        let editableText = selectedText.isEmpty ? feature.placeholder : selectedText
        let marker = "{{text}}"
        var template = feature.template
        if feature == .footnote {
            var number = 1
            while source.range(of: "[^\(number)]").location != NSNotFound { number += 1 }
            template = template.replacingOccurrences(of: "[^1]", with: "[^\(number)]")
        }
        let markerRange = (template as NSString).range(of: marker)
        let body = template.replacingOccurrences(of: marker, with: editableText)
        let before = source.substring(to: selection.location)
        let after = source.substring(from: NSMaxRange(selection))
        let leadingNewline = feature.isBlock && !before.isEmpty && !before.hasSuffix("\n") ? "\n" : ""
        let trailingNewline = feature.isBlock && !after.isEmpty && !after.hasPrefix("\n") && !body.hasSuffix("\n") ? "\n" : ""
        editor.insertText(leadingNewline + body + trailingNewline, replacementRange: selection)
        if markerRange.location != NSNotFound {
            editor.setSelectedRange(NSRange(location: selection.location + leadingNewline.utf16.count + markerRange.location,
                                            length: editableText.utf16.count))
        }
        editor.window?.makeFirstResponder(editor)
    }

    func requestMarkdownInsert(_ feature: MarkdownInsert) {
        if isPreview {
            pendingMarkdownInsert = feature
            isPreview = false
        } else {
            insertMarkdown(feature)
        }
    }

    func performPendingMarkdownInsert() {
        guard let feature = pendingMarkdownInsert, !isPreview else { return }
        pendingMarkdownInsert = nil
        insertMarkdown(feature)
    }
}
