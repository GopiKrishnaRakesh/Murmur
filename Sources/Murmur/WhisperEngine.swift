import Foundation
import AVFoundation
import WhisperKit

/// WhisperKit dictation backend with live, self-correcting output.
/// Records the mic, re-transcribes the whole clip on a short interval, and
/// emits the FULL cleaned text each time so the app can type the difference.
final class WhisperEngine: NSObject, DictationEngine {

    weak var delegate: DictationEngineDelegate?
    var emitsIncrementalFullText: Bool { true }

    private enum State { case idle, starting, recording, transcribing }
    private var state: State = .idle
    private var busy = false
    private var liveTimer: Timer?
    private var kit: WhisperKit?

    var isListening: Bool { state != .idle }

    private let sampleRate = 16_000
    private var minLiveSamples: Int { sampleRate * 6 / 5 }
    private var minFinalSamples: Int { sampleRate * 2 / 5 }
    private let liveInterval: TimeInterval = 1.4

    // MARK: - Permissions

    func requestPermissions(_ completion: @escaping (Bool, String?) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            completion(true, nil)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    completion(granted, granted ? nil : "Microphone permission was denied. Enable it in System Settings → Privacy & Security → Microphone.")
                }
            }
        default:
            completion(false, "Microphone permission was denied. Enable it in System Settings → Privacy & Security → Microphone.")
        }
    }

    func preload() { WhisperService.shared.preload() }

    // MARK: - Control

    func start() {
        guard state == .idle else { return }
        state = .starting
        notifyState(true)
        notifyStatus("Preparing…")

        Task { [weak self] in
            guard let self else { return }
            do {
                let kit = try await WhisperService.shared.kit()
                self.kit = kit
                guard self.state == .starting else { return }
                kit.audioProcessor.purgeAudioSamples(keepingLast: 0)
                try kit.audioProcessor.startRecordingLive(callback: nil)
                self.state = .recording
                self.notifyStatus("Listening…")
                Log.write("WhisperEngine: recording started")
                await MainActor.run { self.startLiveTimer() }
            } catch {
                Log.write("WhisperEngine: start error \(error)")
                self.notifyError("Couldn't start recording: \(error.localizedDescription)")
                self.state = .idle
                self.notifyState(false)
            }
        }
    }

    func stop() {
        switch state {
        case .starting:
            state = .idle
            notifyState(false)
        case .recording:
            state = .transcribing
            stopLiveTimer()
            notifyStatus("Finishing…")
            Task { [weak self] in await self?.finalPass() }
        default:
            break
        }
    }

    // MARK: - Live loop

    private func startLiveTimer() {
        stopLiveTimer()
        liveTimer = Timer.scheduledTimer(withTimeInterval: liveInterval, repeats: true) { [weak self] _ in
            self?.liveTick()
        }
    }
    private func stopLiveTimer() { liveTimer?.invalidate(); liveTimer = nil }

    private func liveTick() {
        guard state == .recording, !busy, let kit = kit else { return }
        let samples = Array(kit.audioProcessor.audioSamples)
        guard samples.count >= minLiveSamples else { return }
        busy = true
        Task { [weak self] in
            let text = await WhisperService.shared.transcribe(samples, final: false)
            await MainActor.run {
                guard let self else { return }
                if self.state == .recording, let text { self.notifyPartial(text) }
                self.busy = false
            }
        }
    }

    private func finalPass() async {
        while await MainActor.run(body: { self.busy }) { try? await Task.sleep(nanoseconds: 60_000_000) }
        guard let kit = kit else { state = .idle; notifyState(false); return }
        notifyStatus("Transcribing…")
        kit.audioProcessor.stopRecording()
        let samples = Array(kit.audioProcessor.audioSamples)
        Log.write("WhisperEngine: final \(samples.count) samples")
        if samples.count >= minFinalSamples, let text = await WhisperService.shared.transcribe(samples, final: true) {
            notifyFinalize(text)
        } else {
            notifyFinalize("")
        }
        state = .idle
        notifyState(false)
    }

    // MARK: - Delegate helpers (always main)

    private func notifyState(_ listening: Bool) {
        DispatchQueue.main.async { [weak self] in self?.delegate?.dictationDidChangeState(listening: listening) }
    }
    private func notifyStatus(_ s: String) {
        DispatchQueue.main.async { [weak self] in self?.delegate?.dictationDidChangeStatus(s) }
    }
    private func notifyError(_ s: String) {
        DispatchQueue.main.async { [weak self] in self?.delegate?.dictationDidError(s) }
    }
    private func notifyPartial(_ s: String) {
        DispatchQueue.main.async { [weak self] in self?.delegate?.dictationDidUpdatePartial(s) }
    }
    private func notifyFinalize(_ s: String) {
        DispatchQueue.main.async { [weak self] in self?.delegate?.dictationDidFinalize(s) }
    }
}
