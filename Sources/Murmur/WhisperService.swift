import Foundation
import WhisperKit

/// Loads the Whisper model once and shares it across dictation and meeting
/// transcription. Also owns the batch transcribe+clean helper.
final class WhisperService {
    static let shared = WhisperService()

    private var loadedKit: WhisperKit?
    private var loadedModelName: String?
    private var loadTask: Task<WhisperKit, Error>?

    /// The shared, loaded WhisperKit instance for whichever model is currently
    /// selected in Settings. Loads on first call, and — this used to be a real
    /// bug: the kit was cached forever after the first load, so switching
    /// Tiny/Base/Small in Settings silently had no effect until the app was
    /// relaunched, contradicting the Settings UI's own "reloads it on next
    /// dictation" text — reloads whenever the selected model has changed.
    func kit() async throws -> WhisperKit {
        let desired = Settings.shared.whisperModel.rawValue
        if let loadedKit, loadedModelName == desired { return loadedKit }

        if let loadTask {
            let kit = try await loadTask.value
            if loadedModelName == desired { return kit }
            // The in-flight/just-finished load was for a model we've since
            // moved on from (Settings changed again meanwhile) — fall through
            // and kick off a fresh load for the currently desired model.
        }

        let task = Task { () throws -> WhisperKit in
            let modelName = desired
            let config = WhisperKitConfig(
                model: modelName, verbose: false, logLevel: .error,
                prewarm: true, load: true, download: true
            )
            if let bundled = Self.bundledModelFolder(for: modelName) {
                config.modelFolder = bundled.path
                config.download = false
                Log.write("WhisperService: bundled model \(bundled.lastPathComponent)")
            }
            let kit = try await WhisperKit(config)
            self.loadedKit = kit
            self.loadedModelName = modelName
            Log.write("WhisperService: model loaded (\(modelName))")
            return kit
        }
        loadTask = task
        defer { loadTask = nil }
        return try await task.value
    }

    func preload() { Task { _ = try? await kit() } }

    /// One transcription at a time: dictation, meetings and files share a single model.
    private let turn = Turn()

    /// Transcribes 16 kHz mono samples with the time of each phrase.
    func segments(_ samples: [Float]) async throws -> [TranscriptSegment] {
        let kit = try await kit()
        var options = DecodingOptions()
        options.task = .transcribe
        options.language = "en"
        options.skipSpecialTokens = true
        options.temperatureFallbackCount = 5
        options.promptTokens = promptTokens(for: kit)
        await turn.take()
        let results: [TranscriptionResult]
        do { results = try await kit.transcribe(audioArray: samples, decodeOptions: options) } catch {
            await turn.pass()
            throw error
        }
        await turn.pass()
        return results.flatMap(\.segments).compactMap { s in
            let text = sanitize(s.text)
            return text.isEmpty ? nil : TranscriptSegment(start: Double(s.start), end: Double(s.end), text: text)
        }
    }

    /// Applies the cleanup chosen in Settings.
    static func clean(_ text: String) -> String {
        FillerFilter(level: Settings.shared.cleanupLevel, autoCapitalize: Settings.shared.autoCapitalize,
                     autoPunctuate: Settings.shared.autoPunctuate).clean(text)
    }

    /// Batch-transcribe 16 kHz mono float samples and clean the result.
    func transcribe(_ samples: [Float], final: Bool) async -> String? {
        do {
            let kit = try await kit()
            var options = DecodingOptions()
            options.task = .transcribe
            options.language = "en"
            options.skipSpecialTokens = true
            options.withoutTimestamps = true
            options.temperatureFallbackCount = 5
            options.promptTokens = promptTokens(for: kit)
            await turn.take()
            let results: [TranscriptionResult]
            do { results = try await kit.transcribe(audioArray: samples, decodeOptions: options) } catch {
                await turn.pass()
                throw error
            }
            await turn.pass()
            let raw = results.map { $0.text }.joined(separator: " ")
            let cleaned = FillerFilter(
                level: Settings.shared.cleanupLevel,
                autoCapitalize: Settings.shared.autoCapitalize,
                autoPunctuate: final ? Settings.shared.autoPunctuate : false
            ).clean(sanitize(raw))
            return cleaned
        } catch {
            Log.write("WhisperService: transcribe error \(error)")
            return nil
        }
    }

    // Custom vocabulary → Whisper conditioning prompt. Tokenized once per
    // distinct vocabulary/model and cached (the live loop calls this often).
    private var cachedPrompt: (key: String, tokens: [Int]?)?

    private func promptTokens(for kit: WhisperKit) -> [Int]? {
        guard let prompt = TextPostProcessor.whisperPrompt(for: Settings.shared.customVocabulary) else { return nil }
        let key = (loadedModelName ?? "") + "|" + prompt
        if let cachedPrompt, cachedPrompt.key == key { return cachedPrompt.tokens }
        var tokens: [Int]? = nil
        if let tokenizer = kit.tokenizer {
            let ids = tokenizer.encode(text: prompt).filter { $0 < tokenizer.specialTokens.specialTokenBegin }
            tokens = ids.isEmpty ? nil : Array(ids.prefix(180))
        }
        cachedPrompt = (key, tokens)
        return tokens
    }

    /// Lightly clean transcription artifacts (special tokens, bracketed non-speech).
    func sanitize(_ text: String) -> String {
        var t = text.replacingOccurrences(of: "<\\|[^|]*\\|>", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\[[^\\]]*\\]|\\([^\\)]*\\)", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func bundledModelFolder(for modelName: String) -> URL? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        let folder = resources.appendingPathComponent("BundledModels/\(modelName)", isDirectory: true)
        let fm = FileManager.default
        let hasTokenizer = fm.fileExists(atPath: folder.appendingPathComponent("tokenizer.json").path)
        let hasEncoder = fm.fileExists(atPath: folder.appendingPathComponent("AudioEncoder.mlmodelc").path)
        return (hasTokenizer && hasEncoder) ? folder : nil
    }
}

/// Lets callers in one at a time, in the order they asked.
private actor Turn {
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func take() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func pass() {
        if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
    }
}
