import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts through the Carbon hot key API. Unlike a global key monitor, this needs no
/// Accessibility or Input Monitoring permission. A registered combination is taken from every app,
/// so only the deliberate ⌃⌥ shortcuts are registered here; line keys use `LineKey` instead.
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
    /// ⌘⌫, as in Finder. A bare Delete would trash whatever is under the pointer when nothing is
    /// selected, which is easy to do by accident after clicking somewhere else on the line.
    static let trash = KeyCombination(keyCode: kVK_Delete, modifiers: [.command], key: "⌫")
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

    /// The modifiers that distinguish shortcuts; Caps Lock, Fn, and keypad flags are ignored.
    static let significantModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    func matches(keyCode: Int, modifiers: NSEvent.ModifierFlags) -> Bool {
        let significant = Self.significantModifiers
        return keyCode == self.keyCode
            && modifiers.intersection(significant) == self.modifiers.intersection(significant)
    }
}

/// The two shortcuts that work from any app, registered through `HotKeyCenter`.
enum GlobalShortcut: CaseIterable, Sendable {
    case toggleLine, search

    var combination: KeyCombination {
        switch self {
        case .toggleLine: return .toggleLine
        case .search: return .search
        }
    }
}

/// Which global shortcuts could not be registered because another app already uses them, so
/// Settings and the menu can say so instead of advertising a shortcut that does nothing.
@MainActor
final class ShortcutStatus: ObservableObject {
    @Published var unavailable: [GlobalShortcut] = []

    var message: String? { Self.message(for: unavailable) }

    nonisolated static func message(for unavailable: [GlobalShortcut]) -> String? {
        let names = unavailable.map(\.combination.symbols).joined(separator: " and ")
        switch unavailable.count {
        case 0: return nil
        case 1:
            return "\(names) is already used by another app, so it doesn’t work in Kodi. "
                + "Quit that app or change its shortcut, then choose Try again."
        default:
            return "\(names) are already used by other apps, so they don’t work in Kodi. "
                + "Quit those apps or change their shortcuts, then choose Try again."
        }
    }
}

/// Keys that act on the line. They are handled only for key events delivered to Kodi's own panel,
/// which happens after a click on the line or ⌃⌥F, so keys typed in other apps are never taken.
enum LineKey: CaseIterable, Sendable {
    case quickLook, trash, copy, undo, selectAll, escape

    var combination: KeyCombination {
        switch self {
        case .quickLook: return .quickLook
        case .trash: return .trash
        case .copy: return .copy
        case .undo: return .undo
        case .selectAll: return .selectAll
        case .escape: return .escape
        }
    }

    static func matching(keyCode: Int, modifiers: NSEvent.ModifierFlags) -> LineKey? {
        allCases.first { $0.combination.matches(keyCode: keyCode, modifiers: modifiers) }
    }
}
