import AppKit
import Carbon.HIToolbox

/// Keyboard shortcuts through the Carbon hot key API. Unlike a global key monitor, this needs no
/// Accessibility or Input Monitoring permission. Kodi registers its line shortcuts (Space, Delete,
/// ⌘Z, ⌘C, Escape) only while the pointer is on the line, so typing elsewhere is never taken.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()
    private var references: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: () -> Void] = [:]
    private var nextIdentifier: UInt32 = 1
    private var handlerInstalled = false
    /// "KODI"
    private static let signature: OSType = 0x4B4F_4449

    /// Returns an identifier for `unregister`, or nil when the combination is taken by another app.
    func register(keyCode: Int, modifiers: NSEvent.ModifierFlags, action: @escaping () -> Void) -> UInt32? {
        installHandler()
        guard handlerInstalled else { return nil }
        let identifier = nextIdentifier
        nextIdentifier &+= 1
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode), Self.carbonModifiers(modifiers),
            EventHotKeyID(signature: Self.signature, id: identifier), GetApplicationEventTarget(), 0,
            &reference)
        guard status == noErr, let reference else { return nil }
        references[identifier] = reference
        actions[identifier] = action
        return identifier
    }

    func unregister(_ identifier: UInt32) {
        if let reference = references.removeValue(forKey: identifier) {
            UnregisterEventHotKey(reference)
        }
        actions[identifier] = nil
    }

    func unregisterAll() {
        for identifier in Array(references.keys) { unregister(identifier) }
    }

    fileprivate func fire(_ identifier: UInt32) {
        actions[identifier]?()
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        var specification = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                var pressed = EventHotKeyID()
                let result = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                guard result == noErr else { return result }
                let identifier = pressed.id
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { HotKeyCenter.shared.fire(identifier) }
                }
                return noErr
            }, 1, &specification, nil, nil)
        handlerInstalled = status == noErr
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }
}

/// A key and its modifiers, with the symbols macOS shows in menus.
struct KeyCombination: Equatable, Sendable {
    let keyCode: Int
    let modifiers: NSEvent.ModifierFlags
    let key: String

    static let toggleLine = KeyCombination(keyCode: kVK_ANSI_K, modifiers: [.control, .option], key: "k")
    static let search = KeyCombination(keyCode: kVK_ANSI_F, modifiers: [.control, .option], key: "f")
    static let quickLook = KeyCombination(keyCode: kVK_Space, modifiers: [], key: " ")
    static let trash = KeyCombination(keyCode: kVK_Delete, modifiers: [], key: "\u{8}")
    static let undo = KeyCombination(keyCode: kVK_ANSI_Z, modifiers: [.command], key: "z")
    static let copy = KeyCombination(keyCode: kVK_ANSI_C, modifiers: [.command], key: "c")
    static let selectAll = KeyCombination(keyCode: kVK_ANSI_A, modifiers: [.command], key: "a")
    static let escape = KeyCombination(keyCode: kVK_Escape, modifiers: [], key: "\u{1b}")

    var symbols: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + key.uppercased()
    }
}
