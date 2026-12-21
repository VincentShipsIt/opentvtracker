import XCTest
@testable import OpenTVTracker

@MainActor
final class AssistantComposerReturnTests: XCTestCase {
    func testReturnSends() {
        XCTAssertTrue(AssistantComposer.isReturnKey(from: "Something funny", to: "Something funny\n"))
        XCTAssertTrue(AssistantComposer.isReturnKey(from: "Something funy", to: "Something funny\n"))
        XCTAssertTrue(AssistantComposer.isReturnKey(from: "Funny\nshort", to: "Funny\nshort\n"))
    }

    func testPastedTextEndingInANewlineStaysInTheField() {
        XCTAssertFalse(AssistantComposer.isReturnKey(from: "", to: "Something funny\nUnder 40 minutes\n"))
        XCTAssertFalse(AssistantComposer.isReturnKey(from: "", to: "Something funny\n"))
        XCTAssertFalse(AssistantComposer.isReturnKey(from: "Tonight: ", to: "Tonight: something funny\n"))
    }

    func testTextPastedOverASelectionStaysInTheField() {
        XCTAssertFalse(AssistantComposer.isReturnKey(from: "Tonight", to: "Funny\n"))
        XCTAssertFalse(AssistantComposer.isReturnKey(from: "Something funny", to: "Something scary\n"))
        XCTAssertTrue(AssistantComposer.isReturnKey(from: "I recieve", to: "I receive\n"))
    }

    func testEditingBackToATrailingNewlineDoesNotSend() {
        XCTAssertFalse(AssistantComposer.isReturnKey(from: "Funny\n ", to: "Funny\n"))
        XCTAssertFalse(AssistantComposer.isReturnKey(from: "Funny\nshort", to: "Funny\n"))
    }
}
