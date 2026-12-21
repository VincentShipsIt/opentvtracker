import XCTest

final class ChatFrontDoorUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing-core-journeys"]
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    func testPicksTabOffersSwipeAndGridToggle() {
        let grid = app.descendants(matching: .any)["picks.library-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 10), "Expected Discovery Wall grid by default on Picks tab")

        let layoutToggle = app.buttons["picks.layout-toggle"]
        XCTAssertTrue(layoutToggle.waitForExistence(timeout: 10), "Expected layout toggle on Picks tab")
        layoutToggle.tap()
        XCTAssertTrue(app.buttons["picks.pass"].waitForExistence(timeout: 10), "Expected Swipe Deck after toggling layout")
    }

    func testSwipeUndoSurvivesBrowsingTheGrid() {
        let toggle = app.buttons["picks.layout-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.tap()
        let pass = app.buttons["picks.pass"]
        XCTAssertTrue(pass.waitForExistence(timeout: 10))
        let original = pass.label
        pass.tap()
        toggle.tap()
        XCTAssertTrue(app.textFields["picks.grid-search"].waitForExistence(timeout: 5))
        toggle.tap()
        let undo = app.buttons["picks.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        XCTAssertEqual(pass.label, original)
    }

    func testUndoResetsWhenChangingLocalGroups() {
        app.buttons["picks.layout-toggle"].tap()
        app.buttons["picks.pass"].tap()
        let undo = app.buttons["picks.undo"]
        let enabled = NSPredicate(format: "enabled == true")
        let ready = XCTNSPredicateExpectation(predicate: enabled, object: undo)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        app.buttons["space-mode-toggle"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New Watch Group'")).firstMatch.tap()
        let name = app.textFields["groups.name-field"]
        name.tap()
        name.typeText("Friends")
        app.buttons["groups.create-confirm"].tap()
        XCTAssertTrue(app.buttons["space-mode-toggle"].label.contains("Friends"))
        XCTAssertTrue(undo.exists)
        XCTAssertFalse(undo.isEnabled)
    }

    func testUpNextOpensCalendar() {
        app.tabBars.buttons["Up Next"].tap()
        app.buttons["home.upcoming-calendar"].tap()
        XCTAssertTrue(app.navigationBars["Upcoming"].waitForExistence(timeout: 5))
    }

    func testAgentTabOffersTheComposer() {
        let agentTab = app.tabBars.buttons["Agent"]
        XCTAssertTrue(agentTab.waitForExistence(timeout: 10), "Expected an Agent tab in the tab bar")
        agentTab.tap()

        let composer = app.descendants(matching: .any)["assistant.composer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "Expected the chat composer on the Agent tab")
    }

    func testReturnSendsTheAgentPrompt() {
        app.tabBars.buttons["Agent"].tap()
        let composer = app.descendants(matching: .any)["assistant.composer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        let prompt = composer.descendants(matching: .any)
            .matching(NSPredicate(format: "placeholderValue == 'What should we watch?'")).firstMatch
        prompt.tap()
        prompt.typeText("Something funny\n")
        XCTAssertTrue(app.staticTexts["Something funny"].waitForExistence(timeout: 10), "Return should send the prompt")
        XCTAssertFalse(app.buttons["assistant.find-picks"].isEnabled, "The draft should be cleared after sending")
    }
}
