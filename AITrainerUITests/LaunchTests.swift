import XCTest

final class LaunchTests: XCTestCase {
    func testLaunchShowsAppTitleAndBuild() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let title = app.staticTexts["app-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(title.label, "Upplus.ai")
        let build = app.staticTexts["build-version"]
        XCTAssertTrue(build.exists)
        XCTAssertTrue(build.label.contains("0.0.1"))
        XCTAssertTrue(build.label.contains("(build 1)"))
    }

    func testGoalPersistsAfterRelaunchAndCatalogNavigation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["app-title"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Goals"].tap()
        app.buttons["goal-new"].tap()
        let save = app.buttons["goal-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.buttons["Archive goal"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["app-title"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Goals"].tap()
        XCTAssertTrue(app.buttons["Archive goal"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Exercises"].tap()
        let item = app.staticTexts["Incline dumbbell press"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        XCTAssertTrue(app.staticTexts["Per dumbbell"].waitForExistence(timeout: 5))
    }
}
