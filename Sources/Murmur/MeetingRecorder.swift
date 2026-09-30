import Foundation
import AppKit

/// Records a meeting/conversation: captures mic + system audio, transcribes it
/// in rolling chunks into a growing document, and saves it as a session on stop.
final class MeetingRecorder: NSObject, ObservableObject {

    @Published var isRecording = false
    @Published var liveText = ""
    @Published var elapsed: TimeInterval = 0
    @Published var status = "Idle"
    @Published var lastSavedID: UUID?

    private let store: TranscriptStore
    private var capture: SystemAudioCapture?

    private var sys: [Float] = []
    private var mic: [Float] = []
    private let lock = NSLock()

    private var chunkTimer: Timer?
    private var elapsedTimer: Timer?
    private var startDate: Date?
    private var transcribing = false

    private let sampleRate = 16_000
    private let chunkInterval: TimeInterval = 5
    private var minChunk: Int { sampleRate / 2 }   // ~0.5s

    init(store: TranscriptStore) {
        self.store = store
    }

    var capturesLabel: String {
        if #available(macOS 15.0, *) { return "Mic + system audio" }
        return "System audio"
    }

    func toggle() { isRecording ? stop() : start() }

    // MARK: - Start / stop

    func start() {
        guard !isRecording else { return }
        WhisperService.shared.preload()
        status = "Starting…"

        Task { [weak self] in
            guard let self else { return }
            guard #available(macOS 13.0, *) else {
                await MainActor.run { self.status = "Meeting capture needs macOS 13 or later." }
                return
            }
            do {
                let cap = SystemAudioCapture()
                cap.onSystem = { [weak self] f in self?.appendSystem(f) }
                cap.onMic = { [weak self] f in self?.appendMic(f) }
                try await cap.start()
                await MainActor.run {
                    self.capture = cap
                    self.lock.lock(); self.sys = []; self.mic = []; self.lock.unlock()
                    self.liveText = ""; self.elapsed = 0; self.startDate = Date()
                    self.isRecording = true; self.status = "Recording…"
                    self.startTimers()
                }
            } catch {
                Log.write("MeetingRecorder: start failed \(error)")
                await MainActor.run {
                    self.status = "Couldn't start. Grant Screen Recording in System Settings → Privacy & Security."
                    self.openScreenRecordingSettings()
                }
            }
        }
    }

    /// Stop, flush, and persist the in-progress recording. `completion` fires
    /// after the save actually lands — `isRecording` flips to false immediately
    /// (for UI purposes) but the save itself finishes asynchronously, so callers
    /// that need to know when it's *safe to exit* (e.g. app termination) must
    /// use the completion rather than observing `isRecording`.
    func stop(completion: (() -> Void)? = nil) {
        guard isRecording else { completion?(); return }
        isRecording = false
        status = "Finishing…"
        stopTimers()
        Task { [weak self] in
            guard let self else { completion?(); return }
            await self.capture?.stop()
            self.capture = nil
            await self.flush(final: true)
            await MainActor.run {
                self.finishSession()
                completion?()
            }
        }
    }

    // MARK: - Audio accumulation (called on capture threads)

    /// Hard cap on how far one stream's buffer may run ahead of the other before we
    /// drop its oldest excess. Defends against any residual clock drift between the
    /// two independent capture paths so a backlog can never again grow unbounded
    /// (which previously desynced mic/system audio and garbled transcription).
    private var maxDriftSamples: Int { sampleRate * 3 }

    private func appendSystem(_ f: [Float]) {
        lock.lock()
        sys.append(contentsOf: f)
        if sys.count - mic.count > maxDriftSamples { sys.removeFirst(sys.count - mic.count - maxDriftSamples) }
        lock.unlock()
    }
    private func appendMic(_ f: [Float]) {
        lock.lock()
        mic.append(contentsOf: f)
        if mic.count - sys.count > maxDriftSamples { mic.removeFirst(mic.count - sys.count - maxDriftSamples) }
        lock.unlock()
    }

    /// Take a mixed chunk from the buffers (mic + system, aligned by count).
    private func takeChunk() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        let n = min(sys.count, mic.count)
        if n > 0 {
            var mixed = [Float](); mixed.reserveCapacity(n)
            for i in 0..<n {
                let v = (sys[i] + mic[i]) * 0.7
                mixed.append(max(-1, min(1, v)))
            }
            sys.removeFirst(n); mic.removeFirst(n)
            return mixed
        }
        // One-sided (only system playing, or only mic): drain whichever has data.
        if !sys.isEmpty && mic.isEmpty { let out = sys; sys = []; return out }
        if !mic.isEmpty && sys.isEmpty { let out = mic; mic = []; return out }
        return []
    }

    // MARK: - Transcription

    private func flush(final: Bool) async {
        if transcribing && !final { return }
        lock.lock(); let sysN = sys.count; let micN = mic.count; lock.unlock()
        let chunk = takeChunk()
        Log.write("flush final=\(final) chunk=\(chunk.count) (sysBuf=\(sysN) micBuf=\(micN))")
        guard chunk.count >= minChunk else { return }
        transcribing = true
        let text = await WhisperService.shared.transcribe(chunk, final: final)
        transcribing = false
        Log.write("flush transcribed: \"\(text ?? "nil")\"")
        if let text, !text.isEmpty {
            await MainActor.run {
                self.liveText += (self.liveText.isEmpty ? "" : " ") + text
            }
        }
    }

    private func finishSession() {
        let text = liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { status = "Nothing recorded"; return }

        var session = TranscriptSession(
            title: SummaryService.heuristicTitle(for: text),
            text: text, duration: elapsed, source: .meeting
        )
        let saved = store.add(session)
        lastSavedID = saved.id
        status = "Saved"

        // Auto-title + summary in the background if the on-device model is available.
        Task { [weak self] in
            guard let self else { return }
            let title = await SummaryService.title(for: text)
            var updated = saved
            updated.title = title
            await MainActor.run { self.store.update(updated) }
        }
    }

    // MARK: - Timers

    private func startTimers() {
        elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, let start = self.startDate else { return }
            self.elapsed = Date().timeIntervalSince(start)
        }
        chunkTimer = Timer.scheduledTimer(withTimeInterval: chunkInterval, repeats: true) { [weak self] _ in
            Task { await self?.flush(final: false) }
        }
    }
    private func stopTimers() {
        elapsedTimer?.invalidate(); elapsedTimer = nil
        chunkTimer?.invalidate(); chunkTimer = nil
    }

    private func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
