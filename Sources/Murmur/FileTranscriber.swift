import AVFoundation
import Foundation

/// A stretch of speech and when it was said, in seconds from the start.
struct TranscriptSegment: Codable, Equatable {
    var start: TimeInterval
    var end: TimeInterval
    var text: String
}

enum Subtitles {
    /// SubRip (.srt), which video players and editors read.
    static func srt(_ segments: [TranscriptSegment]) -> String {
        segments
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .enumerated()
            .map { "\($0 + 1)\n\(stamp($1.start)) --> \(stamp($1.end))\n\($1.text.trimmingCharacters(in: .whitespacesAndNewlines))\n" }
            .joined(separator: "\n")
    }

    private static func stamp(_ t: TimeInterval) -> String {
        let ms = Int((t * 1000).rounded())
        return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
    }
}

/// Reads the sound of any audio or video file macOS can play, as 16 kHz mono, about a minute at a time.
final class AudioFileReader {
    enum Failure: LocalizedError {
        case noAudio, unreadable
        var errorDescription: String? {
            switch self {
            case .noAudio: "This file has no sound that Murmur can read."
            case .unreadable: "Murmur couldn’t read this file. It may be damaged or copy-protected."
            }
        }
    }

    static let sampleRate = 16_000
    private static let pieceLength = sampleRate * 60

    let duration: TimeInterval
    private let reader: AVAssetReader
    private let output: AVAssetReaderAudioMixOutput
    private var waiting: [Float] = []
    private var ended = false

    init(url: URL) async throws {
        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack], length: CMTime
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
            length = try await asset.load(.duration)
        } catch { throw Failure.noAudio }
        guard !tracks.isEmpty else { throw Failure.noAudio }
        duration = length.seconds.isFinite ? length.seconds : 0
        output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Self.sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        reader = try AVAssetReader(asset: asset)
        guard reader.canAdd(output) else { throw Failure.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw Failure.unreadable }
    }

    /// The next stretch of sound, or nil at the end of the file.
    func next() throws -> [Float]? {
        while !ended, waiting.count < Self.pieceLength {
            guard let sample = output.copyNextSampleBuffer() else {
                guard reader.status == .completed else { throw Failure.unreadable }
                ended = true
                break
            }
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let bytes = CMBlockBufferGetDataLength(block)
            var floats = [Float](repeating: 0, count: bytes / MemoryLayout<Float>.size)
            let status = floats.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else { throw Failure.unreadable }
            waiting += floats
        }
        guard !waiting.isEmpty else { return nil }
        let cut = waiting.count >= Self.pieceLength ? Self.quietCut(waiting) : waiting.count
        defer { waiting.removeFirst(cut) }
        return Array(waiting[..<cut])
    }

    /// Where to cut so that no word is split: the quietest fifth of a second in the last 15 seconds.
    static func quietCut(_ samples: [Float]) -> Int {
        let window = sampleRate / 5
        var best = samples.count, quietest = Float.infinity
        var start = max(0, samples.count - sampleRate * 15)
        while start + window <= samples.count {
            let energy = samples[start..<start + window].reduce(Float(0)) { $0 + $1 * $1 }
            if energy < quietest { quietest = energy; best = start + window / 2 }
            start += window
        }
        return best
    }
}

/// Turns an audio or video file into a note with timings, on this Mac.
@MainActor
final class FileTranscriber: ObservableObject {
    typealias Recogniser = ([Float]) async throws -> [TranscriptSegment]

    /// 0…1 while working, nil otherwise.
    @Published private(set) var progress: Double?
    @Published private(set) var fileName = ""
    @Published var error: String?
    @Published private(set) var lastSavedID: UUID?

    private let store: TranscriptStore
    private let recognise: Recogniser
    private var job: Task<Void, Never>?

    init(store: TranscriptStore, recognise: @escaping Recogniser = { try await WhisperService.shared.segments($0) }) {
        self.store = store
        self.recognise = recognise
    }

    func start(_ url: URL) {
        guard progress == nil else { return }
        progress = 0
        error = nil
        fileName = url.lastPathComponent
        job = Task {
            do {
                let session = try await transcribe(url)
                try Task.checkCancellation()
                lastSavedID = store.add(session).id
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            progress = nil
        }
    }

    func cancel() { job?.cancel() }
    func finished() async { await job?.value }

    private struct NoSpeech: LocalizedError { var errorDescription: String? { "No speech was found in this file." } }

    private func transcribe(_ url: URL) async throws -> TranscriptSession {
        let reader = try await AudioFileReader(url: url)
        var segments: [TranscriptSegment] = [], paragraphs: [String] = [], done = 0
        while let piece = try await Task.detached(operation: { try reader.next() }).value {
            try Task.checkCancellation()
            let offset = Double(done) / Double(AudioFileReader.sampleRate)
            let found = try await recognise(piece)
            segments += found.map { TranscriptSegment(start: $0.start + offset, end: $0.end + offset, text: $0.text) }
            let text = WhisperService.clean(found.map(\.text).joined(separator: " "))
            if !text.isEmpty { paragraphs.append(text) }
            done += piece.count
            if reader.duration > 0 { progress = min(1, Double(done) / Double(AudioFileReader.sampleRate) / reader.duration) }
        }
        guard !paragraphs.isEmpty else { throw NoSpeech() }
        return TranscriptSession(title: url.deletingPathExtension().lastPathComponent,
                                 text: paragraphs.joined(separator: "\n\n"), duration: reader.duration,
                                 source: .meeting, segments: segments, fileName: url.lastPathComponent)
    }
}
