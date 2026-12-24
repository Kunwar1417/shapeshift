import AppKit
import Carbon.HIToolbox

/// A system-wide keyboard shortcut via Carbon `RegisterEventHotKey`.
/// Needs no Accessibility permission. Reports both press and release, so the wheel can work
/// as a hold-and-release pie menu.
final class HotKey {
    struct Combo: Equatable, Codable {
        var keyCode: UInt32
        var modifiers: UInt32 // Carbon flags: cmdKey, optionKey, controlKey, shiftKey
        var keyName: String

        static let `default` = Combo(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), keyName: "Space")

        var display: String {
            var s = ""
            if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
            if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
            if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
            if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
            return s + keyName
        }
    }

    var onPress: () -> Void = {}
    var onRelease: () -> Void = {}

    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static var current: HotKey?
    private static let signature: OSType = 0x4357_4C48 // "CWLH"

    init() {
        HotKey.current = self
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback, specs.count, &specs, nil, &handler)
    }

    /// Registers the combo, replacing any previous one. Returns false if another app already owns it.
    @discardableResult
    func register(_ combo: Combo) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        return status == noErr
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    fileprivate static func dispatch(_ kind: UInt32) {
        guard let hotKey = current else { return }
        if kind == UInt32(kEventHotKeyPressed) { hotKey.onPress() } else { hotKey.onRelease() }
    }

    /// Converts AppKit modifier flags to Carbon's.
    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    /// Human-readable name for a key code.
    static func keyName(for event: NSEvent) -> String {
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "⎋",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let name = special[Int(event.keyCode)] { return name }
        return (event.charactersIgnoringModifiers ?? "?").uppercased()
    }
}

/// Carbon calls this on the main thread.
private nonisolated func hotKeyCallback(_: EventHandlerCallRef?, _ event: EventRef?, _: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    let kind = GetEventKind(event)
    MainActor.assumeIsolated { HotKey.dispatch(kind) }
    return noErr
}
