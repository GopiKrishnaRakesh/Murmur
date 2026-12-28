import XCTest

/// UI smoke tests for the Notes & Meetings library window. Launched with
/// `-uitesting`, which points the app at a throwaway temp-file note store (see
/// AppState.transcriptStore) with `seedIfEmpty: false`, so every test starts
/// from a genuinely empty, predictable library — no leftover notes, no welcome
/// note, and nothing written to the user's real data.
final class LibraryUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launchEnvironment["UITEST_WINDOW"] = "transcripts"
        app.launch()
    }

    override func tearDownWithError() throws {
        app.terminate()
    }

    func testLibraryWindowOpensWithEmptyState() {
        XCTAssertTrue(app.windows["Murmur Transcripts"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Select a note, or start a new transcription"].waitForExistence(timeout: 5))
    }

    func testAllFourSidebarTabsAreReachable() {
        XCTAssertTrue(app.windows["Murmur Transcripts"].waitForExistence(timeout: 10))
        for (tabId, emptyMessage) in [
            ("nav-tab-allNotes", "Nothing here yet."),
            ("nav-tab-recordings", "Nothing here yet."),
            ("nav-tab-favorites", "Nothing here yet."),
            ("nav-tab-trash", "Trash is empty."),
        ] {
            let tab = app.buttons[tabId]
            XCTAssertTrue(tab.waitForExistence(timeout: 5), "missing tab \(tabId)")
            tab.tap()
            XCTAssertTrue(app.staticTexts[emptyMessage].waitForExistence(timeout: 5),
                           "tab \(tabId) did not show expected empty message '\(emptyMessage)'")
        }
    }

    func testSearchFieldAcceptsTextInput() {
        XCTAssertTrue(app.windows["Murmur Transcripts"].waitForExistence(timeout: 10))
        let field = app.textFields["search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("quarterly roadmap")
        XCTAssertEqual(field.value as? String, "quarterly roadmap")
    }

    func testNewTranscriptionButtonExistsAndIsHittable() {
        // Intentionally does NOT tap it: starting a real recording needs Screen
        // Recording permission and live audio, which can't be driven headlessly.
        XCTAssertTrue(app.windows["Murmur Transcripts"].waitForExistence(timeout: 10))
        let button = app.buttons["new-transcription-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isHittable)
    }

    func testSettingsFooterLinkOpensSettingsWindow() {
        XCTAssertTrue(app.windows["Murmur Transcripts"].waitForExistence(timeout: 10))
        app.buttons["open-settings-button"].tap()
        XCTAssertTrue(app.windows["Murmur Settings"].waitForExistence(timeout: 10))
    }

    func testTabCountsStartAtZeroWithEmptyStore() {
        XCTAssertTrue(app.windows["Murmur Transcripts"].waitForExistence(timeout: 10))
        // With an empty store, no tab should show a numeric badge at all (the
        // UI only renders a count label when count > 0).
        for tabId in ["nav-tab-allNotes", "nav-tab-recordings", "nav-tab-favorites", "nav-tab-trash"] {
            let tab = app.buttons[tabId]
            XCTAssertTrue(tab.waitForExistence(timeout: 5))
        }
        XCTAssertFalse(app.staticTexts["1"].exists)
    }

    func testTranscribedFileOpensAsANoteWithSubtitles() throws {
        app.terminate()
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("Team call.aiff")
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-o", audio.path, "The launch is on Tuesday."]
        do { try say.run() } catch { throw XCTSkip("can't make the sample recording here: \(error)") }
        say.waitUntilExit()
        app.launchEnvironment["UITEST_FILE"] = audio.path
        app.launch()
        XCTAssertTrue(app.staticTexts["Team call"].firstMatch.waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "value CONTAINS[c] 'Tuesday' OR label CONTAINS[c] 'Tuesday'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["Export Subtitles"].exists)
    }
}
