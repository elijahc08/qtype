import AppKit
import Carbon
import Foundation

@MainActor
final class ShortcutManager {
    private weak var model: AppModel?
    private var handler: EventHandlerRef?
    private var hotKeys: [EventHotKeyRef] = []
    private var ids: [UInt32: UUID] = [:]

    private struct KeyCombination: Hashable {
        let code: UInt32
        let modifiers: UInt32
    }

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
        let appShortcuts = builtInShortcuts()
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
            if appShortcuts.contains(KeyCombination(code: rule.keyCode, modifiers: rule.modifiers)) {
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

    private func builtInShortcuts() -> Set<KeyCombination> {
        var commands = MarkdownInsert.allCases.compactMap(\.shortcut)
        commands += [
            ("n", [.command]), ("o", [.command]), ("q", [.command]), ("w", [.command]),
            ("z", [.command]), ("z", [.command, .shift]), ("x", [.command]),
            ("c", [.command]), ("v", [.command]), ("a", [.command]),
            ("f", [.command]), ("f", [.command, .option]), (",", [.command]),
            ("p", [.command, .shift]), ("l", [.command, .shift])
        ]
        return Set(commands.compactMap { key, flags in
            guard let code = keyCode(for: key) else { return nil }
            var modifiers: UInt32 = 0
            if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
            if flags.contains(.option) { modifiers |= UInt32(optionKey) }
            if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
            if flags.contains(.control) { modifiers |= UInt32(controlKey) }
            return KeyCombination(code: code, modifiers: modifiers)
        })
    }

    private func keyCode(for character: String) -> UInt32? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        for code in UInt16(0)...UInt16(127) {
            var deadKey: UInt32 = 0
            var length = 0
            var output = [UniChar](repeating: 0, count: 8)
            let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), 0,
                                        UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                                        &deadKey, output.count, &length, &output)
            if status == noErr && String(utf16CodeUnits: output, count: length).lowercased() == character.lowercased() {
                return UInt32(code)
            }
        }
        return nil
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
