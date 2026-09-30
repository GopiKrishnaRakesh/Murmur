import XCTest
@testable import Murmur

final class SettingsTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suiteName = "MurmurSettingsTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testDefaultsMatchDocumentedValues() {
        let s = Settings(defaults: defaults)
        XCTAssertEqual(s.cleanupLevel, .standard)
        XCTAssertEqual(s.insertMode, .paste)
        XCTAssertTrue(s.autoCapitalize)
        XCTAssertTrue(s.autoPunctuate)
        XCTAssertTrue(s.onDeviceOnly)
        XCTAssertTrue(s.showHUD)
        XCTAssertEqual(s.backend, .whisper)
        XCTAssertEqual(s.whisperModel, .base)
        XCTAssertFalse(s.hasCompletedOnboarding)
        XCTAssertEqual(s.ramblingReduction, 50)
    }

    func testEachSettingRoundTripsThroughPersistence() {
        let s1 = Settings(defaults: defaults)
        s1.cleanupLevel = .aggressive
        s1.insertMode = .type
        s1.autoCapitalize = false
        s1.autoPunctuate = false
        s1.onDeviceOnly = false
        s1.showHUD = false
        s1.backend = .appleSpeech
        s1.whisperModel = .small
        s1.hasCompletedOnboarding = true
        s1.ramblingReduction = 80
        s1.hotKeyCode = 42
        s1.hotKeyModifiers = 99

        // A second instance over the SAME suite must read back what was set.
        let s2 = Settings(defaults: defaults)
        XCTAssertEqual(s2.cleanupLevel, .aggressive)
        XCTAssertEqual(s2.insertMode, .type)
        XCTAssertFalse(s2.autoCapitalize)
        XCTAssertFalse(s2.autoPunctuate)
        XCTAssertFalse(s2.onDeviceOnly)
        XCTAssertFalse(s2.showHUD)
        XCTAssertEqual(s2.backend, .appleSpeech)
        XCTAssertEqual(s2.whisperModel, .small)
        XCTAssertTrue(s2.hasCompletedOnboarding)
        XCTAssertEqual(s2.ramblingReduction, 80)
        XCTAssertEqual(s2.hotKeyCode, 42)
        XCTAssertEqual(s2.hotKeyModifiers, 99)
    }

    func testTwoInstancesOverDifferentSuitesDoNotLeak() {
        let otherSuite = "MurmurSettingsTests-other-\(UUID().uuidString)"
        let otherDefaults = UserDefaults(suiteName: otherSuite)!
        defer { otherDefaults.removePersistentDomain(forName: otherSuite) }

        let s1 = Settings(defaults: defaults)
        s1.cleanupLevel = .aggressive

        let s2 = Settings(defaults: otherDefaults)
        XCTAssertEqual(s2.cleanupLevel, .standard, "A different UserDefaults suite must not see the first instance's writes")
    }

    func testInvalidStoredRawValueFallsBackToDefault() {
        // Simulate corrupted/unknown persisted data.
        defaults.set(999, forKey: "cleanupLevel")
        defaults.set("not-a-real-model", forKey: "whisperModel")
        let s = Settings(defaults: defaults)
        XCTAssertEqual(s.cleanupLevel, .standard, "Unknown rawValue must fall back to a safe default, not crash")
        XCTAssertEqual(s.whisperModel, .base)
    }
}
