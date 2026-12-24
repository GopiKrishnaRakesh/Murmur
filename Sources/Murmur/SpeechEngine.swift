import Foundation
import Speech
import AVFoundation

/// Apple Speech framework backend: continuous, on-device dictation.
final class SpeechEngine: NSObject, DictationEngine, SFSpeechRecognizerDelegate {

    weak var delegate: DictationEngineDelegate?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    private(set) var isListening = false
    private var lastBestTranscript: String = ""

    override init() {
        super.init()
        recognizer?.delegate = self
    }

    // MARK: - Permissions

    func requestPermissions(_ completion: @escaping (Bool, String?) -> Void) {
        SFSpeechRecognizer.requestAuthorization { speechStatus in
            guard speechStatus == .authorized else {
                DispatchQueue.main.async {
                    completion(false, "Speech recognition permission was denied. Enable it in System Settings → Privacy & Security → Speech Recognition.")
                }
                return
            }
            self.requestMicPermission { micGranted in
                DispatchQueue.main.async {
                    if micGranted {
                        completion(true, nil)
                    } else {
                        completion(false, "Microphone permission was denied. Enable it in System Settings → Privacy & Security → Microphone.")
                    }
                }
            }
        }
    }

    private func requestMicPermission(_ completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in completion(granted) }
        default:
            completion(false)
        }
    }

    // MARK: - Control

    func start() {
        guard !isListening else { return }
        guard let recognizer, recognizer.isAvailable else {
            delegate?.dictationDidError("Speech recognizer is not available right now.")
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if Settings.shared.onDeviceOnly, recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        if #available(macOS 13, *) {
            request.addsPunctuation = Settings.shared.autoPunctuate
        }
        // Bias recognition toward the user's names and jargon.
        request.contextualStrings = TextPostProcessor.normalizedVocabulary(Settings.shared.customVocabulary)
        self.request = request
        lastBestTranscript = ""

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.request?.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            delegate?.dictationDidError("Couldn't start the microphone: \(error.localizedDescription)")
            cleanupAudio()
            return
        }

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            self?.handle(result: result, error: error)
        }

        isListening = true
        delegate?.dictationDidChangeState(listening: true)
    }

    func stop() {
        guard isListening else { return }
        isListening = false

        let finalText = lastBestTranscript
        request?.endAudio()
        task?.finish()
        cleanupAudio()

        if !finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            finalize(finalText)
        }
        delegate?.dictationDidChangeState(listening: false)
    }

    // MARK: - Internal

    private func handle(result: SFSpeechRecognitionResult?, error: Error?) {
        if let result {
            let transcript = result.bestTranscription.formattedString
            lastBestTranscript = transcript
            delegate?.dictationDidUpdatePartial(transcript)
            if result.isFinal {
                finalize(transcript)
                if isListening { restartRequest() }
            }
        }
        if let error {
            let ns = error as NSError
            if isListening && ns.domain != "kAFAssistantErrorDomain" {
                delegate?.dictationDidError(error.localizedDescription)
            }
        }
    }

    private func restartRequest() {
        task = nil
        request = nil
        lastBestTranscript = ""

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if Settings.shared.onDeviceOnly, recognizer?.supportsOnDeviceRecognition == true {
            request.requiresOnDeviceRecognition = true
        }
        if #available(macOS 13, *) {
            request.addsPunctuation = Settings.shared.autoPunctuate
        }
        // Bias recognition toward the user's names and jargon.
        request.contextualStrings = TextPostProcessor.normalizedVocabulary(Settings.shared.customVocabulary)
        self.request = request

        guard let recognizer else { return }
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            self?.handle(result: result, error: error)
        }
    }

    private func finalize(_ transcript: String) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let cleaned = FillerFilter(
            level: Settings.shared.cleanupLevel,
            autoCapitalize: Settings.shared.autoCapitalize,
            autoPunctuate: Settings.shared.autoPunctuate
        ).clean(trimmed)
        guard !cleaned.isEmpty else { return }
        delegate?.dictationDidFinalize(cleaned)
    }

    private func cleanupAudio() {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
    }

    // MARK: - SFSpeechRecognizerDelegate

    func speechRecognizer(_ speechRecognizer: SFSpeechRecognizer, availabilityDidChange available: Bool) {
        if !available && isListening {
            delegate?.dictationDidError("Speech recognizer became unavailable.")
            stop()
        }
    }
}
