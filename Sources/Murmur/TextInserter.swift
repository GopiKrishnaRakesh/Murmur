import AppKit
import Carbon.HIToolbox

/// Inserts text into the currently focused application, as if the user typed it.
/// Requires Accessibility permission (to synthesize keyboard events).
enum TextInserter {

    /// Whether we're allowed to post synthetic events into other apps.
    static var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    /// Prompt the user to grant Accessibility permission (opens System Settings).
    static func promptForAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func insert(_ text: String, mode: InsertMode) {
        guard !text.isEmpty else { return }
        switch mode {
        case .paste: pasteViaClipboard(text)
        case .type: typeByKeystroke(text)
        }
    }

    /// Type a string as unicode keystrokes (no clipboard). Used for live dictation.
    static func typeString(_ text: String) {
        guard !text.isEmpty else { return }
        typeByKeystroke(text)
    }

    /// Send `count` backspaces to delete already-typed characters (live correction).
    static func deleteBackward(_ count: Int) {
        guard count > 0, let source = CGEventSource(stateID: .combinedSessionState) else { return }
        let key = CGKeyCode(kVK_Delete)
        for _ in 0..<count {
            CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)?.post(tap: .cghidEventTap)
            CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)?.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Paste strategy

    /// Bumped on every paste so a stale delayed-restore (below) can detect it's
    /// been superseded by a newer paste and skip clobbering that newer paste's
    /// clipboard content. Without this, two pastes within the 0.35s restore
    /// window race: the first paste's restore fires after the second paste's
    /// content was set, silently reverting the clipboard to the wrong thing.
    private static var pasteGeneration = 0

    private static func pasteViaClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general

        // Preserve whatever the user had on the clipboard.
        let saved = pasteboard.pasteboardItems?.compactMap { item -> (NSPasteboard.PasteboardType, Data)? in
            guard let type = item.types.first, let data = item.data(forType: type) else { return nil }
            return (type, data)
        }

        pasteGeneration += 1
        let myGeneration = pasteGeneration

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        postCommandV()

        // Restore the previous clipboard shortly after the paste lands — but
        // only if no newer paste has happened in the meantime.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard myGeneration == pasteGeneration else { return }
            pasteboard.clearContents()
            if let saved, !saved.isEmpty {
                for (type, data) in saved {
                    pasteboard.setData(data, forType: type)
                }
            }
        }
    }

    private static func postCommandV() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        let vKey = CGKeyCode(kVK_ANSI_V)

        let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        up?.flags = .maskCommand

        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    // MARK: - Type strategy

    private static func typeByKeystroke(_ text: String) {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        for scalarChunk in text.unicodeScalars.chunked(into: 20) {
            let utf16: [UniChar] = String(String.UnicodeScalarView(scalarChunk)).utf16.map { $0 }
            let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
            down?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            down?.post(tap: .cghidEventTap)

            let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
            up?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            up?.post(tap: .cghidEventTap)
        }
    }
}

private extension Array where Element == Unicode.Scalar {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

private extension String.UnicodeScalarView {
    func chunked(into size: Int) -> [[Unicode.Scalar]] {
        Array(self).chunked(into: size)
    }
}
