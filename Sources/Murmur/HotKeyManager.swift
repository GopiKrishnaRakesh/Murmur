import AppKit
import Carbon.HIToolbox

/// Registers a single system-wide toggle hotkey using the Carbon Hot Key API,
/// which works even when the app has no key window (menu-bar / accessory app).
final class HotKeyManager {

    var onHotKey: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private let signature: OSType = 0x4D524D52 // 'MRMR'
    private let id: UInt32 = 1

    init() {
        installHandler()
    }

    deinit {
        unregister()
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    /// (Re)register the toggle hotkey from current Settings.
    func register() {
        unregister()

        let hotKeyID = EventHotKeyID(signature: signature, id: id)
        let status = RegisterEventHotKey(
            Settings.shared.hotKeyCode,
            Settings.shared.hotKeyModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status != noErr {
            NSLog("Murmur: failed to register hotkey (status \(status))")
        }
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, event, userData) -> OSStatus in
                guard let userData, let event else { return noErr }
                var hkID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                guard err == noErr else { return err }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                if hkID.id == manager.id {
                    DispatchQueue.main.async { manager.onHotKey?() }
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandler
        )
    }

    /// Human-readable label for the current hotkey, e.g. "⌃⌥D".
    static func currentLabel() -> String {
        let mods = Settings.shared.hotKeyModifiers
        var s = ""
        if mods & UInt32(controlKey) != 0 { s += "⌃" }
        if mods & UInt32(optionKey) != 0 { s += "⌥" }
        if mods & UInt32(shiftKey) != 0 { s += "⇧" }
        if mods & UInt32(cmdKey) != 0 { s += "⌘" }
        s += keyName(for: Settings.shared.hotKeyCode)
        return s
    }

    private static func keyName(for code: UInt32) -> String {
        let map: [Int: String] = [
            kVK_ANSI_D: "D", kVK_ANSI_S: "S", kVK_ANSI_V: "V", kVK_ANSI_M: "M",
            kVK_Space: "Space", kVK_ANSI_R: "R", kVK_ANSI_T: "T", kVK_ANSI_G: "G"
        ]
        return map[Int(code)] ?? "Key"
    }
}
