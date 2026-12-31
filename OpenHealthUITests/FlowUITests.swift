import XCTest

/// Taps through the real app with the mocks, the way a person would.
final class FlowUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testFirstWidgetFromSignedOutToChart() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLocale", "en_US", "-AppleLanguages", "(en)", "-mockSignIn"]
        app.launch()

        app.buttons["Add Widget"].tap()
        XCTAssertTrue(app.staticTexts["Your words, your data"].waitForExistence(timeout: 2))
        app.buttons["Sign in with Apple"].tap()

        let send = app.buttons["Make widget"]
        XCTAssertTrue(send.waitForExistence(timeout: 3))
        XCTAssertFalse(send.isEnabled, "Arrow is disabled while the text is empty")

        let box = app.textViews["Describe your widget"].exists ? app.textViews["Describe your widget"] : app.textFields["Describe your widget"]
        box.tap()
        box.typeText("Track my resting heart rate this month")
        send.tap()

        XCTAssertTrue(app.staticTexts["Making your widget"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Here's your widget"].waitForExistence(timeout: 5))
        app.buttons["Continue"].tap()

        let alert = app.alerts["Mock Health access"]
        XCTAssertTrue(alert.waitForExistence(timeout: 2))
        alert.buttons["Allow"].tap()

        let reading = app.otherElements["Resting heart rate. Reading from Health."]
        let card = app.descendants(matching: .any)["Resting heart rate. Latest, 57 beats per minute. This month, between 54 and 61."]
        XCTAssertTrue(reading.waitForExistence(timeout: 2) || card.exists)
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Edit Summary"].exists)

        // A second widget with the same type skips the permission screen.
        app.buttons["Edit Summary"].tap()
        app.buttons["Add"].tap()
        let box2 = app.textViews["Describe your widget"].exists ? app.textViews["Describe your widget"] : app.textFields["Describe your widget"]
        XCTAssertTrue(box2.waitForExistence(timeout: 2))
        box2.tap()
        box2.typeText("My heart rate again")
        app.buttons["Make widget"].tap()
        XCTAssertTrue(app.staticTexts["Making your widget"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Here's your widget"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "Remove Resting heart rate").count, 2)
    }

    @MainActor
    func testCancelAddsNothing() {
        let app = XCUIApplication()
        app.launchArguments += ["-debugSignedIn", "-mockSignIn"]
        app.launch()

        app.buttons["Add Widget"].tap()
        let box = app.textViews["Describe your widget"].exists ? app.textViews["Describe your widget"] : app.textFields["Describe your widget"]
        XCTAssertTrue(box.waitForExistence(timeout: 2))
        app.buttons["Show my steps today against my goal"].tap()
        app.buttons["Make widget"].tap()
        XCTAssertTrue(app.staticTexts["Making your widget"].waitForExistence(timeout: 2))
        app.buttons["Cancel"].tap()

        XCTAssertTrue(app.staticTexts["No widgets yet"].waitForExistence(timeout: 2))
        sleep(3) // longer than the mock delay: nothing arrives late
        XCTAssertTrue(app.staticTexts["No widgets yet"].exists)
    }
}
