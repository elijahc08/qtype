import AppKit
import Carbon
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

enum AppIdentity {
    static var isTestBuild: Bool { Bundle.main.bundleIdentifier == "com.qtype.mac.test" }
    static var name: String { isTestBuild ? "QType Test" : "QType" }
}

@main
struct QTypeMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = QTypeDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class QTypeDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private struct WindowMetrics { let size: NSSize; let maxSize: NSSize }
    private let model = AppModel()
    private var shortcutManager: ShortcutManager?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var noteBrowserWindow: NSWindow?
    private var noteWindows: [UUID: (NSWindow, NoteModel)] = [:]
    private var normalWindowMetrics: [UUID: WindowMetrics] = [:]
    private var focusedPinnedNoteID: UUID?
    private var outsideClickMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private var keyboardLayoutObserver: NSObjectProtocol?
    private var presentedSaveAlerts: Set<UUID> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.updateDockPolicy = { [weak self] in self?.applyDockPolicy() }
        applyDockPolicy()
        model.openNote = { [weak self] note in self?.open(note) }
        shortcutManager = ShortcutManager(model: model)
        model.shortcuts = shortcutManager
        shortcutManager?.registerAll()
        installMainMenu()
        installStatusItem()
        let workspaceNotifications = NSWorkspace.shared.notificationCenter
        spaceObserver = workspaceNotifications.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.reattachPinnedWindows() }
        }
        keyboardLayoutObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(rawValue: kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.shortcutManager?.registerAll() }
        }
        openSettings()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.refreshFolders()
        model.refreshRecentNotes()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        if let keyboardLayoutObserver { DistributedNotificationCenter.default().removeObserver(keyboardLayoutObserver) }
        model.cancelRecording()
        shortcutManager?.releaseAll()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let saved = noteWindows.values.map { $0.1.save() }.allSatisfy { $0 }
        return saved ? .terminateNow : .terminateCancel
    }

    private func applyDockPolicy() {
        let hasUnpinnedNote = noteWindows.values.contains { !$0.1.isPinned }
        let hasUtilityWindow = settingsWindow?.isVisible == true || noteBrowserWindow?.isVisible == true
        let policy: NSApplication.ActivationPolicy = model.showDockIcon || hasUnpinnedNote || hasUtilityWindow ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    private func watchOutsideClicks() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in self?.clearPinnedFocus() }
        }
    }

    private func clearPinnedFocus() {
        if let noteID = focusedPinnedNoteID { noteWindows[noteID]?.1.isActive = false }
        focusedPinnedNoteID = nil
    }

    private func stopWatchingOutsideClicksIfNeeded() {
        guard !noteWindows.values.contains(where: { $0.1.isPinned }), let outsideClickMonitor else { return }
        NSEvent.removeMonitor(outsideClickMonitor)
        self.outsideClickMonitor = nil
    }

    private func reattachPinnedWindows() {
        let focusedNoteID = focusedPinnedNoteID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            guard let focusedNoteID, self.focusedPinnedNoteID == focusedNoteID,
                  let (window, note) = self.noteWindows[focusedNoteID], note.isPinned,
                  window.isVisible, window.isOnActiveSpace else { return }
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
            if !window.isKeyWindow { window.makeKey() }
            if !note.isPreview, let editor = note.editor, window.firstResponder !== editor {
                window.makeFirstResponder(editor)
            }
        }
    }

    private func activeAppFillsScreen() -> Bool {
        guard let processID = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              processID != ProcessInfo.processInfo.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        return windows.contains { info in
            guard (info[kCGWindowOwnerPID as String] as? Int32) == processID,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
            return NSScreen.screens.contains { screen in
                abs(rect.width - screen.frame.width) < 4 &&
                abs(rect.height - screen.frame.height) < 4
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { openSettings() }
        return true
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: AppIdentity.isTestBuild ? "hammer.fill" : "square.and.pencil",
                                     accessibilityDescription: AppIdentity.name)
        item.button?.toolTip = AppIdentity.name
        let menu = NSMenu()
        menu.addItem(makeItem("New Note in General", action: #selector(newGeneral), key: ""))
        menu.addItem(makeItem("Open Note…", action: #selector(findNotes), key: ""))
        menu.addItem(.separator())
        menu.addItem(makeItem("Home and Settings…", action: #selector(openSettingsAction), key: ""))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit \(AppIdentity.name)", action: #selector(quit), key: ""))
        item.menu = menu
        statusItem = item
    }

    private func installMainMenu() {
        let menu = NSMenu(title: "Main")
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: AppIdentity.name)
        appMenu.addItem(makeItem("Home and Settings…", action: #selector(openSettingsAction), key: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(makeItem("Quit \(AppIdentity.name)", action: #selector(quit), key: "q"))
        appMenuItem.submenu = appMenu
        menu.addItem(appMenuItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(makeItem("New Note in General", action: #selector(newGeneral), key: "n"))
        fileMenu.addItem(makeItem("Open Note…", action: #selector(findNotes), key: "o"))
        fileMenu.addItem(makeItem("Open Markdown File…", action: #selector(openMarkdownFile), key: ""))
        fileMenu.addItem(makeItem("Reveal in Finder", action: #selector(revealCurrentNote), key: ""))
        fileMenu.addItem(makeItem("Move Note to Trash…", action: #selector(deleteCurrentNote), key: ""))
        fileMenu.addItem(makeItem("Close Window", action: #selector(NSWindow.performClose(_:)), key: "w", target: nil))
        fileItem.submenu = fileMenu
        menu.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(makeItem("Undo", action: Selector(("undo:")), key: "z", target: nil))
        let redo = makeItem("Redo", action: Selector(("redo:")), key: "Z", target: nil)
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(makeItem("Cut", action: #selector(NSText.cut(_:)), key: "x", target: nil))
        editMenu.addItem(makeItem("Copy", action: #selector(NSText.copy(_:)), key: "c", target: nil))
        editMenu.addItem(makeItem("Paste", action: #selector(NSText.paste(_:)), key: "v", target: nil))
        editMenu.addItem(makeItem("Select All", action: #selector(NSText.selectAll(_:)), key: "a", target: nil))
        editMenu.addItem(.separator())
        let find = makeItem("Find…", action: #selector(NSTextView.performFindPanelAction(_:)), key: "f", target: nil)
        find.tag = 1
        editMenu.addItem(find)
        let replace = makeItem("Find and Replace…", action: #selector(NSTextView.performFindPanelAction(_:)), key: "f", target: nil)
        replace.keyEquivalentModifierMask = [.command, .option]
        replace.tag = 12
        editMenu.addItem(replace)
        editItem.submenu = editMenu
        menu.addItem(editItem)

        let formatItem = NSMenuItem()
        let formatMenu = NSMenu(title: "Format")
        formatMenu.addItem(makeItem("Bold", action: #selector(bold), key: "b"))
        formatMenu.addItem(makeItem("Italic", action: #selector(italic), key: "i"))
        formatMenu.addItem(makeItem("Heading", action: #selector(heading), key: ""))
        formatMenu.addItem(makeItem("Dashed List", action: #selector(dashedList), key: ""))
        formatMenu.addItem(makeItem("Dotted List", action: #selector(dottedList), key: ""))
        formatMenu.addItem(makeItem("Numbered List", action: #selector(numberedList), key: ""))
        let toggleTask = makeItem("Toggle Task", action: #selector(toggleTaskAction), key: "l")
        toggleTask.keyEquivalentModifierMask = [.command, .shift]
        formatMenu.addItem(toggleTask)
        formatItem.submenu = formatMenu
        menu.addItem(formatItem)

        let insertItem = NSMenuItem()
        let insertMenu = NSMenu(title: "Insert")
        let basicHeading = NSMenuItem(title: "Basic", action: nil, keyEquivalent: "")
        basicHeading.isEnabled = false
        insertMenu.addItem(basicHeading)
        for feature in MarkdownInsert.allCases {
            if feature == .footnote {
                insertMenu.addItem(makeItem("Image from File…", action: #selector(insertImageFromFile), key: ""))
                insertMenu.addItem(.separator())
                let extendedHeading = NSMenuItem(title: "Extended", action: nil, keyEquivalent: "")
                extendedHeading.isEnabled = false
                insertMenu.addItem(extendedHeading)
            }
            let shortcut = feature.shortcut
            let item = makeItem(feature.title, action: #selector(insertMarkdownAction(_:)), key: shortcut?.0 ?? "")
            item.tag = feature.rawValue
            if let shortcut { item.keyEquivalentModifierMask = shortcut.1 }
            insertMenu.addItem(item)
        }
        insertItem.submenu = insertMenu
        menu.addItem(insertItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        let preview = makeItem("Toggle Preview", action: #selector(togglePreview), key: "p")
        preview.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(preview)
        viewItem.submenu = viewMenu
        menu.addItem(viewItem)

        NSApp.mainMenu = menu
    }

    private func makeItem(_ title: String, action: Selector, key: String, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        return item
    }

    private func makeItem(_ title: String, action: Selector, key: String, target: NSResponder?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        return item
    }

    @objc private func openSettingsAction(_ sender: Any?) { openSettings() }
    @objc private func findNotes(_ sender: Any?) { openBrowser() }
    @objc private func openMarkdownFile(_ sender: Any?) {
        guard let root = model.rootURL else { openSettings(); return }
        let panel = NSOpenPanel()
        panel.title = "Open Markdown File"
        panel.directoryURL = root
        panel.allowedContentTypes = [.init(filenameExtension: "md")!]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openExistingNote(at: url)
    }
    @objc private func revealCurrentNote(_ sender: Any?) { currentNote?.revealInFinder() }
    @objc private func newGeneral(_ sender: Any?) {
        if model.rootURL == nil { openSettings() }
        else { model.createNote() }
    }
    @objc private func quit(_ sender: Any?) { NSApp.terminate(nil) }
    @objc private func deleteCurrentNote(_ sender: Any?) {
        guard let note = currentNote else { return }
        confirmDelete(note)
    }

    private var currentNote: NoteModel? {
        guard let window = NSApp.keyWindow else { return nil }
        return noteWindows.values.first(where: { $0.0 === window })?.1
    }
    @objc private func bold(_ sender: Any?) { currentNote?.wrapSelection(prefix: "**", suffix: "**") }
    @objc private func italic(_ sender: Any?) { currentNote?.wrapSelection(prefix: "*", suffix: "*") }
    @objc private func heading(_ sender: Any?) { currentNote?.insertPrefix("# ") }
    @objc private func dashedList(_ sender: Any?) { currentNote?.insertPrefix("- ") }
    @objc private func dottedList(_ sender: Any?) { currentNote?.insertPrefix("* ") }
    @objc private func numberedList(_ sender: Any?) { currentNote?.insertPrefix("1. ") }
    @objc private func toggleTaskAction(_ sender: Any?) { currentNote?.toggleTask() }
    @objc private func insertMarkdownAction(_ sender: NSMenuItem) {
        guard let feature = MarkdownInsert(rawValue: sender.tag), let note = currentNote else { return }
        note.requestMarkdownInsert(feature)
    }
    @objc private func insertImageFromFile(_ sender: Any?) { currentNote?.chooseImageFile() }
    @objc private func togglePreview(_ sender: Any?) { currentNote?.togglePreview() }

    private func openSettings() {
        model.refreshRecentNotes()
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 610), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "\(AppIdentity.name) Home"
        window.minSize = NSSize(width: 740, height: 470)
        window.contentView = NSHostingView(rootView: HomeView(model: model,
            openNote: { [weak self] url in self?.openExistingNote(at: url) },
            findNotes: { [weak self] in self?.openBrowser() }))
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        applyDockPolicy()
    }

    private func openBrowser() {
        guard model.rootURL != nil else { openSettings(); return }
        if let window = noteBrowserWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 500),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Open Note — \(AppIdentity.name)"
        window.minSize = NSSize(width: 440, height: 360)
        window.contentView = NSHostingView(rootView: NoteBrowserView(model: model) { [weak self] url in
            self?.openExistingNote(at: url)
        })
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        noteBrowserWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        applyDockPolicy()
    }

    private func openExistingNote(at url: URL) {
        guard let root = model.rootURL,
              NotePath.canonical(url).path.hasPrefix(NotePath.canonical(root).path + "/"),
              url.pathExtension.lowercased() == "md" else {
            showOpenError("Choose a Markdown note inside your QType folder.")
            return
        }
        if let window = noteWindows.values.first(where: { NotePath.canonical($0.1.fileURL) == NotePath.canonical(url) })?.0 {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        do {
            model.refreshFolders()
            open(try NoteModel(fileURL: NotePath.canonical(url),
                               rootURL: NotePath.canonical(root), folders: model.folders))
            model.message = nil
        } catch {
            showOpenError("Could not open this note: \(error.localizedDescription)")
        }
    }

    private func showOpenError(_ message: String) {
        model.message = message
        let alert = NSAlert()
        alert.messageText = "QType could not open the note"
        alert.informativeText = message
        alert.runModal()
    }

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        let url = URL(fileURLWithPath: filename)
        openExistingNote(at: url)
        return noteWindows.values.contains { NotePath.canonical($0.1.fileURL) == NotePath.canonical(url) }
    }

    private func open(_ note: NoteModel) {
        let shouldPin = activeAppFillsScreen()
        if !shouldPin && NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 440), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "\(note.title).md — \(AppIdentity.name)"
        window.animationBehavior = .none
        window.collectionBehavior = [.managed]
        window.isFloatingPanel = false
        window.level = .normal
        window.hidesOnDeactivate = false
        window.minSize = NSSize(width: 390, height: 280)
        window.contentView = NSHostingView(rootView: NoteView(note: note, model: model, onDelete: { [weak self, weak note] in
            guard let note else { return }
            self?.confirmDelete(note)
        }, onTogglePin: { [weak self, weak note] in
            guard let note else { return }
            self?.togglePin(note)
        }, onOpenNote: { [weak self] in
            self?.openBrowser()
        }))
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        noteWindows[note.id] = (window, note)
        note.onSaveFailure = { [weak self, weak note] in
            guard let note else { return }
            self?.presentSaveFailure(for: note)
        }
        note.onFileURLChange = { [weak window] url in
            window?.title = "\(url.lastPathComponent) — \(AppIdentity.name)"
        }
        if shouldPin { togglePin(note) }
        else { window.makeKeyAndOrderFront(nil) }
        applyDockPolicy()
        NSApp.activate(ignoringOtherApps: true)
        let activeWindow = noteWindows[note.id]?.0
        note.isActive = activeWindow?.isKeyWindow == true
        DispatchQueue.main.async { [weak activeWindow, weak note] in
            if let editor = note?.editor { activeWindow?.makeFirstResponder(editor) }
        }
    }

    private func togglePin(_ note: NoteModel) {
        guard let window = noteWindows[note.id]?.0 else { return }
        if note.isPinned {
            note.isPinned = false
            (window as? NSPanel)?.isFloatingPanel = false
            window.level = .normal
            window.collectionBehavior = [.managed]
            window.titleVisibility = .visible
            if let metrics = normalWindowMetrics.removeValue(forKey: note.id) {
                window.maxSize = metrics.maxSize
                window.minSize = NSSize(width: 390, height: 280)
                let frame = window.frame
                window.setFrame(NSRect(x: frame.minX, y: frame.maxY - metrics.size.height, width: metrics.size.width, height: metrics.size.height), display: true)
            }
            applyDockPolicy()
            if focusedPinnedNoteID == note.id { focusedPinnedNoteID = nil }
            stopWatchingOutsideClicksIfNeeded()
            focusNoteAfterPinChange(window, note: note)
        } else {
            normalWindowMetrics[note.id] = WindowMetrics(size: window.frame.size, maxSize: window.maxSize)
            note.isPinned = true
            (window as? NSPanel)?.isFloatingPanel = true
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary]
            window.titleVisibility = .hidden
            window.hidesOnDeactivate = false
            applyDockPolicy()
            window.orderFrontRegardless()
            constrainPinnedWindow(window, preferredSize: NSSize(width: 340, height: 300))
            focusedPinnedNoteID = note.id
            watchOutsideClicks()
            focusNoteAfterPinChange(window, note: note)
        }
    }

    private func focusNoteAfterPinChange(_ window: NSWindow, note: NoteModel) {
        if !window.isKeyWindow || !NSApp.isActive { focusNote(window, note: note) }
        else if !note.isPreview, let editor = note.editor { window.makeFirstResponder(editor) }
        DispatchQueue.main.async { [weak self, weak window, weak note] in
            guard let self, let window, let note, self.noteWindows[note.id]?.0 === window,
                  !window.isKeyWindow || !NSApp.isActive else { return }
            self.focusNote(window, note: note)
        }
    }

    private func focusNote(_ window: NSWindow, note: NoteModel) {
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
        if window.isVisible { window.makeKey() }
        else { window.makeKeyAndOrderFront(nil) }
        if !note.isPreview, let editor = note.editor { window.makeFirstResponder(editor) }
    }

    private func constrainPinnedWindow(_ window: NSWindow, preferredSize: NSSize? = nil) {
        guard let screen = window.screen ?? NSScreen.main else { return }
        let maximum = NSSize(width: floor(screen.visibleFrame.width / 2), height: floor(screen.visibleFrame.height / 2))
        window.minSize = NSSize(width: min(300, maximum.width), height: min(220, maximum.height))
        window.maxSize = maximum
        let size = preferredSize ?? window.frame.size
        let width = min(max(size.width, window.minSize.width), maximum.width)
        let height = min(max(size.height, window.minSize.height), maximum.height)
        if window.frame.size != NSSize(width: width, height: height) {
            let frame = window.frame
            window.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: width, height: height), display: true)
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        updateActiveNote(notification, active: true)
        guard let window = notification.object as? NSWindow else { return }
        if let note = noteWindows.values.first(where: { $0.0 === window })?.1, note.isPinned {
            if focusedPinnedNoteID != note.id { clearPinnedFocus() }
            focusedPinnedNoteID = note.id
        } else {
            clearPinnedFocus()
        }
    }
    func windowDidResignKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if let note = noteWindows.values.first(where: { $0.0 === window })?.1,
           note.isPinned, focusedPinnedNoteID == note.id { return }
        updateActiveNote(notification, active: false)
    }
    func windowDidChangeScreen(_ notification: Notification) { updatePinnedLimit(notification) }
    func windowDidMove(_ notification: Notification) { updatePinnedLimit(notification) }

    private func updateActiveNote(_ notification: Notification, active: Bool) {
        guard let window = notification.object as? NSWindow else { return }
        noteWindows.values.first(where: { $0.0 === window })?.1.isActive = active
    }

    private func updatePinnedLimit(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let note = noteWindows.values.first(where: { $0.0 === window })?.1,
              note.isPinned else { return }
        constrainPinnedWindow(window)
    }

    private func confirmDelete(_ note: NoteModel) {
        guard let window = noteWindows[note.id]?.0 else { return }
        let alert = NSAlert()
        alert.messageText = "Move \(note.title).md to Trash?"
        alert.informativeText = "You can restore this note from Trash."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak window, weak note] response in
            guard response == .alertFirstButtonReturn, let note else { return }
            if note.moveToTrash() { window?.close() }
        }
    }

    private func presentSaveFailure(for note: NoteModel) {
        guard let window = noteWindows[note.id]?.0,
              presentedSaveAlerts.insert(note.id).inserted else { return }
        let missing = note.saveFailureIsMissingFile
        let canReload = note.canReloadFromDisk
        let alert = NSAlert()
        if missing { alert.messageText = "This note moved or disappeared" }
        else if case .changed? = note.saveFailureKind { alert.messageText = "This note changed outside QType" }
        else { alert.messageText = "QType could not save this note" }
        alert.informativeText = (note.error ?? "QType could not save this note.") + " Your edits remain open."
        alert.alertStyle = .warning
        if missing { alert.addButton(withTitle: "Locate Moved File…") }
        else if canReload { alert.addButton(withTitle: "Reload Disk Version") }
        alert.addButton(withTitle: "Save Separate Copy")
        alert.addButton(withTitle: "Keep Editing")
        alert.beginSheetModal(for: window) { [weak self, weak note] response in
            guard let self, let note else { return }
            self.presentedSaveAlerts.remove(note.id)
            if missing && response == .alertFirstButtonReturn {
                self.locateMovedFile(for: note, in: window)
            } else if canReload && response == .alertFirstButtonReturn {
                if note.hasUnsavedText {
                    let confirmation = NSAlert()
                    confirmation.messageText = "Discard your unsaved QType text?"
                    confirmation.informativeText = "Reload uses the disk version. Save a separate copy first to keep your QType text."
                    confirmation.alertStyle = .warning
                    confirmation.addButton(withTitle: "Keep Editing")
                    confirmation.addButton(withTitle: "Discard and Reload")
                    confirmation.beginSheetModal(for: window) { result in
                        if result == .alertSecondButtonReturn { note.reloadFromDisk(discardUnsavedText: true) }
                    }
                } else {
                    note.reloadFromDisk()
                }
            } else if response == (missing || canReload ? .alertSecondButtonReturn : .alertFirstButtonReturn) {
                note.saveSeparateCopy()
            }
        }
    }

    private func locateMovedFile(for note: NoteModel, in window: NSWindow) {
        let panel = NSOpenPanel()
        panel.message = "Choose the moved Markdown note inside your QType folder."
        panel.directoryURL = note.rootURL
        panel.allowedContentTypes = [.init(filenameExtension: "md")!]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            note.locateMovedFile(at: url)
            self.model.refreshFolders()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let note = noteWindows.values.first(where: { $0.0 === sender })?.1 else { return true }
        return note.save()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if settingsWindow === window { settingsWindow = nil; model.cancelRecording() }
        if noteBrowserWindow === window { noteBrowserWindow = nil }
        if let entry = noteWindows.first(where: { $0.value.0 === window }) {
            noteWindows.removeValue(forKey: entry.key)
            normalWindowMetrics.removeValue(forKey: entry.key)
            if focusedPinnedNoteID == entry.key { focusedPinnedNoteID = nil }
            stopWatchingOutsideClicksIfNeeded()
            applyDockPolicy()
        }
        applyDockPolicy()
    }
}
