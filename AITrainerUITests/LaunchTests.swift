import XCTest

final class LaunchTests: XCTestCase {
    func testLaunchShowsAppTitleAndBuild() {
        continueAfterFailure = false

        let app = XCUIApplication()
        app.launch()

        let title = app.staticTexts["app-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(title.label, "AI Personal Trainer")

        let build = app.staticTexts["build-version"]
        XCTAssertTrue(build.exists)
        XCTAssertTrue(build.label.contains("0.0"))
        XCTAssertTrue(build.label.contains("(build 1)"))
    }
}
