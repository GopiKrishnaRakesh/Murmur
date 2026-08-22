import Foundation
import WhisperKit

/// Loads the Whisper model once and shares it across dictation and meeting
/// transcription. Also owns the batch transcribe+clean helper.
final class WhisperService {
    static let shared = WhisperService()

    private var loadedKit: WhisperKit?
    private var loadTask: Task<WhisperKit, Error>?

    /// The shared, loaded WhisperKit instance (loads on first call).
    func kit() async throws -> WhisperKit {
        if let loadedKit { return loadedKit }
        if let loadTask { return try await loadTask.value }
        let task = Task { () throws -> WhisperKit in
            let modelName = Settings.shared.whisperModel.rawValue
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
            Log.write("WhisperService: model loaded (\(modelName))")
            return kit
        }
        loadTask = task
        defer { loadTask = nil }
        return try await task.value
    }

    func preload() { Task { _ = try? await kit() } }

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
            let results = try await kit.transcribe(audioArray: samples, decodeOptions: options)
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
