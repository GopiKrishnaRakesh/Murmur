import XCTest
@testable import Murmur

final class DictationHistoryStoreTests: XCTestCase {

    private var url: URL!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmur-history-test-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
    }

    private func makeStore() -> DictationHistoryStore {
        DictationHistoryStore(fileURL: url, now: { [unowned self] in self.clock })
    }

    func testAddStoresTextTimeAndAppNewestFirst() {
        let s = makeStore()
        s.add("first", appName: "Slack", bundleID: "com.tinyspeck.slackmacgap")
        clock += 60
        s.add("second", appName: "Mail", bundleID: "com.apple.mail")
        XCTAssertEqual(s.entries.map(\.text), ["second", "first"])
        XCTAssertEqual(s.entries.last?.appName, "Slack")
        XCTAssertEqual(s.entries.last?.bundleID, "com.tinyspeck.slackmacgap")
        XCTAssertEqual(s.entries.first?.date, clock)
    }

    func testBlankDictationIsNotSaved() {
        let s = makeStore()
        XCTAssertNil(s.add("   \n", appName: nil, bundleID: nil))
        XCTAssertTrue(s.entries.isEmpty)
    }

    func testPersistsAcrossInstances() {
        let s = makeStore()
        s.add("hello world", appName: "Notes", bundleID: "com.apple.Notes")
        let reloaded = makeStore()
        XCTAssertEqual(reloaded.entries.map(\.text), ["hello world"])
        XCTAssertEqual(reloaded.entries.first?.appName, "Notes")
    }

    func testSearchIsCaseAndDiacriticInsensitiveAndMatchesAppName() {
        let s = makeStore()
        s.add("Meet at the Café tomorrow", appName: "Messages", bundleID: nil)
        s.add("Quarterly report draft", appName: "Mail", bundleID: nil)
        XCTAssertEqual(s.search("cafe").map(\.text), ["Meet at the Café tomorrow"])
        XCTAssertEqual(s.search("MAIL").map(\.text), ["Quarterly report draft"])
        XCTAssertEqual(s.search("report mail").count, 1)
        XCTAssertEqual(s.search("report slack").count, 0)
        XCTAssertEqual(s.search("  ").count, 2)
    }

    func testDeleteAndDeleteAll() {
        let s = makeStore()
        let a = s.add("a", appName: nil, bundleID: nil)!
        s.add("b", appName: nil, bundleID: nil)
        s.delete(ids: [a.id])
        XCTAssertEqual(s.entries.map(\.text), ["b"])
        XCTAssertEqual(makeStore().entries.map(\.text), ["b"])
        s.deleteAll()
        XCTAssertTrue(s.entries.isEmpty)
        XCTAssertTrue(makeStore().entries.isEmpty)
    }

    func testPurgeExpiresOldEntries() {
        let s = makeStore()
        s.add("old", appName: nil, bundleID: nil)
        clock += 10 * 86_400
        s.add("new", appName: nil, bundleID: nil)
        XCTAssertEqual(s.purge(olderThanDays: 7), 1)
        XCTAssertEqual(s.entries.map(\.text), ["new"])
        XCTAssertEqual(makeStore().entries.map(\.text), ["new"])
    }

    func testPurgeWithZeroDaysKeepsEverything() {
        let s = makeStore()
        s.add("ancient", appName: nil, bundleID: nil)
        clock += 1_000 * 86_400
        XCTAssertEqual(s.purge(olderThanDays: 0), 0)
        XCTAssertEqual(s.entries.count, 1)
    }

    // MARK: - Settings for 1.1.0

    func testNewSettingsDefaultsAndRoundTrip() {
        let suite = "MurmurV11Settings-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }

        let s = Settings(defaults: d)
        XCTAssertEqual(s.customVocabulary, [])
        XCTAssertEqual(s.replacements, [])
        XCTAssertTrue(s.appStylesEnabled)
        XCTAssertEqual(s.appStyleRules, AppStyleRule.defaults)
        XCTAssertTrue(s.historyEnabled)
        XCTAssertEqual(s.historyRetentionDays, 30)

        let rule = TextReplacement(spoken: "my email", written: "me@example.com")
        s.customVocabulary = ["Rakesh", "WhisperKit"]
        s.replacements = [rule]
        s.appStyleRules = [AppStyleRule(bundleID: "com.apple.TextEdit", appName: "TextEdit", style: .formal)]
        s.appStylesEnabled = false
        s.historyEnabled = false
        s.historyRetentionDays = -5

        let s2 = Settings(defaults: d)
        XCTAssertEqual(s2.customVocabulary, ["Rakesh", "WhisperKit"])
        XCTAssertEqual(s2.replacements, [rule])
        XCTAssertEqual(s2.appStyleRules.first?.style, .formal)
        XCTAssertFalse(s2.appStylesEnabled)
        XCTAssertFalse(s2.historyEnabled)
        XCTAssertEqual(s2.historyRetentionDays, 0)
    }
}
