import AppKit
import CoreGraphics
import SwiftUI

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
    private var noteWindows: [UUID: (NSWindow, NoteModel)] = [:]
    private var normalWindows: [UUID: NSPanel] = [:]
    private var pinnedWindows: [UUID: NSPanel] = [:]
    private var normalWindowMetrics: [UUID: WindowMetrics] = [:]
    private var focusedPinnedNoteID: UUID?
    private var outsideClickMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private var appObserver: NSObjectProtocol?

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
        appObserver = workspaceNotifications.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.restorePinnedFocusAfterWindowChange() }
        }
        if model.rootURL == nil { openSettings() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.refreshFolders()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        if let appObserver { NSWorkspace.shared.notificationCenter.removeObserver(appObserver) }
        for (_, (_, note)) in noteWindows { note.save() }
        model.cancelRecording()
        shortcutManager?.releaseAll()
    }

    private func applyDockPolicy() {
        let hasPinnedNote = noteWindows.values.contains { $0.1.isPinned }
        let policy: NSApplication.ActivationPolicy = !hasPinnedNote && (model.showDockIcon || !noteWindows.isEmpty) ? .regular : .accessory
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

    private func restorePinnedFocusAfterWindowChange() {
        guard let noteID = focusedPinnedNoteID else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.focusedPinnedNoteID == noteID,
                  let (window, note) = self.noteWindows[noteID], note.isPinned else { return }
            if !window.isKeyWindow || !NSApp.isActive { self.focusNote(window, note: note) }
        }
    }

    private func reattachPinnedWindows() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            for (window, note) in self.noteWindows.values where note.isPinned {
                window.orderOut(nil)
                window.orderFrontRegardless()
            }
            self.restorePinnedFocusAfterWindowChange()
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

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: "QType")
        item.button?.toolTip = "QType"
        let menu = NSMenu()
        menu.addItem(makeItem("New Note in General", action: #selector(newGeneral), key: ""))
        menu.addItem(.separator())
        menu.addItem(makeItem("Settings and Shortcuts…", action: #selector(openSettingsAction), key: ""))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit QType", action: #selector(quit), key: ""))
        item.menu = menu
        statusItem = item
    }

    private func installMainMenu() {
        let menu = NSMenu(title: "Main")
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "QType")
        appMenu.addItem(makeItem("Settings…", action: #selector(openSettingsAction), key: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(makeItem("Quit QType", action: #selector(quit), key: "q"))
        appMenuItem.submenu = appMenu
        menu.addItem(appMenuItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(makeItem("New Note in General", action: #selector(newGeneral), key: "n"))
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
        formatItem.submenu = formatMenu
        menu.addItem(formatItem)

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
    @objc private func togglePreview(_ sender: Any?) { currentNote?.isPreview.toggle() }

    private func openSettings() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 520), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "QType Settings"
        window.minSize = NSSize(width: 520, height: 390)
        window.contentView = NSHostingView(rootView: SettingsView(model: model))
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func open(_ note: NoteModel) {
        let shouldPin = activeAppFillsScreen()
        if !shouldPin && NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 440), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "\(note.title).md — QType"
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
        }))
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        let pinned = NSPanel(contentRect: window.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        pinned.title = window.title
        pinned.animationBehavior = .none
        pinned.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .fullScreenDisallowsTiling, .stationary]
        pinned.isFloatingPanel = true
        pinned.hidesOnDeactivate = false
        pinned.level = .floating
        pinned.titleVisibility = .hidden
        pinned.isReleasedWhenClosed = false
        pinned.delegate = self
        normalWindows[note.id] = window
        pinnedWindows[note.id] = pinned
        noteWindows[note.id] = (window, note)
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
        guard let window = noteWindows[note.id]?.0,
              let normal = normalWindows[note.id],
              let pinned = pinnedWindows[note.id],
              let content = window.contentView else { return }
        if note.isPinned {
            note.isPinned = false
            applyDockPolicy()
            if let metrics = normalWindowMetrics.removeValue(forKey: note.id) {
                normal.maxSize = metrics.maxSize
                normal.minSize = NSSize(width: 390, height: 280)
                let frame = window.frame
                normal.setFrame(NSRect(x: frame.minX, y: frame.maxY - metrics.size.height, width: metrics.size.width, height: metrics.size.height), display: false)
            }
            pinned.contentView = NSView()
            normal.contentView = content
            noteWindows[note.id] = (normal, note)
            normal.makeKeyAndOrderFront(nil)
            pinned.orderOut(nil)
            if focusedPinnedNoteID == note.id { focusedPinnedNoteID = nil }
            stopWatchingOutsideClicksIfNeeded()
            focusNoteAfterPinChange(normal, note: note)
        } else {
            normalWindowMetrics[note.id] = WindowMetrics(size: window.frame.size, maxSize: window.maxSize)
            note.isPinned = true
            applyDockPolicy()
            pinned.setFrame(window.frame, display: false)
            normal.contentView = NSView()
            pinned.contentView = content
            noteWindows[note.id] = (pinned, note)
            constrainPinnedWindow(pinned)
            pinned.makeKeyAndOrderFront(nil)
            normal.orderOut(nil)
            focusedPinnedNoteID = note.id
            watchOutsideClicks()
            focusNoteAfterPinChange(pinned, note: note)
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

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if settingsWindow === window { settingsWindow = nil; model.cancelRecording() }
        if let entry = noteWindows.first(where: { $0.value.0 === window }) {
            entry.value.1.save()
            noteWindows.removeValue(forKey: entry.key)
            if let normal = normalWindows.removeValue(forKey: entry.key), normal !== window {
                normal.delegate = nil
                normal.close()
            }
            if let pinned = pinnedWindows.removeValue(forKey: entry.key), pinned !== window {
                pinned.delegate = nil
                pinned.close()
            }
            normalWindowMetrics.removeValue(forKey: entry.key)
            if focusedPinnedNoteID == entry.key { focusedPinnedNoteID = nil }
            stopWatchingOutsideClicksIfNeeded()
            applyDockPolicy()
        }
    }
}
