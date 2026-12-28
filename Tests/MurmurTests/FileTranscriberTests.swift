import AVFoundation
import XCTest
@testable import Murmur

final class FileTranscriberTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("murmur-files-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    // MARK: subtitles

    func testSubtitles() {
        let srt = Subtitles.srt([
            TranscriptSegment(start: 0, end: 1.5, text: "Hello there."),
            TranscriptSegment(start: 2, end: 2, text: "  "),
            TranscriptSegment(start: 3661.042, end: 3663, text: "An hour in."),
        ])
        XCTAssertEqual(srt, """
        1
        00:00:00,000 --> 00:00:01,500
        Hello there.

        2
        01:01:01,042 --> 01:01:03,000
        An hour in.

        """)
    }

    // MARK: cutting long audio

    func testCutsInTheQuietestMomentNearTheEnd() {
        var s = [Float](repeating: 0.5, count: 16_000 * 60)
        for i in (16_000 * 52)..<(16_000 * 53) { s[i] = 0 }
        for i in (16_000 * 10)..<(16_000 * 12) { s[i] = 0 }   // too early to use
        let cut = AudioFileReader.quietCut(s)
        XCTAssertTrue((16_000 * 52...16_000 * 53).contains(cut), "\(cut)")
    }

    // MARK: reading files

    private func makeWAV(seconds: Double, rate: Double = 44_100, channels: AVAudioChannelCount = 2) throws -> URL {
        let url = dir.appendingPathComponent("tone.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(seconds * rate))!
        buffer.frameLength = buffer.frameCapacity
        for c in 0..<Int(channels) {
            for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData![c][i] = 0.3 * sin(Float(i) * 0.05) }
        }
        try file.write(from: buffer)
        return url
    }

    func testReadsAnyFormatAsSixteenKilohertzMonoWithoutLosingAudio() async throws {
        let reader = try await AudioFileReader(url: makeWAV(seconds: 130))
        XCTAssertEqual(reader.duration, 130, accuracy: 0.1)
        var total = 0, pieces = 0
        while let piece = try reader.next() { total += piece.count; pieces += 1 }
        XCTAssertEqual(Double(total) / 16_000, 130, accuracy: 0.1)
        XCTAssertEqual(pieces, 3)
    }

    func testFilesWithoutSoundGiveAClearError() async throws {
        let text = dir.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: text)
        do { _ = try await AudioFileReader(url: text); XCTFail("should not open") } catch { XCTAssertFalse(error.localizedDescription.isEmpty) }
    }

    // MARK: whole job

    @MainActor
    private func run(_ url: URL, _ recognise: @escaping FileTranscriber.Recogniser) async -> (FileTranscriber, TranscriptStore) {
        let store = TranscriptStore(fileURL: dir.appendingPathComponent("t.json"), seedIfEmpty: false)
        let job = FileTranscriber(store: store, recognise: recognise)
        job.start(url)
        await job.finished()
        return (job, store)
    }

    func testSavesANoteWithTimesCountedFromTheStartOfTheFile() async throws {
        let url = try makeWAV(seconds: 70)
        let (job, store) = await run(url) { _ in [TranscriptSegment(start: 1, end: 2, text: "piece")] }
        await MainActor.run {
            XCTAssertNil(job.error)
            XCTAssertNil(job.progress)
            let s = store.sessions[0]
            XCTAssertEqual(job.lastSavedID, s.id)
            XCTAssertEqual(s.title, "tone")
            XCTAssertEqual(s.fileName, "tone.wav")
            XCTAssertEqual(s.duration, 70, accuracy: 0.1)
            XCTAssertEqual(s.segments?.count, 2)
            XCTAssertEqual(s.segments![0].start, 1, accuracy: 0.01)
            XCTAssertGreaterThan(s.segments![1].start, 40)
        }
    }

    func testSilentFileSavesNothingAndSaysSo() async throws {
        let (job, store) = await run(try makeWAV(seconds: 2)) { _ in [] }
        await MainActor.run { XCTAssertTrue(store.sessions.isEmpty); XCTAssertNotNil(job.error) }
    }

    func testCancelSavesNothing() async throws {
        let url = try makeWAV(seconds: 70)
        let store = TranscriptStore(fileURL: dir.appendingPathComponent("t.json"), seedIfEmpty: false)
        let job = await FileTranscriber(store: store) { _ in
            try await Task.sleep(nanoseconds: 5_000_000_000)
            return [TranscriptSegment(start: 0, end: 1, text: "x")]
        }
        await job.start(url)
        await job.cancel()
        await job.finished()
        await MainActor.run { XCTAssertTrue(store.sessions.isEmpty); XCTAssertNil(job.error); XCTAssertNil(job.progress) }
    }

    func testNotesSavedByEarlierVersionsStillLoad() throws {
        let old = #"[{"id":"6F1B4F6E-2D1B-4E3B-9C64-0A4C1E9B7A11","title":"Old","text":"Body","summary":"","createdAt":0,"updatedAt":0,"duration":3,"source":"meeting","isFavorite":false,"isTrashed":false}]"#
        let url = dir.appendingPathComponent("old.json")
        try Data(old.utf8).write(to: url)
        let s = TranscriptStore(fileURL: url, seedIfEmpty: false).sessions
        XCTAssertEqual(s.map(\.title), ["Old"])
        XCTAssertNil(s[0].segments)
    }

    /// The real speech model, on speech made by this Mac.
    func testTranscribesRealSpeech() async throws {
        try XCTSkipIf(WhisperService.bundledModelFolder(for: Settings.shared.whisperModel.rawValue) == nil, "no bundled model")
        let url = dir.appendingPathComponent("speech.m4a")
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-o", url.path, "The quick brown fox jumps over the lazy dog. Tomorrow we travel to London by train."]
        try say.run(); say.waitUntilExit()
        try XCTSkipIf(say.terminationStatus != 0, "no system voice")
        let (job, store) = await run(url) { try await WhisperService.shared.segments($0) }
        await MainActor.run {
            XCTAssertNil(job.error)
            let s = store.sessions.first
            XCTAssertTrue(s?.text.lowercased().contains("brown fox") ?? false, s?.text ?? "nothing")
            XCTAssertTrue(s?.text.contains("London") ?? false)
            XCTAssertGreaterThan(s?.segments?.last?.end ?? 0, 2)
        }
    }
}
