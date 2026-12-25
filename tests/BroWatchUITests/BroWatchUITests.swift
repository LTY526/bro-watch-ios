import XCTest

final class BroWatchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchApp(appearance: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["BRO_WATCH_TEST_STORE"] = "uitest-\(UUID().uuidString)"
        app.launchEnvironment["BRO_WATCH_APPEARANCE"] = appearance
        app.launch()
        return app
    }

    @MainActor
    func testBootstrapShellRendersInDarkModeAndSwitchesAppearance() {
        let app = launchApp(appearance: "dark")

        XCTAssertTrue(app.descendants(matching: .any)["bootstrap.hero"].waitForExistence(timeout: 5))

        let lightButton = app.buttons["bootstrap.appearance.light"]
        XCTAssertTrue(lightButton.waitForExistence(timeout: 3))
        lightButton.tap()
        XCTAssertTrue(lightButton.isSelected)

        let previewButton = app.buttons["bootstrap.previewSheet"]
        XCTAssertTrue(previewButton.exists)
        previewButton.tap()

        let doneButton = app.buttons["Done"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 3))
        doneButton.tap()

        XCTAssertTrue(app.buttons["bootstrap.appearance.dark"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testBootstrapShellLaunchesCleanlyInLightMode() {
        let app = launchApp(appearance: "light")

        let lightButton = app.buttons["bootstrap.appearance.light"]
        XCTAssertTrue(lightButton.waitForExistence(timeout: 5))
        XCTAssertTrue(lightButton.isSelected)
    }
}
