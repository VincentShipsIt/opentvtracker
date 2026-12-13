import XCTest

final class CoreJourneySmokeUITests: XCTestCase {
    var app: XCUIApplication!

    override func tearDownWithError() throws {
        if testRun?.hasSucceeded == false, let app {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "failure-screenshot"
            screenshot.lifetime = .keepAlways
            add(screenshot)

            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "failure-ui-hierarchy"
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
        }
        app = nil
    }

    func testFirstRunCompletesIntoPopulatedUpNext() {
        launch(with: "-ui-testing-first-run")

        assertExists(app.staticTexts["Choose your services"])
        tapContinue()
        assertExists(app.staticTexts["Seed your Today screen"])
        tapContinue()
        assertExists(app.staticTexts["Watch together, privately"])
        tapContinue()

        app.tabBars.buttons["Up Next"].tap()
        assertExists(app.buttons["home.up-next-title"])
        assertExists(app.staticTexts["Test Show"])
    }

    func testFirstRunSpaceSwitchHintExplainsAudienceMenu() {
        launch(with: "-ui-testing-first-run")
        tapContinue()
        tapContinue()
        assertExists(app.staticTexts["Watch together, privately"])

        let hint = app.descendants(matching: .any)["first-run.space-switch-hint"]
        assertExists(hint)
        let label = hint.label.lowercased()
        XCTAssertFalse(label.contains("swipe"), "Expected first-run copy not to mention swipe")
        XCTAssertTrue(
            label.contains("top left") && label.contains("circle"),
            "Expected first-run copy to explain the top-left Us/Circle/Solo menu"
        )
    }

    func testSearchOpensDetailsAndInAppTrailerFallback() {
        launchCoreJourneys()
        app.tabBars.buttons["Picks"].tap()
        app.buttons["picks.layout-toggle"].tap()

        let searchField = app.textFields["picks.grid-search"]
        assertExists(searchField)
        searchField.tap()
        searchField.typeText("Test Show")

        let result = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Test Show")
        ).firstMatch
        assertExists(result)
        result.tap()

        let trailer = app.buttons["Watch trailer"]
        if !trailer.waitForExistence(timeout: 1) {
            let redesignedTrailer = app.buttons["Trailer"]
            scrollToElement(redesignedTrailer)
            redesignedTrailer.tap()
        } else {
            scrollToElement(trailer)
            trailer.tap()
        }

