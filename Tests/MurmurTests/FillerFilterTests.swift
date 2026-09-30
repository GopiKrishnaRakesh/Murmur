import XCTest
@testable import Murmur

final class FillerFilterTests: XCTestCase {

    private func clean(_ text: String, level: CleanupLevel, cap: Bool = false, punct: Bool = false) -> String {
        FillerFilter(level: level, autoCapitalize: cap, autoPunctuate: punct).clean(text)
    }

    // MARK: - Off level: completely untouched

    func testOffLevelReturnsRawTextUnchanged() {
        let raw = "um so like I think uh we should go"
        XCTAssertEqual(clean(raw, level: .off, cap: true, punct: true), raw,
                        "Off must return the raw transcript verbatim, even with capitalize/punctuate enabled")
    }

    // MARK: - Light level: hesitations only

    func testLightRemovesHesitations() {
        XCTAssertEqual(clean("um I think uh we should go", level: .light), "I think we should go")
    }

    func testLightDoesNotCollapseStutters() {
        // Stutter collapsing only kicks in at .standard and above.
        let result = clean("th-th-that is fine", level: .light)
        XCTAssertTrue(result.contains("th-th-that"), "Light should leave stutters alone: got \(result)")
    }

    func testLightDoesNotCollapseRepeats() {
        let result = clean("the the cat sat", level: .light)
        XCTAssertEqual(result, "the the cat sat", "Light should not collapse repeated words")
    }

    // MARK: - Standard level: + stutters + repeats

    func testStandardCollapsesStutters() {
        XCTAssertEqual(clean("th-th-that is th-th-the plan", level: .standard), "that is the plan")
    }

    func testStandardDoesNotFalsePositiveOnRealHyphenatedWords() {
        // "well-known" must NOT be treated as a stutter of "known".
        XCTAssertEqual(clean("a well-known fact", level: .standard), "a well-known fact")
        XCTAssertEqual(clean("an up-to-date list", level: .standard), "an up-to-date list")
    }

    func testStandardCollapsesImmediateRepeats() {
        XCTAssertEqual(clean("the the cat sat sat down", level: .standard), "the cat sat down")
    }

    func testStandardDoesNotRemoveDiscourseFillers() {
        // "basically" is a discourse filler, only stripped at .aggressive.
        let result = clean("basically we should ship", level: .standard)
        XCTAssertTrue(result.lowercased().contains("basically"), "Standard should keep discourse fillers: got \(result)")
    }

    // MARK: - Aggressive level: + discourse fillers + filler phrases

    func testAggressiveRemovesDiscourseFillerInLongerSentence() {
        let result = clean("Actually we should ship it", level: .aggressive)
        XCTAssertFalse(result.lowercased().contains("actually"), "got \(result)")
    }

    /// Regression test for a real bug: removeDiscourseFillers() used to have an
    /// unconditional `continue` right after its position-aware guard, so ANY
    /// discourse filler was dropped unconditionally — including when it was the
    /// entire utterance, collapsing it to an empty string.
    func testAggressiveKeepsSoleDiscourseFillerWord() {
        let result = clean("Actually", level: .aggressive)
        XCTAssertEqual(result, "Actually", "A single discourse-filler word is the whole message and must survive")
    }

    func testAggressiveRemovesFillerPhrase() {
        let result = clean("So, you know, let's begin", level: .aggressive)
        XCTAssertFalse(result.lowercased().contains("you know"), "got \(result)")
    }

    func testAggressiveStillRemovesHesitationsStuttersAndRepeats() {
        let result = clean("um th-th-the the the plan is basically solid", level: .aggressive)
        XCTAssertFalse(result.lowercased().contains("um"))
        XCTAssertFalse(result.contains("th-th-the"))
        XCTAssertFalse(result.lowercased().contains("basically"))
    }

    // MARK: - Capitalization

    func testAutoCapitalizeCapitalizesSentenceStarts() {
        XCTAssertEqual(clean("this is a test. another sentence here.", level: .standard, cap: true), "This is a test. Another sentence here.")
    }

    func testAutoCapitalizeUppercasesStandaloneI() {
        // punct defaults to false in the clean() helper, so no trailing period here.
        XCTAssertEqual(clean("i think i am ready", level: .standard, cap: true), "I think I am ready")
    }

    func testNoCapitalizeWhenDisabled() {
        XCTAssertEqual(clean("this is a test", level: .standard, cap: false, punct: false), "this is a test")
    }

    // MARK: - Terminal punctuation

    func testAutoPunctuateAddsPeriodWhenMissing() {
        XCTAssertEqual(clean("this is a test", level: .standard, punct: true), "this is a test.")
    }

    func testAutoPunctuateDoesNotDoublePunctuate() {
        XCTAssertEqual(clean("is that right?", level: .standard, punct: true), "is that right?")
        XCTAssertEqual(clean("stop!", level: .standard, punct: true), "stop!")
    }

    func testNoPunctuateWhenDisabled() {
        XCTAssertEqual(clean("this is a test", level: .standard, punct: false), "this is a test")
    }

    // MARK: - Edge cases

    func testEmptyInput() {
        XCTAssertEqual(clean("", level: .aggressive, cap: true, punct: true), "")
    }

    func testOnlyFillerWordsCollapsesGracefully() {
        // "um uh er" at standard should become empty without crashing.
        let result = clean("um uh er", level: .standard, punct: true)
        XCTAssertTrue(result.isEmpty || result == ".", "got \(result)")
    }

    func testWhitespaceIsNormalized() {
        let result = clean("hello    world\t\tagain", level: .standard)
        XCTAssertEqual(result, "hello world again")
    }
}
