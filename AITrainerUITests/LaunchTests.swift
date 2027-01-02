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
        XCTAssertTrue(build.label.contains("0.1.0"))
        XCTAssertTrue(build.label.contains("(build 2)"))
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
        let item = app.descendants(matching: .any)
            .matching(identifier: "catalog-A7100100-0000-4000-8000-000000000001").firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 15), "Exercise navigation link must exist")
        item.tap()
        XCTAssertTrue(app.navigationBars["Incline dumbbell press"].waitForExistence(timeout: 15),
                      "Exercise detail must open")
        // SwiftUI LabeledContent can expose a combined accessibility label
        // or a separate value, depending on the iOS version.
        let basis = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS[c] %@ OR value == %@", "Per dumbbell", "Per dumbbell"
        )).firstMatch
        XCTAssertTrue(basis.waitForExistence(timeout: 15), "Detail must report the per-dumbbell load basis")
    }

    func testManualWorkoutRestAndHistoryAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["app-title"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Workout"].tap()
        app.buttons["workout-add"].tap()
        XCTAssertTrue(app.buttons["plan-exercise"].waitForExistence(timeout: 5))
        app.buttons["plan-exercise"].tap()
        app.buttons["Incline dumbbell press"].tap()
        app.buttons["plan-add"].tap()
        app.buttons["workout-start"].tap()
        let reps = app.textFields["set-reps-1"]
        XCTAssertTrue(reps.waitForExistence(timeout: 5))
        reps.tap()
        reps.typeText("10")
        app.buttons["set-confirm-1"].tap()
        XCTAssertTrue(app.buttons["rest-next"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["app-title"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Workout"].tap()
        XCTAssertTrue(app.buttons["rest-next"].waitForExistence(timeout: 5))
        app.buttons["rest-next"].tap()
        let finish = app.buttons["workout-finish"]
        if !finish.isHittable { app.swipeUp() }
        finish.tap()
        app.buttons["Save completed sets"].tap()
        app.buttons["workout-history"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["history-session"].firstMatch.waitForExistence(timeout: 5))
    }
}
