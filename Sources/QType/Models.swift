import AppKit
import Carbon
import Combine
import Foundation
import ServiceManagement
import UniformTypeIdentifiers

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
    @Published var showDockIcon = AppIdentity.isTestBuild
    @Published var recordingRuleID: UUID?
    @Published var testingRuleID: UUID?
    @Published var testMessage: String?
    @Published var noteResults: [NoteSearchResult] = []
    @Published var recentNotes: [NoteSearchResult] = []
    @Published var isSearchingNotes = false

    var openNote: ((NoteModel) -> Void)?
    var updateDockPolicy: (() -> Void)?
    var shortcuts: ShortcutManager?
    private var noteSearchTask: Task<Void, Never>?
    private var recentNotesTask: Task<Void, Never>?
    private var currentSearchQuery = ""
    private var currentSearchFolder: String?
    private var folderWatcher: FolderWatcher?
    private var localMonitor: Any?
    private var settingsURL: URL {
        if let override = ProcessInfo.processInfo.environment["QTYPE_TEST_SETTINGS_URL"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent(AppIdentity.name, isDirectory: true).appendingPathComponent("settings.json")
    }

    init() {
        if let data = try? Data(contentsOf: settingsURL),
           let saved = try? JSONDecoder().decode(SavedSettings.self, from: data) {
            rootURL = saved.rootPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
            rules = saved.rules
            showDockIcon = saved.showDockIcon
        }
        refreshFolders()
        watchFolders()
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
            watchFolders()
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

    func searchNotes(_ query: String, folder: String? = nil) {
        noteSearchTask?.cancel()
        currentSearchQuery = query
        currentSearchFolder = folder
        noteResults = []
        guard let root = rootURL else {
            isSearchingNotes = false
            return
        }
        isSearchingNotes = true
        noteSearchTask = Task.detached(priority: .userInitiated) { [weak self] in
            if !query.isEmpty { try? await Task.sleep(nanoseconds: 150_000_000) }
            guard !Task.isCancelled else { return }
            let results = NoteIndex.search(root: root, query: query, folder: folder)
            guard !Task.isCancelled else { return }
            await self?.applyNoteSearchResults(results, query: query, folder: folder)
        }
    }

    func refreshRecentNotes() {
        recentNotesTask?.cancel()
        guard let root = rootURL else { recentNotes = []; return }
        recentNotesTask = Task.detached(priority: .userInitiated) { [weak self] in
            let results = NoteIndex.search(root: root, query: "", limit: 7)
            guard !Task.isCancelled else { return }
            await self?.setRecentNotes(results, root: root)
        }
    }

    private func setRecentNotes(_ results: [NoteSearchResult], root: URL) {
        guard rootURL == root else { return }
        recentNotes = results
    }

    private func applyNoteSearchResults(_ results: [NoteSearchResult], query: String, folder: String?) {
        guard currentSearchQuery == query, currentSearchFolder == folder else { return }
        noteResults = results
        isSearchingNotes = false
    }

    func refreshLocalFiles() {
        refreshFolders()
        refreshRecentNotes()
        searchNotes(currentSearchQuery, folder: currentSearchFolder)
    }

    private func watchFolders() {
        folderWatcher = nil
        guard let root = rootURL else { return }
        folderWatcher = FolderWatcher(root: root) { [weak self] in
            self?.refreshLocalFiles()
        }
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
        refreshFolders()
        guard let root = rootURL, folders.contains(folder) else {
            message = "The destination folder is unavailable. Choose an existing folder in Settings."
            return
        }
        let destination = root.appendingPathComponent(folder, isDirectory: true)
        do {
            let url = try NoteFileOperations.createNextNote(root: root, destination: destination)
            openNote?(try NoteModel(fileURL: url, rootURL: root, folders: folders))
            refreshRecentNotes()
        } catch {
            message = "Could not create or open a note: \(error.localizedDescription). Check folder access."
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
    @Published var previewError: String?
    private(set) var saveFailureKind: NoteStorageError?
    @Published var availableFolders: [String]
    @Published var isPreview = false
    @Published var isPinned = false
    @Published var isActive = false
    let rootURL: URL
    private(set) var fileURL: URL
    private let storage: NoteStorage
    weak var editor: NSTextView?
    var onSaveFailure: (() -> Void)?
    var onFileURLChange: ((URL) -> Void)?
    var focusEditorWhenAvailable = false
    var editorSelection = NSRange(location: 0, length: 0)
    var editorScrollOrigin = NSPoint.zero
    private var pendingMarkdownInsert: MarkdownInsert?
    private var pendingImagePath: String?
    private var pendingSave: DispatchWorkItem?
    private var isDeleted = false

    init(fileURL: URL, rootURL: URL, folders: [String]) throws {
        let loaded = try NoteStorage(url: fileURL)
        storage = loaded
        self.fileURL = fileURL
        self.rootURL = rootURL
        self.title = fileURL.deletingPathExtension().lastPathComponent
        self.folder = Self.relativeFolder(for: fileURL, root: rootURL)
        self.availableFolders = folders
        self.text = loaded.text
    }

    func changed(_ newText: String) {
        text = newText
        saveState = "Saving…"
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func togglePreview() {
        if isPreview {
            focusEditorWhenAvailable = true
        } else if let editor {
            editorSelection = editor.selectedRange()
            editorScrollOrigin = editor.enclosingScrollView?.contentView.bounds.origin ?? .zero
        }
        previewError = nil
        isPreview.toggle()
    }

    var hasRemoteImages: Bool {
        text.range(of: #"!\[[^\]]*\]\(https?://"#, options: .regularExpression) != nil
    }

    @discardableResult
    func save() -> Bool {
        pendingSave?.cancel()
        guard !isDeleted else { return true }
        do {
            try storage.save(text)
            saveState = "Saved"
            error = nil
            saveFailureKind = nil
            return true
        } catch {
            saveState = "Save failed"
            self.error = error.localizedDescription
            saveFailureKind = error as? NoteStorageError
            onSaveFailure?()
            return false
        }
    }

    var saveFailureIsMissingFile: Bool {
        if case .missing = saveFailureKind { return true }
        return false
    }

    var canReloadFromDisk: Bool { !saveFailureIsMissingFile }
    var hasUnsavedText: Bool { storage.hasLocalChanges(text) }

    private static func relativeFolder(for url: URL, root: URL) -> String {
        let canonicalRoot = NotePath.canonical(root).path
        let rootPath = canonicalRoot + "/"
        let folderPath = NotePath.canonical(url.deletingLastPathComponent()).path
        if folderPath == canonicalRoot { return "" }
        return folderPath.hasPrefix(rootPath) ? String(folderPath.dropFirst(rootPath.count)) : "general"
    }

    var displayFolder: String { folder.isEmpty ? rootURL.lastPathComponent : folder }

    @discardableResult
    func reloadFromDisk(discardUnsavedText: Bool = false) -> Bool {
        guard canReloadFromDisk, !hasUnsavedText || discardUnsavedText else { return false }
        do {
            text = try storage.reloadFromDisk()
            editor?.string = text
            saveState = "Saved"
            error = nil
            saveFailureKind = nil
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func locateMovedFile(at selectedURL: URL) -> Bool {
        let selectedURL = NotePath.canonical(selectedURL)
        let rootPath = NotePath.canonical(rootURL).path + "/"
        guard selectedURL.path.hasPrefix(rootPath),
              selectedURL.pathExtension.lowercased() == "md" else {
            error = "Choose a Markdown file inside the QType folder."
            return false
        }
        do {
            try storage.locate(selectedURL)
            fileURL = selectedURL
            title = selectedURL.deletingPathExtension().lastPathComponent
            folder = Self.relativeFolder(for: selectedURL, root: rootURL)
            onFileURLChange?(fileURL)
            return save()
        } catch {
            self.error = error.localizedDescription
            onSaveFailure?()
            return false
        }
    }

    @discardableResult
    func saveSeparateCopy() -> Bool {
        do {
            guard let directory = NotePath.recoveryDirectory(root: rootURL,
                                                            original: fileURL.deletingLastPathComponent()) else {
                self.error = "The QType folder is unavailable. Restore it before saving a copy. Your edits remain open."
                saveState = "Save failed"
                return false
            }
            fileURL = try storage.saveSeparateCopy(text, in: directory)
            title = fileURL.deletingPathExtension().lastPathComponent
            folder = Self.relativeFolder(for: fileURL, root: rootURL)
            onFileURLChange?(fileURL)
            saveState = "Saved"
            error = nil
            saveFailureKind = nil
            return true
        } catch {
            saveState = "Save failed"
            self.error = "Could not save a copy: \(error.localizedDescription)"
            return false
        }
    }

    func moveToTrash() -> Bool {
        pendingSave?.cancel()
        guard !isDeleted else { return true }
        guard save() else { return false }
        do {
            try storage.verifyCurrentFile()
            try FileManager.default.trashItem(at: fileURL, resultingItemURL: nil)
            isDeleted = true
            return true
        } catch {
            self.error = "Could not move this note to Trash: \(error.localizedDescription)"
            saveState = "Delete failed"
            onSaveFailure?()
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
        guard proposedFolder.isEmpty || availableFolders.contains(proposedFolder) else {
            folder = Self.relativeFolder(for: fileURL, root: rootURL)
            error = "That folder is unavailable. Choose an existing folder."
            return
        }
        guard save() else { return }
        let target = rootURL.appendingPathComponent(proposedFolder, isDirectory: true).appendingPathComponent(clean).appendingPathExtension("md")
        guard target != fileURL else { title = clean; folder = proposedFolder; return }
        guard !FileManager.default.fileExists(atPath: target.path) else {
            title = fileURL.deletingPathExtension().lastPathComponent
            folder = Self.relativeFolder(for: fileURL, root: rootURL)
            error = "A note with this name already exists there. Choose another name."
            return
        }
        var didMove = false
        do {
            try NoteFileOperations.moveWithoutReplacing(from: fileURL, to: target)
            didMove = true
            fileURL = target
            title = clean
            folder = proposedFolder
            onFileURLChange?(fileURL)
            try storage.moved(to: target)
            error = nil
        } catch {
            if !didMove {
                title = fileURL.deletingPathExtension().lastPathComponent
                folder = Self.relativeFolder(for: fileURL, root: rootURL)
                self.error = "Could not move this note: \(error.localizedDescription)"
            } else {
                saveState = "Save failed"
                self.error = "The note moved, but QType could not verify its contents: \(error.localizedDescription)"
                saveFailureKind = error as? NoteStorageError
                onSaveFailure?()
            }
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

    func revealInFinder() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            error = "Finder moved or deleted this note. Keep this window open to save your text."
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    func chooseImageFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose a local image"
        panel.allowedContentTypes = ["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp"]
            .compactMap { UTType(filenameExtension: $0) }
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let selected: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.insertChosenImage(url)
        }
        if let window = editor?.window { panel.beginSheetModal(for: window, completionHandler: selected) }
        else { selected(panel.runModal()) }
    }

    private func insertChosenImage(_ selectedURL: URL) {
        let directory = fileURL.deletingLastPathComponent()
        var target = selectedURL
        if selectedURL.deletingLastPathComponent() != directory {
            var didCopy = false
            let stem = selectedURL.deletingPathExtension().lastPathComponent
            let ext = selectedURL.pathExtension
            for number in 0...10_000 {
                let name = number == 0 ? stem : "\(stem) \(number)"
                let candidate = directory.appendingPathComponent(name).appendingPathExtension(ext)
                do {
                    try FileManager.default.copyItem(at: selectedURL, to: candidate)
                    target = candidate
                    didCopy = true
                    break
                } catch CocoaError.fileWriteFileExists {
                    continue
                } catch {
                    self.error = "Could not copy the image beside this note: \(error.localizedDescription)"
                    return
                }
            }
            guard didCopy else {
                error = "Could not choose a free image name beside this note."
                return
            }
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let path = target.lastPathComponent.addingPercentEncoding(withAllowedCharacters: allowed) ?? target.lastPathComponent
        if isPreview {
            pendingImagePath = path
            isPreview = false
        } else {
            insertImage(path: path)
        }
    }

    private func insertImage(path: String) {
        guard let editor else { return }
        let selection = editor.selectedRange()
        let source = editor.string as NSString
        let alt = selection.length == 0 ? "alt text" : source.substring(with: selection)
        let markdown = "![\(alt)](\(path))"
        editor.insertText(markdown, replacementRange: selection)
        if selection.length == 0 {
            editor.setSelectedRange(NSRange(location: selection.location + 2, length: alt.utf16.count))
        }
        editor.window?.makeFirstResponder(editor)
    }

    func toggleTask() {
        guard let editor,
              let edit = MarkdownListEditing.edit(.toggleTask, source: editor.string, selection: editor.selectedRange()) else { return }
        editor.insertText(edit.replacement, replacementRange: edit.range)
        if let selection = edit.selection { editor.setSelectedRange(selection) }
        editor.window?.makeFirstResponder(editor)
    }

    func insertMarkdown(_ feature: MarkdownInsert) {
        guard let editor else { return }
        let selection = editor.selectedRange()
        let source = editor.string as NSString
        let selectedText = source.substring(with: selection)
        if feature == .link {
            let label = selectedText.isEmpty ? "link text" : selectedText
            let url = "https://example.com"
            editor.insertText("[\(label)](\(url))", replacementRange: selection)
            editor.setSelectedRange(NSRange(location: selection.location + label.utf16.count + 3,
                                            length: url.utf16.count))
            editor.window?.makeFirstResponder(editor)
            return
        }
        if feature == .image {
            insertImage(path: "image.png")
            editor.setSelectedRange(NSRange(location: selection.location + (selectedText.isEmpty ? "alt text" : selectedText).utf16.count + 4,
                                            length: "image.png".utf16.count))
            return
        }
        if feature == .codeBlock {
            let before = source.substring(to: selection.location)
            let leading = before.isEmpty || before.hasSuffix("\n") ? "" : "\n"
            let code = selectedText.isEmpty ? "code" : selectedText
            editor.insertText("\(leading)```\n\(code)\n```\n", replacementRange: selection)
            editor.setSelectedRange(NSRange(location: selection.location + leading.utf16.count + 3, length: 0))
            editor.window?.makeFirstResponder(editor)
            return
        }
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
        guard !isPreview else { return }
        if let path = pendingImagePath {
            pendingImagePath = nil
            insertImage(path: path)
        }
        if let feature = pendingMarkdownInsert {
            pendingMarkdownInsert = nil
            insertMarkdown(feature)
        }
    }
}
