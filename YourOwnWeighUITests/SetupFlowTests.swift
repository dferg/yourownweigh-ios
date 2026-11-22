import XCTest

/// Walks the real app against a real YourOwnWeigh server. Supply the server in
/// the environment (xcodebuild passes TEST_RUNNER_-prefixed variables):
///   TEST_RUNNER_YOW_TEST_URL, TEST_RUNNER_YOW_TEST_PASSWORD
/// Skipped when they are absent.
final class SetupFlowTests: XCTestCase {
    @MainActor
    func testConnectShowReadingsAndWriteToHealth() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let url = environment["YOW_TEST_URL"], let password = environment["YOW_TEST_PASSWORD"] else {
            throw XCTSkip("No test server configured")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["YOW_TEST_URL"] = url
        app.launchEnvironment["YOW_TEST_PASSWORD"] = password
        app.launch()

        app.buttons["connect"].tap()
        let person = app.buttons.containing(.staticText, identifier: "Alex").firstMatch
        XCTAssertTrue(person.waitForExistence(timeout: 15), "the server's people should be listed")
        person.tap()

        XCTAssertTrue(app.staticTexts["latestWeight"].waitForExistence(timeout: 15), "the latest weight should show")
        attach(app, "summary")

        app.tabBars.buttons["History"].tap()
        attach(app, "history")

        app.tabBars.buttons["Settings"].tap()
        app.switches["healthToggle"].switches.firstMatch.tap()

        // The Health permission sheet is drawn by the system inside the app.
        let turnOnAll = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == 'Turn On All' OR label == 'Turn All On'")
        ).firstMatch
        XCTAssertTrue(turnOnAll.waitForExistence(timeout: 30), "the Health permission sheet should appear")
        attach(app, "health-sheet")
        turnOnAll.tap()
        app.buttons["Allow"].firstMatch.tap()
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 15))
        sleep(2)  // the permission sheet is still sliding away
        attach(app, "settings")
        history.tap()
        let inHealth = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == 'In Apple Health'")
        ).firstMatch
        XCTAssertTrue(inHealth.waitForExistence(timeout: 20), "readings should be marked as written to Health")
        attach(app, "history-after-health")
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