        assertExists(app.navigationBars["Test Show trailer"])
        assertExists(app.staticTexts["Trailer could not play"])
        assertExists(app.descendants(matching: .any)["Open trailer on YouTube"])
    }

    func testPicksGridBrowsesCatalogWithoutSearching() {
        launchCoreJourneys()
        app.tabBars.buttons["Picks"].tap()
        app.buttons["picks.layout-toggle"].tap()

        let grid = app.descendants(matching: .any)["picks.library-grid"]
        assertExists(grid)
    }

    func testAudienceMenuSwitchesBetweenUsCircleAndSolo() {
        launchCoreJourneys()
        app.tabBars.buttons["Picks"].tap()

        let toggle = app.buttons["space-mode-toggle"]
        assertExists(toggle)
        toggle.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Solo")).firstMatch.tap()
        XCTAssertTrue(toggle.label.contains("Solo"))

        toggle.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Us")).firstMatch.tap()
        XCTAssertTrue(toggle.label.contains("Us"))
    }

    func launchCoreJourneys() {
        launch(with: "-ui-testing-core-journeys")
        app.tabBars.buttons["Up Next"].tap()
        assertExists(app.buttons["home.up-next-title"], timeout: 10)
    }

    private func launch(with argument: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = [argument]
        app.launch()
    }

    private func tapContinue() {
        let button = app.buttons["first-run.continue"]
        assertExists(button)
        button.tap()
    }

    /// A shake is the switch in the hand, but XCUITest cannot generate one, so these drive
    /// the toolbar button that stands for the same action. That button is not a test-only
    /// affordance: it is what carries the switch for anyone who cannot shake the phone, and
    /// the only path VoiceOver has to it.
    func switchToSharedSpace() {
        tapSpaceToggle()
    }

    private func switchToPersonalSpace() {
        tapSpaceToggle()
    }

    private func tapSpaceToggle() {
        let toggle = app.buttons["space-mode-toggle"]
        assertExists(toggle)
        toggle.tap()
    }

    /// A sideways drag across open screen. Nothing should answer it any more — it is kept
    /// as the negative guard for the gesture the shake replaced.
    private func dragAcrossSpaces(from startX: CGFloat, to endX: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: startX, dy: 0.22))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: endX, dy: 0.22))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    func openFirstEpisode() {
        app.buttons["home.up-next-title"].tap()
        openFirstEpisodeFromDetails()
    }

    func openFirstEpisodeFromDetails() {
        let season = app.buttons["season.1"]
        scrollToElement(season)
        let frameBeforeTap = season.frame
        season.tap()

        let episode = app.buttons["episode.1"]
        func labelledSummary() -> String {
            let lines = app.debugDescription.split(separator: "\n").filter {
                $0.contains("identifier:") || $0.contains("label:")
            }
            return String(lines.joined(separator: "\n").prefix(7000))
        }
        XCTAssertTrue(
            episode.waitForExistence(timeout: 5),
            "Season screen did not open. season.1 was at \(frameBeforeTap) in a \(app.windows.firstMatch.frame) window. "
                + "Labelled elements:\n\(labelledSummary())"
        )
        episode.tap()
    }

    /// Library has no segmented control any more: the section switch is an inline picker
    /// inside a single toolbar menu, so reaching History is open-then-choose.
    func openViewingDiary() {
        let sectionMenu = app.buttons["library.section-menu"]
        assertExists(sectionMenu)
        sectionMenu.tap()

        let history = app.buttons["History"]
        assertExists(history)
        history.tap()

        let diary = app.buttons["library.viewing-diary"]
        scrollToElement(diary)
        diary.tap()
    }

    /// Scrolls until the element sits in the middle band of the screen, clear of the
    /// translucent navigation bar and the tab bar, so a tap cannot land on either. The
    /// full-bleed detail hero scrolls under both, and `isHittable` alone passes at the edge.
    func scrollToElement(_ element: XCUIElement) {
        let screenHeight = app.windows.firstMatch.frame.height
        var previousMidY = CGFloat.nan
        for _ in 0..<14 {
            let midY = element.frame.midY
            // The list stopped moving (end of content): settle for whatever is hittable.
            if element.exists, midY == previousMidY { break }
            previousMidY = midY
            if element.exists, element.isHittable, midY > screenHeight * 0.30, midY < screenHeight * 0.70 {
                return
            }
            if element.exists, element.isHittable, midY <= screenHeight * 0.30 {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
        }
        XCTAssertTrue(element.isHittable, "Expected \(element) to become hittable")
    }

    func assertNavigationTitle(
        _ title: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let bar = app.navigationBars[title]
        if bar.waitForExistence(timeout: 5) { return }
        let labeled = app.staticTexts[title]
        XCTAssertTrue(
            labeled.waitForExistence(timeout: 3),
            "Expected navigation title \(title)",
            file: file,
            line: line
        )
    }

    func assertExists(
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

    /// The negative counterpart to `assertExists`, and it has to poll for the same
    /// reason that one does. A removal transition keeps the outgoing view mounted —
    /// and therefore still queryable — for the length of the animation, so a bare
    /// `exists` check taken the instant the incoming view appears can still see it.
    private func assertDisappears(
        _ element: XCUIElement,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: element
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [gone], timeout: timeout),
            .completed,
            "Expected \(element) to go away",
            file: file,
            line: line
        )
    }

    /// Distinct from `assertDisappears`: that one waits for something on screen to leave,
    /// which a never-present element satisfies instantly. This spends the timeout proving
    /// nothing arrived — the only way to assert that a gesture did *not* switch spaces.
    private func assertNeverAppears(
        _ element: XCUIElement,
        timeout: TimeInterval = 3,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertFalse(
            element.waitForExistence(timeout: timeout),
            "Expected \(element) never to appear",
            file: file,
            line: line
        )
    }
}
