import XCTest
@testable import Murmur

final class TextPostProcessorTests: XCTestCase {

    private func r(_ spoken: String, _ written: String, enabled: Bool = true) -> TextReplacement {
        TextReplacement(spoken: spoken, written: written, isEnabled: enabled)
    }

    // MARK: - Replacements

    func testSimpleReplacement() {
        let out = TextPostProcessor.applyReplacements("Send it to my email please.", [r("my email", "me@example.com")])
        XCTAssertEqual(out, "Send it to me@example.com please.")
    }

    func testReplacementIsCaseInsensitive() {
        let out = TextPostProcessor.applyReplacements("My Email is here.", [r("my email", "me@example.com")])
        XCTAssertEqual(out, "me@example.com is here.")
    }

    func testReplacementMatchesWholeWordsOnly() {
        // "cat" must not fire inside "concatenate" or "cats".
        let out = TextPostProcessor.applyReplacements("Concatenate the cats and the cat.", [r("cat", "dog")])
        XCTAssertEqual(out, "Concatenate the cats and the dog.")
    }

    func testReplacementToleratesExtraWhitespace() {
        let out = TextPostProcessor.applyReplacements("Ping   the   team now", [r("the team", "@team")])
        XCTAssertEqual(out, "Ping @team now")
    }

    func testReplacementKeepsAttachedPunctuation() {
        let out = TextPostProcessor.applyReplacements("Thanks, by the way.", [r("by the way", "btw")])
        XCTAssertEqual(out, "Thanks, btw.")
    }

    func testLongestPhraseWinsOverShorterPrefix() {
        let rules = [r("new line", "⏎"), r("new line please", "¶")]
        XCTAssertEqual(TextPostProcessor.applyReplacements("one new line please two", rules), "one ¶ two")
    }

    func testDisabledRuleIsIgnored() {
        let out = TextPostProcessor.applyReplacements("my email", [r("my email", "x@y.z", enabled: false)])
        XCTAssertEqual(out, "my email")
    }

    func testEmptySpokenRuleIsIgnored() {
        XCTAssertEqual(TextPostProcessor.applyReplacements("hello", [r("  ", "x")]), "hello")
    }

    func testDeletionReplacementTidiesSpacingAndPunctuation() {
        let out = TextPostProcessor.applyReplacements("I think, right, we ship.", [r("right", "")])
        XCTAssertEqual(out, "I think, we ship.")
    }

    func testNewlineEscapeBecomesLineBreakAndSwallowsPunctuation() {
        let out = TextPostProcessor.applyReplacements("Hello. New paragraph. Next part.", [r("new paragraph", "\\n\\n")])
        XCTAssertEqual(out, "Hello.\n\nNext part.")
    }

    func testTabEscapeIsKept() {
        XCTAssertEqual(TextPostProcessor.applyReplacements("a tab key b", [r("tab key", "\\t")]), "a \t b")
    }

    func testReplacementTextWithRegexSpecialCharactersIsLiteral() {
        let out = TextPostProcessor.applyReplacements("price is ten dollars", [r("ten dollars", "$10 (approx.)")])
        XCTAssertEqual(out, "price is $10 (approx.)")
    }

    func testSpokenPhraseWithRegexSpecialCharactersIsLiteral() {
        let out = TextPostProcessor.applyReplacements("use c++ here, not cpp", [r("c++", "C++")])
        XCTAssertEqual(out, "use C++ here, not cpp")
    }

    func testMultipleOccurrencesAllReplaced() {
        XCTAssertEqual(TextPostProcessor.applyReplacements("ok ok ok", [r("ok", "OK")]), "OK OK OK")
    }

    func testEmptyTextAndNoRules() {
        XCTAssertEqual(TextPostProcessor.applyReplacements("", [r("a", "b")]), "")
        XCTAssertEqual(TextPostProcessor.applyReplacements("keep  this", []), "keep  this")
    }

    // MARK: - Vocabulary

    func testVocabularyForcesCasing() {
        let out = TextPostProcessor.applyVocabularyCasing("deploy to kubernetes on my iphone", ["Kubernetes", "iPhone"])
        XCTAssertEqual(out, "deploy to Kubernetes on my iPhone")
    }

    func testVocabularyMultiWordAndWholeWord() {
        let out = TextPostProcessor.applyVocabularyCasing("ask open ai about openair", ["Open AI"])
        XCTAssertEqual(out, "ask Open AI about openair")
    }

    func testNormalizedVocabularyDedupesAndTrims() {
        XCTAssertEqual(TextPostProcessor.normalizedVocabulary([" Rakesh ", "rakesh", "", "WhisperKit"]), ["Rakesh", "WhisperKit"])
    }

    func testWhisperPrompt() {
        XCTAssertNil(TextPostProcessor.whisperPrompt(for: []))
        XCTAssertNil(TextPostProcessor.whisperPrompt(for: ["  "]))
        XCTAssertEqual(TextPostProcessor.whisperPrompt(for: ["Murmur", "WhisperKit"]), " Murmur, WhisperKit.")
    }

