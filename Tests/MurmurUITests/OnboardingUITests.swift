import XCTest

final class OnboardingUITests: XCTestCase {

    func testOnboardingWindowOpensAndShowsAllThreeSteps() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitesting"]
        app.launchEnvironment["UITEST_WINDOW"] = "onboarding"
        app.launch()
        defer { app.terminate() }

        // Onboarding's NSWindow hides its title bar (titleVisibility = .hidden),
        // so it has no addressable window title — locate it by its content instead.
        XCTAssertTrue(app.staticTexts["Murmur"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Talk. We'll do the typing."].exists)
        XCTAssertTrue(app.staticTexts["Grant Mic Access"].exists)
        XCTAssertTrue(app.staticTexts["Enable Accessibility"].exists)
        XCTAssertTrue(app.staticTexts["Your Hotkey"].exists)
    }
}
