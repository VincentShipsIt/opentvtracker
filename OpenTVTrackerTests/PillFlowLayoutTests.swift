import SwiftUI
import XCTest
@testable import OpenTVTracker

@MainActor
final class PillFlowLayoutTests: XCTestCase {
    func testAPillWiderThanTheRowWrapsInsideIt() {
        var widths: [CGFloat] = []
        let row = PillFlowLayout(spacing: 8) {
            Text("A streaming service with a very long name")
                .font(.system(size: 50))
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths.append($0) }
        }
        let host = UIHostingController(rootView: row.frame(width: 300))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 800))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        RunLoop.main.run(until: .now + 0.2)

        XCTAssertFalse(widths.isEmpty)
        XCTAssertLessThanOrEqual(widths.max() ?? .infinity, 300)
    }
}
