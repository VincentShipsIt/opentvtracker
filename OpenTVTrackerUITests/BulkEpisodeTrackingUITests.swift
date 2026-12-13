import XCTest

final class BulkEpisodeTrackingUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing-bulk-watch"]
        app.launch()
        app.tabBars.buttons["Up Next"].tap()
        XCTAssertTrue(app.staticTexts["Test Show"].waitForExistence(timeout: 5))
    }

    override func tearDownWithError() throws {
        app = nil
    }

    func testMarkFullSeasonWatchedAfterConfirmation() {
        openSeason()

        let markAll = app.buttons["season.mark-all-watched"]
        XCTAssertTrue(markAll.waitForExistence(timeout: 3))
        markAll.tap()

        let confirm = app.buttons["Mark season watched"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 2))
        confirm.tap()

        XCTAssertTrue(app.staticTexts["6 watched"].waitForExistence(timeout: 2))
        attachScreenshot(named: "season-watched")
    }

    func testEpisodeSixOffersAndAppliesPreviousEpisodes() {
        openSeason()

        let episodeSix = app.buttons["episode.6"]
        scrollToElement(episodeSix)
        episodeSix.tap()

        let markWatched = app.buttons["episode.mark-watched"]
        XCTAssertTrue(markWatched.waitForExistence(timeout: 2))
        markWatched.tap()

        let markThrough = app.buttons["Episodes 1–6"]
        XCTAssertTrue(markThrough.waitForExistence(timeout: 2))
        attachScreenshot(named: "episode-six-confirmation")
        markThrough.tap()

        XCTAssertTrue(app.buttons["Mark episode unwatched"].waitForExistence(timeout: 2))
    }

    func testRootUsesExactlyFourNativeTabs() {
        let tabBar = app.tabBars.firstMatch

        XCTAssertTrue(tabBar.waitForExistence(timeout: 2))
        XCTAssertEqual(tabBar.buttons.count, 4)
        XCTAssertTrue(tabBar.buttons["Picks"].exists)
        XCTAssertTrue(tabBar.buttons["Agent"].exists)
        XCTAssertTrue(tabBar.buttons["Circle"].exists)
        XCTAssertTrue(tabBar.buttons["Up Next"].exists)
        XCTAssertFalse(tabBar.buttons["Together"].exists)
        XCTAssertFalse(tabBar.buttons["Profile"].exists)
    }

    func testSwitchingTabsPreservesUpNextNavigation() {
        let upNextTitle = app.buttons["home.up-next-title"]
        XCTAssertTrue(upNextTitle.waitForExistence(timeout: 2))
        upNextTitle.tap()
        XCTAssertTrue(app.buttons["season.1"].waitForExistence(timeout: 2))

        app.tabBars.buttons["Agent"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["assistant.composer"].waitForExistence(timeout: 3))

        app.tabBars.buttons["Up Next"].tap()
        XCTAssertTrue(app.buttons["season.1"].waitForExistence(timeout: 2))
    }

    private func openSeason() {
        let upNextTitle = app.buttons["home.up-next-title"]
        XCTAssertTrue(upNextTitle.waitForExistence(timeout: 2))
        upNextTitle.tap()
        let season = app.buttons["season.1"]
        scrollToElement(season)
        let frameBeforeTap = season.frame
        season.tap()
        XCTAssertTrue(
            app.staticTexts["0 watched"].waitForExistence(timeout: 5),
            "Season screen did not open. season.1 was at \(frameBeforeTap) in a \(app.windows.firstMatch.frame) window. "
                + "Labelled elements:\n\(labelledElementSummary())"
        )
    }

    /// Scrolls until the element sits in the middle band of the screen, clear of the
    /// translucent navigation bar and the tab bar, so a tap cannot land on either. The
    /// full-bleed detail hero scrolls under both, and `isHittable` alone passes at the edge.
    private func scrollToElement(_ element: XCUIElement) {
        let screenHeight = app.windows.firstMatch.frame.height
        var previousMidY = CGFloat.nan
        for _ in 0..<12 {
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
        XCTAssertTrue(element.isHittable)
    }

    /// Only the elements a person could identify, so the failure message stays readable.
    private func labelledElementSummary() -> String {
        let lines = app.debugDescription.split(separator: "\n").filter {
            $0.contains("identifier:") || $0.contains("label:")
        }
        return String(lines.joined(separator: "\n").prefix(7000))
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension CoreJourneySmokeUITests {
    func testActivityOpensFromDetailInOneTap() {
        launchCoreJourneys()
        app.buttons["home.up-next-title"].tap()

        let primary = app.buttons["details.primary-action"]
        assertExists(primary)
        XCTAssertTrue(
            primary.label.localizedCaseInsensitiveContains("Mark next watched"),
            "Expected the primary action to stay Mark next watched while episodes remain"
        )

        let activity = app.buttons["details.activity-action"]
        scrollToElement(activity)
        activity.tap()

        assertExists(app.navigationBars["Activity"])
        assertExists(app.descendants(matching: .any)["tracking.status"])
        assertExists(app.descendants(matching: .any)["tracking.rating"])
        assertExists(app.descendants(matching: .any)["tracking.note"])

        app.buttons["Done"].tap()
        let more = app.buttons["More actions for Test Show"]
        scrollToElement(more)
        more.tap()
        XCTAssertFalse(
            app.buttons["Activity and private note"].waitForExistence(timeout: 1),
            "Expected Activity to be one tap, not duplicated in More"
        )
    }

    func testSettingsOpensViewingDiaryWithoutLibrarySectionMenu() {
        launchCoreJourneys()
        app.buttons["upnext.settings"].tap()

        assertExists(app.descendants(matching: .any)["settings.space-switch"])

        let diary = app.buttons["settings.viewing-diary"]
        assertExists(diary)
        diary.tap()

        assertExists(app.navigationBars["Viewing diary"])
        XCTAssertFalse(app.buttons["library.section-menu"].exists)
    }

    func testLibraryHistoryUsesHistoryNavigationTitle() {
        launchCoreJourneys()
        app.buttons["upnext.library"].tap()

        let sectionMenu = app.buttons["library.section-menu"]
        assertExists(sectionMenu)
        assertNavigationTitle("Library")

        sectionMenu.tap()
        let history = app.buttons["History"]
        assertExists(history)
        history.tap()

        assertExists(app.buttons["library.section-menu"])
        assertNavigationTitle("History")
    }

    func testEpisodeTrackingAppearsInPrivateDiary() {
        launchCoreJourneys()
        openFirstEpisode()

        let markWatched = app.buttons["episode.mark-watched"]
        assertExists(markWatched)
        markWatched.tap()
        assertExists(app.buttons["Mark episode unwatched"])

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["upnext.library"].tap()
        openViewingDiary()

        let diaryEntry = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "diary.entry.")
        ).firstMatch
        assertExists(diaryEntry)
        XCTAssertTrue(
            diaryEntry.label.contains("Test Show")
                && diaryEntry.label.contains("S1 E1")
                && diaryEntry.label.contains("Episode 1")
        )
    }

    func testCircleTabOpensPartnerInviteSheet() {
        launchCoreJourneys()
        app.tabBars.buttons["Circle"].tap()

        let invite = app.buttons["circle.invite"]
        assertExists(invite)
        invite.tap()
        assertExists(app.navigationBars["Connect partner"])
        app.buttons["Done"].tap()
    }

    func testRegionPickerKeepsCountryAndCodeOnOneRow() {
        launchCoreJourneys()
        app.buttons["upnext.settings"].tap()
        assertExists(app.navigationBars["Settings"])

        let streamingRegion = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Streaming region")
        ).firstMatch
        scrollLazyElementToHittable(streamingRegion)
        streamingRegion.tap()

        let afghanistan = app.buttons.matching(
            NSPredicate(
                format: "label CONTAINS %@ AND label CONTAINS %@",
                "Afghanistan",
                "AF"
            )
        ).firstMatch
        assertExists(afghanistan)
        XCTAssertLessThan(
            afghanistan.frame.height,
            60,
            "Expected the country name and ISO code to remain on one compact row"
        )
    }

    private func scrollLazyElementToHittable(_ element: XCUIElement) {
        for _ in 0..<10 {
            if element.exists { break }
            nudgeSettingsScroll(upward: true)
        }
        XCTAssertTrue(element.exists, "Expected \(element) to exist after scrolling")
        let navigationBarBottom = app.navigationBars["Settings"].frame.maxY
        for _ in 0..<4 {
            if element.frame.minY >= navigationBarBottom { break }
            nudgeSettingsScroll(upward: false)
        }
        XCTAssertGreaterThanOrEqual(
            element.frame.minY,
            navigationBarBottom,
            "Expected \(element) to clear the Settings navigation bar"
        )
        scrollToElement(element)
    }

    private func nudgeSettingsScroll(upward: Bool) {
        let startY = upward ? 0.72 : 0.38
        let endY = upward ? 0.52 : 0.58
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: endY))
        start.press(forDuration: 0.05, thenDragTo: end)
    }
}
