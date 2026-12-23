import SwiftUI
import XCTest
@testable import OpenTVTracker

@MainActor
final class PromptFieldTests: XCTestCase {
    private var sends = 0

    private func change(_ view: PromptTextView, to replacement: String) -> Bool {
        let editor = PromptTextEditor(
            placeholder: "Ask",
            text: .constant(view.text),
            isFocused: .constant(true),
            onReturn: { self.sends += 1 }
        )
        let coordinator = editor.makeCoordinator()
        return coordinator.textView(
            view,
            shouldChangeTextIn: NSRange(location: view.text.utf16.count, length: 0),
            replacementText: replacement
        )
    }

    func testTypedReturnSendsInsteadOfInsertingANewline() {
        let view = PromptTextView()
        view.text = "Something funny"
        XCTAssertFalse(change(view, to: "\n"))
        XCTAssertEqual(sends, 1)
    }

    func testPastedNewlineIsInsertedAndDoesNotSend() {
        let view = PromptTextView()
        view.text = "Something funny"
        view.expectPaste()
        XCTAssertTrue(change(view, to: "\n"))
        XCTAssertEqual(sends, 0)

        // Only the pasted edit is exempt; the next Return sends.
        XCTAssertFalse(change(view, to: "\n"))
        XCTAssertEqual(sends, 1)
    }

    func testTextEndingInANewlineDoesNotSend() {
        let view = PromptTextView()
        XCTAssertTrue(change(view, to: "Something funny\n"))
        XCTAssertEqual(sends, 0)
    }
}
