import XCTest
import AppKit

/// Drives the real, compiled Murmur.app via Accessibility — no LLM/agent in the
/// loop during execution. The app is launched with `-uitesting`, which (see
/// AppDelegate/AppState/Settings) isolates it onto a throwaway UserDefaults
/// suite and a temp-file note store, and opens a specific window deterministically
/// instead of depending on clicking the hard-to-address menu-bar status item.
final class SettingsUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launchEnvironment["UITEST_WINDOW"] = "settings"
        app.launch()
    }

    override func tearDownWithError() throws {
        app.terminate()
    }

    func testSettingsWindowOpensWithAIEngineSelectedByDefault() {
        XCTAssertTrue(app.windows["Murmur Settings"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["AI Engine"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Filler Word Filtering"].exists)
    }

    func testSwitchingToHotkeysTabShowsHotkeyContent() {
        XCTAssertTrue(app.windows["Murmur Settings"].waitForExistence(timeout: 10))
        app.buttons["settings-tab-Hotkeys"].tap()
        XCTAssertTrue(app.staticTexts["Hotkeys"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Dictation toggle"].exists)
        XCTAssertTrue(app.staticTexts["Choose a shortcut"].exists)
    }

    func testSwitchingToPrivacyTabShowsDeveloperContact() {
        XCTAssertTrue(app.windows["Murmur Settings"].waitForExistence(timeout: 10))
        app.buttons["settings-tab-Privacy"].tap()
        XCTAssertTrue(app.staticTexts["Privacy"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Developer"].exists)
        XCTAssertTrue(app.staticTexts["Rakesh Kode"].exists)
        XCTAssertTrue(app.staticTexts["contact@rakeshkode.co.uk"].exists)
    }

    func testSwitchingToGeneralTabShowsToggles() {
        XCTAssertTrue(app.windows["Murmur Settings"].waitForExistence(timeout: 10))
        app.buttons["settings-tab-General"].tap()
        XCTAssertTrue(app.staticTexts["General"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Launch at login"].exists)
        XCTAssertTrue(app.staticTexts["Show live overlay"].exists)
    }

    func testHotkeyPresetSelectionUpdatesDisplayedLabel() {
        XCTAssertTrue(app.windows["Murmur Settings"].waitForExistence(timeout: 10))
        app.buttons["settings-tab-Hotkeys"].tap()
        XCTAssertTrue(app.staticTexts["Dictation toggle"].waitForExistence(timeout: 5))

        let preset = app.buttons["hotkey-preset-⌘⇧D"]
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        preset.tap()

        // The badge next to "Dictation toggle" should now read the new combo.
        XCTAssertTrue(app.staticTexts["⌘⇧D"].waitForExistence(timeout: 5))
    }

    func testToggleShowLiveOverlayDoesNotCrashApp() {
        XCTAssertTrue(app.windows["Murmur Settings"].waitForExistence(timeout: 10))
        app.buttons["settings-tab-General"].tap()
        let toggle = app.switches["toggle-Show live overlay"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let before = toggle.value as? String
        toggle.tap()
        // App must still be alive and the toggle's value must have flipped.
        XCTAssertTrue(app.windows["Murmur Settings"].exists)
        let after = toggle.value as? String
        XCTAssertNotEqual(before, after)
    }

    func testCopyEmailButtonCopiesRealAddressToClipboard() {
        XCTAssertTrue(app.windows["Murmur Settings"].waitForExistence(timeout: 10))
        app.buttons["settings-tab-Privacy"].tap()
        let copyButton = app.buttons["settings-copy-email-button"]
        XCTAssertTrue(copyButton.waitForExistence(timeout: 5))
        copyButton.tap()

        let pasteboard = NSPasteboard.general
        let clipboardText = pasteboard.string(forType: .string)
        XCTAssertEqual(clipboardText, "contact@rakeshkode.co.uk")
    }

    func testVersionLabelIsNotHardcodedStaleString() {
        // Regression test: the sidebar used to hardcode "Version 1.0" even after
        // the app moved to 1.0.1. It must now read the real bundle version and
        // look version-shaped ("Version X.Y[.Z]"), not the stale literal.
        XCTAssertTrue(app.windows["Murmur Settings"].waitForExistence(timeout: 10))
        let versionLabel = app.staticTexts["settings-version-label"]
        XCTAssertTrue(versionLabel.waitForExistence(timeout: 5))
        XCTAssertNotEqual(versionLabel.label, "Version 1.0")
        XCTAssertTrue(versionLabel.label.hasPrefix("Version "))
    }
}
