import Foundation
import Carbon.HIToolbox

/// How aggressively to clean up the raw transcript.
enum CleanupLevel: Int, CaseIterable {
    case off = 0        // insert raw transcript
    case light = 1      // remove "um/uh/er" and stutters only
    case standard = 2   // + collapse repeated words, tidy pauses
    case aggressive = 3 // + discourse fillers ("like", "you know", "basically"...)

    var label: String {
        switch self {
        case .off: return "Off (raw)"
        case .light: return "Light"
        case .standard: return "Standard"
        case .aggressive: return "Aggressive"
        }
    }
}

/// How cleaned text is delivered to the focused app.
enum InsertMode: Int, CaseIterable {
    case paste = 0   // set clipboard + synthesize ⌘V (fast, works nearly everywhere)
    case type = 1    // synthesize each character as a keystroke (slower, no clipboard touch)

    var label: String {
        switch self {
        case .paste: return "Paste (⌘V)"
        case .type: return "Type keystrokes"
        }
    }
}

/// Persistent user preferences, backed by UserDefaults.
final class Settings {
    /// Under `-uitesting`, isolate preferences to a dedicated, freshly-cleared
    /// UserDefaults suite so automated UI tests never read or persist into the
    /// real app's settings.
    static let shared: Settings = {
        if ProcessInfo.processInfo.arguments.contains("-uitesting") {
            let suiteName = "com.murmur.uitesting"
            let d = UserDefaults(suiteName: suiteName) ?? .standard
            d.removePersistentDomain(forName: suiteName)
            return Settings(defaults: d)
        }
        return Settings()
    }()

    private let defaults: UserDefaults

    private enum Key {
        static let cleanup = "cleanupLevel"
        static let insertMode = "insertMode"
        static let autoCapitalize = "autoCapitalize"
        static let autoPunctuate = "autoPunctuate"
        static let hotKeyCode = "hotKeyCode"
        static let hotKeyModifiers = "hotKeyModifiers"
        static let onDeviceOnly = "onDeviceOnly"
        static let showHUD = "showHUD"
        static let backend = "backend"
        static let whisperModel = "whisperModel"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let ramblingReduction = "ramblingReduction"
    }

    /// `defaults` is injectable so tests can use an isolated UserDefaults suite
    /// instead of polluting (or being polluted by) the real app's preferences.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.cleanup: CleanupLevel.standard.rawValue,
            Key.insertMode: InsertMode.paste.rawValue,
            Key.autoCapitalize: true,
            Key.autoPunctuate: true,
            Key.hotKeyCode: kVK_ANSI_D,
            Key.hotKeyModifiers: Int(controlKey | optionKey),
            Key.onDeviceOnly: true,
            Key.showHUD: true,
            Key.backend: Backend.whisper.rawValue,
            Key.whisperModel: WhisperModel.base.rawValue,
            Key.hasCompletedOnboarding: false,
            Key.ramblingReduction: 50
        ])
    }

    var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: Key.hasCompletedOnboarding) }
        set { defaults.set(newValue, forKey: Key.hasCompletedOnboarding) }
    }

    /// 0–100; higher collapses more repetition/rambling. Currently informs the
    /// FillerFilter's repeat-collapsing aggressiveness.
    var ramblingReduction: Int {
        get { defaults.integer(forKey: Key.ramblingReduction) }
        set { defaults.set(newValue, forKey: Key.ramblingReduction) }
    }

    var backend: Backend {
        get { Backend(rawValue: defaults.integer(forKey: Key.backend)) ?? .whisper }
        set { defaults.set(newValue.rawValue, forKey: Key.backend) }
    }

    var whisperModel: WhisperModel {
        get { WhisperModel(rawValue: defaults.string(forKey: Key.whisperModel) ?? "") ?? .base }
        set { defaults.set(newValue.rawValue, forKey: Key.whisperModel) }
    }

    var cleanupLevel: CleanupLevel {
        get { CleanupLevel(rawValue: defaults.integer(forKey: Key.cleanup)) ?? .standard }
        set { defaults.set(newValue.rawValue, forKey: Key.cleanup) }
    }

    var insertMode: InsertMode {
        get { InsertMode(rawValue: defaults.integer(forKey: Key.insertMode)) ?? .paste }
        set { defaults.set(newValue.rawValue, forKey: Key.insertMode) }
    }

    var autoCapitalize: Bool {
        get { defaults.bool(forKey: Key.autoCapitalize) }
        set { defaults.set(newValue, forKey: Key.autoCapitalize) }
    }

    var autoPunctuate: Bool {
        get { defaults.bool(forKey: Key.autoPunctuate) }
        set { defaults.set(newValue, forKey: Key.autoPunctuate) }
    }

    var onDeviceOnly: Bool {
        get { defaults.bool(forKey: Key.onDeviceOnly) }
        set { defaults.set(newValue, forKey: Key.onDeviceOnly) }
    }

    var showHUD: Bool {
        get { defaults.bool(forKey: Key.showHUD) }
        set { defaults.set(newValue, forKey: Key.showHUD) }
    }

    /// Global toggle hotkey.
    var hotKeyCode: UInt32 {
        get { UInt32(defaults.integer(forKey: Key.hotKeyCode)) }
        set { defaults.set(Int(newValue), forKey: Key.hotKeyCode) }
    }

    var hotKeyModifiers: UInt32 {
        get { UInt32(defaults.integer(forKey: Key.hotKeyModifiers)) }
        set { defaults.set(Int(newValue), forKey: Key.hotKeyModifiers) }
    }
}
