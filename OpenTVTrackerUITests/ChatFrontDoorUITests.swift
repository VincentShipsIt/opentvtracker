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
}