    func testWhisperPromptIsCapped() {
        let words = (0..<500).map { "word\($0)" }
        let prompt = TextPostProcessor.whisperPrompt(for: words, maxCharacters: 50)!
        XCTAssertLessThanOrEqual(prompt.count, 52) // leading space + trailing period
        XCTAssertTrue(prompt.hasPrefix(" word0, word1"))
    }

    // MARK: - Style

    func testStandardStyleIsNoOp() {
        XCTAssertEqual(TextPostProcessor.applyStyle("Hello there.", .standard, final: true), "Hello there.")
    }

    func testCasualStripsPeriodAndLowercasesFirstWord() {
        XCTAssertEqual(TextPostProcessor.applyStyle("Sounds good. See you soon.", .casual, final: true),
                       "sounds good. See you soon")
    }

    func testCasualKeepsQuestionAndExclamation() {
        XCTAssertEqual(TextPostProcessor.applyStyle("Are you free?", .casual, final: true), "are you free?")
        XCTAssertEqual(TextPostProcessor.applyStyle("Nice!", .casual, final: true), "nice!")
    }

    func testCasualKeepsEllipsis() {
        XCTAssertEqual(TextPostProcessor.applyStyle("Well...", .casual, final: true), "well...")
    }

    func testCasualKeepsIAcronymsAndNames() {
        XCTAssertEqual(TextPostProcessor.applyStyle("I think so.", .casual, final: true), "I think so")
        XCTAssertEqual(TextPostProcessor.applyStyle("I'm in.", .casual, final: true), "I'm in")
        XCTAssertEqual(TextPostProcessor.applyStyle("API is down.", .casual, final: true), "API is down")
        XCTAssertEqual(TextPostProcessor.applyStyle("iPhone works.", .casual, final: true), "iPhone works")
        XCTAssertEqual(TextPostProcessor.applyStyle("Rakesh said hi.", .casual, final: true, vocabulary: ["Rakesh"]),
                       "Rakesh said hi")
    }

    func testCasualPartialDoesNotTouchPunctuation() {
        XCTAssertEqual(TextPostProcessor.applyStyle("Hello there", .casual, final: false), "hello there")
    }

    func testFormalCapitalizesAndPunctuates() {
        XCTAssertEqual(TextPostProcessor.applyStyle("hi team. i will send it today", .formal, final: true),
                       "Hi team. I will send it today.")
    }

    func testFormalReplacesTrailingCommaWithPeriod() {
        XCTAssertEqual(TextPostProcessor.applyStyle("Thanks,", .formal, final: true), "Thanks.")
    }

    func testFormalLeavesShortSignOffLineAlone() {
        XCTAssertEqual(TextPostProcessor.applyStyle("thanks for the update.\n\nBest regards,", .formal, final: true),
                       "Thanks for the update.\n\nBest regards,")
    }

    func testFormalPartialHasNoTerminalPunctuation() {
        XCTAssertEqual(TextPostProcessor.applyStyle("hi team", .formal, final: false), "Hi team")
    }

    func testAppStyleLookup() {
        let rules = AppStyleRule.defaults
        XCTAssertEqual(AppStyleRule.style(for: "com.tinyspeck.slackmacgap", in: rules), .casual)
        XCTAssertEqual(AppStyleRule.style(for: "com.apple.MobileSMS", in: rules), .casual)
        XCTAssertEqual(AppStyleRule.style(for: "com.apple.mail", in: rules), .formal)
        XCTAssertEqual(AppStyleRule.style(for: "COM.APPLE.MAIL", in: rules), .formal)
        XCTAssertEqual(AppStyleRule.style(for: "com.apple.TextEdit", in: rules), .standard)
        XCTAssertEqual(AppStyleRule.style(for: nil, in: rules), .standard)
    }

    // MARK: - Full pipeline (filler filter → post-processor)

    func testPipelineAfterFillerRemoval() {
        let filtered = FillerFilter(level: .standard, autoCapitalize: true, autoPunctuate: true)
            .clean("um so uh tell rakesh about the the kubernetes thing by the way")
        let processor = TextPostProcessor(
            replacements: [r("by the way", "btw")],
            vocabulary: ["Rakesh", "Kubernetes"],
            style: .casual
        )
        XCTAssertEqual(processor.process(filtered, final: true), "so tell Rakesh about the Kubernetes thing btw")
    }

    func testPipelineFormalMailWithSignOff() {
        let processor = TextPostProcessor(replacements: [r("sign off", "\\n\\nBest,\\nRakesh")], style: .formal)
        XCTAssertEqual(processor.process("thanks for the update. sign off", final: true),
                       "Thanks for the update.\n\nBest,\nRakesh")
    }

    func testProcessEmptyText() {
        XCTAssertEqual(TextPostProcessor(style: .formal).process("", final: true), "")
    }
}
