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
        let layoutToggle = app.buttons["picks.layout-toggle"]
        XCTAssertTrue(layoutToggle.waitForExistence(timeout: 10), "Expected layout toggle on Picks tab")
        layoutToggle.tap()

        let grid = app.descendants(matching: .any)["picks.library-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 10), "Expected Apple TV library grid after toggling layout")
    }

    func testAgentTabOffersTheComposer() {
        let agentTab = app.tabBars.buttons["Agent"]
        XCTAssertTrue(agentTab.waitForExistence(timeout: 10), "Expected an Agent tab in the tab bar")
        agentTab.tap()

        let composer = app.descendants(matching: .any)["assistant.composer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "Expected the chat composer on the Agent tab")
    }
}
