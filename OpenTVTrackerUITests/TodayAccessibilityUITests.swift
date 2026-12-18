import XCTest

@MainActor
final class TodayAccessibilityUITests: XCTestCase {
    private var app: XCUIApplication!

    func testPicksAndUpNextKeepFourTabsAndKeyActionsReachableAtAX5() {
        launchAtAX5()

        let tabBar = app.tabBars.firstMatch
        assertExists(tabBar)
        XCTAssertEqual(tabBar.buttons.count, 4)

        assertExists(app.buttons["picks.layout-toggle"])
        assertExists(app.buttons["picks.filters"])

        tabBar.buttons["Up Next"].tap()
        assertExists(app.buttons["home.up-next-title"])
        assertExists(app.buttons["upnext.settings"])
        assertExists(app.buttons["space-mode-toggle"])
        assertExists(app.buttons["home.upcoming-calendar"])
        assertExists(app.buttons["upnext.library"])
    }

    func testPicksSwitchesBetweenSwipeAndLibraryGridAtDefaultDynamicType() {
        launchAtDefaultDynamicType()

        assertExists(app.descendants(matching: .any)["picks.library-grid"])
        let layoutToggle = app.buttons["picks.layout-toggle"]
        assertExists(layoutToggle)
        layoutToggle.tap()
        assertExists(app.buttons["picks.pass"])
    }

    private func launchAtAX5() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing-core-journeys",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launch()
    }

    private func launchAtDefaultDynamicType() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing-core-journeys"]
        app.launch()
    }

    private func assertExists(
        _ element: XCUIElement,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            element.waitForExistence(timeout: timeout),
            "Expected \(element) to exist",
            file: file,
            line: line
        )
    }
}
