import AppKit
import Carbon
import Foundation

@MainActor
final class ShortcutManager {
    private weak var model: AppModel?
    private var handler: EventHandlerRef?
    private var hotKeys: [EventHotKeyRef] = []
    private var ids: [UInt32: UUID] = [:]

    init(model: AppModel) {
        self.model = model
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var keyID = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &keyID)
            guard result == noErr else { return result }
            let manager = Unmanaged<ShortcutManager>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor in manager.handle(keyID.id) }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func registerAll() {
        for hotKey in hotKeys { UnregisterEventHotKey(hotKey) }
        hotKeys.removeAll()
        ids.removeAll()
        guard let model else { return }
        var statuses: [UUID: String] = [:]
        var claimed: Set<String> = []
        let appShortcuts = Set(MarkdownInsert.allCases.compactMap(\.shortcutLabel))
            .union(["⌘N", "⌘Q", "⌘W", "⌘Z", "⇧⌘Z", "⌘X", "⌘C", "⌘V", "⌘A", "⌘F", "⌥⌘F", "⌘,", "⇧⌘P"])
        for (index, rule) in model.rules.enumerated() {
            if rule.paused { statuses[rule.id] = "Paused"; continue }
            if let recordingID = model.recordingRuleID {
                statuses[rule.id] = recordingID == rule.id ? "Recording" : "Paused while recording"
                continue
            }
            if !rule.isComplete { statuses[rule.id] = "Unavailable: record a shortcut"; continue }
            if model.rootURL == nil || !model.folders.contains(rule.folder) {
                statuses[rule.id] = "Unavailable: choose an existing folder"
                continue
            }
            if appShortcuts.contains(rule.label) {
                statuses[rule.id] = "Unavailable: QType uses this shortcut in its menus"
                continue
            }
            let key = "\(rule.keyCode)-\(rule.modifiers)"
            if claimed.contains(key) {
                statuses[rule.id] = "Unavailable: another QType rule uses this shortcut"
                continue
            }
            claimed.insert(key)
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x51545950, id: UInt32(index + 1))
            let result = RegisterEventHotKey(rule.keyCode, rule.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if result == noErr, let ref {
                hotKeys.append(ref)
                ids[id.id] = rule.id
                statuses[rule.id] = "Active"
            } else {
                statuses[rule.id] = "Unavailable: macOS could not register this key (code \(result)). It may be reserved or in use."
            }
        }
        model.statusByRule = statuses
    }

    private func handle(_ id: UInt32) {
        guard let ruleID = ids[id] else { return }
        model?.shortcutPressed(ruleID)
    }

    func releaseAll() {
        for hotKey in hotKeys { UnregisterEventHotKey(hotKey) }
        hotKeys.removeAll()
        ids.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}
