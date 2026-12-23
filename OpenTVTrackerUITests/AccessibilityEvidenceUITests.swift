import XCTest

/// Fourteen deterministic evidence cases. The dispatch workflow runs this suite
/// once on a small iPhone and once on an iPad, yielding the required 7 x 2 x 2
/// matrix without hiding device coverage inside mutable simulator preferences.
final class AccessibilityEvidenceUITests: AccessibilityEvidenceUITestCase {
    func testFirstRunAtDefaultDynamicType() {
        verifyFirstRun(mode: .standard)
    }

    func testFirstRunAtAX5() {
        verifyFirstRun(mode: .ax5)
    }

    func testTodayAtDefaultDynamicType() {
        verifyToday(mode: .standard)
    }

    func testTodayAtAX5() {
        verifyToday(mode: .ax5)
    }

    func testDiscoverSearchAtDefaultDynamicType() {
        verifyDiscoverSearch(mode: .standard)
    }

    func testDiscoverSearchAtAX5() {
        verifyDiscoverSearch(mode: .ax5)
    }

    func testSharedAtDefaultDynamicType() {
        verifyShared(mode: .standard)
    }

    func testSharedAtAX5() {
        verifyShared(mode: .ax5)
    }

    func testLibraryAtDefaultDynamicType() {
        verifyLibrary(mode: .standard)
    }

    func testLibraryAtAX5() {
        verifyLibrary(mode: .ax5)
    }

    func testMediaDetailsAtDefaultDynamicType() {
        verifyMediaDetails(mode: .standard)
    }

    func testMediaDetailsAtAX5() {
        verifyMediaDetails(mode: .ax5)
    }

    func testDiscoveryAssistantAtDefaultDynamicType() {
        verifyDiscoveryAssistant(mode: .standard)
    }

    func testDiscoveryAssistantAtAX5() {
        verifyDiscoveryAssistant(mode: .ax5)
    }

    private func verifyFirstRun(mode: AccessibilityEvidenceDynamicType) {
        launchEvidenceCase(flow: "first-run", mode: mode, seed: .firstRun)

        let continueButton = app.buttons["first-run.continue"]
        assertKeyActionIsReachableAndClear(continueButton)
        continueButton.tap()
        assertKeyActionIsReachableAndClear(continueButton)
        continueButton.tap()

        assertExists(app.staticTexts["Watch together, privately"])
        assertKeyActionIsReachableAndClear(continueButton)
    }

    private func verifyToday(mode: AccessibilityEvidenceDynamicType) {
        launchUpNext(flow: "today", mode: mode)
        assertKeyActionIsReachableAndClear(app.buttons["home.mark-next-watched"])
    }

    private func verifyDiscoverSearch(mode: AccessibilityEvidenceDynamicType) {
        launchEvidenceCase(flow: "discover-search", mode: mode, seed: .coreJourneys)
        let searchField = app.textFields["picks.grid-search"]
        assertKeyActionIsReachableAndClear(searchField)
        searchField.tap()
        searchField.typeText("Test Show\n")
        assertKeyActionIsReachableAndClear(app.buttons["picks.grid-like.ui-test-show"])
    }

    private func verifyShared(mode: AccessibilityEvidenceDynamicType) {
        launchEvidenceCase(flow: "shared", mode: mode, seed: .coreJourneys)
        selectRootTab(named: "Circle")
        assertExists(app.staticTexts["Test couch"])
        assertKeyActionIsReachableAndClear(app.buttons["circle.new-group"])
    }

    private func verifyLibrary(mode: AccessibilityEvidenceDynamicType) {
        launchUpNext(flow: "library", mode: mode)
        app.buttons["upnext.library"].tap()

        let shelfScroller = app.scrollViews.matching(
            NSPredicate(format: "label == %@", "Library shelves")
        ).firstMatch
        assertExists(shelfScroller)
        let pausedShelf = shelfScroller.buttons["library.shelf.paused"]
        for _ in 0..<8 {
            if pausedShelf.frame.maxX > shelfScroller.frame.maxX {
                shelfScroller.swipeLeft(velocity: .slow)
            } else if pausedShelf.frame.minX < shelfScroller.frame.minX {
                shelfScroller.swipeRight(velocity: .slow)
            } else {
                break
            }
        }
        assertKeyActionIsReachableAndClear(pausedShelf, scrollContainer: shelfScroller)
    }

    private func verifyMediaDetails(mode: AccessibilityEvidenceDynamicType) {
        launchUpNext(flow: "media-details", mode: mode)
        app.buttons["home.up-next-title"].tap()

        assertExists(app.navigationBars["Test Show"])
        assertKeyActionIsReachableAndClear(app.buttons["details.primary-action"])
    }

    private func verifyDiscoveryAssistant(mode: AccessibilityEvidenceDynamicType) {
        launchEvidenceCase(flow: "discovery-assistant", mode: mode, seed: .coreJourneys)
        selectRootTab(named: "Agent")

        let prompt = app.textViews["assistant.prompt"]
        assertExists(prompt)
        prompt.tap()
        prompt.typeText("A funny show under 60 minutes")

        let findPicks = app.buttons["assistant.find-picks"]
        assertKeyActionIsReachableAndClear(findPicks)
        XCTAssertGreaterThanOrEqual(findPicks.frame.width, 44, "Expected a 44-point minimum width")
        XCTAssertGreaterThanOrEqual(findPicks.frame.height, 44, "Expected a 44-point minimum height")
        findPicks.tap()

        let reply = app.staticTexts.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "chat.reply.")
        ).firstMatch
        assertEvidenceIsVisibleAndClear(reply)
    }

    private func launchUpNext(flow: String, mode: AccessibilityEvidenceDynamicType) {
        launchEvidenceCase(flow: flow, mode: mode, seed: .coreJourneys)
        selectRootTab(named: "Up Next")
        assertExists(app.buttons["home.up-next-title"])
    }
}
