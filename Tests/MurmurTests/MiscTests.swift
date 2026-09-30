import XCTest
@testable import Murmur

/// Regression coverage for a real app-termination bug: quitting (⌘Q, Apple
/// menu, Dock, or the in-app Quit button) while a meeting recording was in
/// progress killed the process before the async save ran, silently discarding
/// the recording. AppDelegate.applicationShouldTerminate now calls
/// MeetingRecorder.stop(completion:) and waits for it before allowing quit.
final class MeetingRecorderStopCompletionTests: XCTestCase {

    private var tempURL: URL!

    override func setUpWithError() throws {
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmur-recorder-test-\(UUID().uuidString).json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempURL)
    }

    func testStopWhenNotRecordingFiresCompletionImmediately() {
        let store = TranscriptStore(fileURL: tempURL, seedIfEmpty: false)
        let recorder = MeetingRecorder(store: store)
        XCTAssertFalse(recorder.isRecording)

        let expectation = expectation(description: "completion fires")
        recorder.stop { expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)
    }

    func testStopWithoutCompletionDoesNotCrashWhenNotRecording() {
        let store = TranscriptStore(fileURL: tempURL, seedIfEmpty: false)
        let recorder = MeetingRecorder(store: store)
        recorder.stop() // default nil completion — must not crash
    }
}

final class WhisperServiceSanitizeTests: XCTestCase {

    func testRemovesWhisperSpecialTokens() {
        let result = WhisperService.shared.sanitize("<|startoftranscript|>Hello there<|endoftext|>")
        XCTAssertEqual(result, "Hello there")
    }

    func testRemovesParentheticalNonSpeechAnnotations() {
        XCTAssertEqual(WhisperService.shared.sanitize("Hello (background noise) world"), "Hello world")
    }

    func testRemovesBracketedNonSpeechAnnotations() {
        XCTAssertEqual(WhisperService.shared.sanitize("Hello [music] world"), "Hello world")
    }

    func testCollapsesWhitespace() {
        XCTAssertEqual(WhisperService.shared.sanitize("Hello   \n\n  world"), "Hello world")
    }

    func testTrimsLeadingTrailingWhitespace() {
        XCTAssertEqual(WhisperService.shared.sanitize("  Hello world  "), "Hello world")
    }

    func testPlainTextUnaffected() {
        XCTAssertEqual(WhisperService.shared.sanitize("A perfectly normal sentence."), "A perfectly normal sentence.")
    }
}

final class SummaryServiceHeuristicTitleTests: XCTestCase {

    func testEmptyTextProducesUntitled() {
        XCTAssertEqual(SummaryService.heuristicTitle(for: ""), "Untitled")
    }

    func testTakesFirstSixWords() {
        let text = "one two three four five six seven eight nine"
        XCTAssertEqual(SummaryService.heuristicTitle(for: text), "one two three four five six")
    }

    func testShortTextUsesAllWords() {
        XCTAssertEqual(SummaryService.heuristicTitle(for: "just three words"), "just three words")
    }

    func testVeryLongSingleTokenIsTruncatedTo60Chars() {
        let longWord = String(repeating: "a", count: 200)
        let result = SummaryService.heuristicTitle(for: longWord)
        XCTAssertEqual(result.count, 60)
    }

    func testNewlinesAreTreatedAsWordBoundaries() {
        let text = "line one\nline two\nline three"
        let result = SummaryService.heuristicTitle(for: text)
        XCTAssertEqual(result, "line one line two line three")
    }
}
