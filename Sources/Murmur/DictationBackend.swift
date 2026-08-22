import Foundation

/// Which transcription engine powers dictation.
enum Backend: Int, CaseIterable {
    case appleSpeech = 0   // Apple Speech framework (instant, no download)
    case whisper = 1       // WhisperKit / Core ML (higher accuracy, on Neural Engine)

    var label: String {
        switch self {
        case .appleSpeech: return "Apple Speech (fast)"
        case .whisper: return "Whisper (accurate)"
        }
    }
}

/// Whisper model variants, trading size/speed for accuracy.
enum WhisperModel: String, CaseIterable {
    case tiny = "openai_whisper-tiny.en"
    case base = "openai_whisper-base.en"
    case small = "openai_whisper-small.en"

    var label: String {
        switch self {
        case .tiny: return "Tiny (fastest, ~75 MB)"
        case .base: return "Base (balanced, ~145 MB)"
        case .small: return "Small (most accurate, ~470 MB)"
        }
    }
}

/// Callbacks a dictation engine sends back to the app.
/// Deliberately free of any concrete engine type so backends are swappable.
protocol DictationEngineDelegate: AnyObject {
    func dictationDidUpdatePartial(_ text: String)
    func dictationDidFinalize(_ cleanedText: String)
    func dictationDidChangeState(listening: Bool)
    func dictationDidChangeStatus(_ status: String)   // e.g. "Loading model…"
    func dictationDidError(_ message: String)
}

/// Common surface for any speech-to-text backend.
protocol DictationEngine: AnyObject {
    var delegate: DictationEngineDelegate? { get set }
    var isListening: Bool { get }

    /// When true, `didUpdatePartial`/`didFinalize` carry the FULL current
    /// transcription (revisable), so the app can type it live and self-correct
    /// via prefix-diffing. When false, partials are per-segment (HUD only).
    var emitsIncrementalFullText: Bool { get }

    func requestPermissions(_ completion: @escaping (Bool, String?) -> Void)
    func start()
    func stop()
    func toggle()
}

extension DictationEngine {
    var emitsIncrementalFullText: Bool { false }
    func toggle() {
        if isListening { stop() } else { start() }
    }
}
