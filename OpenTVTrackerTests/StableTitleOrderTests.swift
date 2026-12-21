import XCTest
@testable import OpenTVTracker

final class StableTitleOrderTests: XCTestCase {
    private func title(_ id: String) throws -> MediaTitle {
        try XCTUnwrap(LibrarySnapshot.sample.titles.first(where: { $0.id == id }))
    }

    func testFirstRankingIsReturnedUnchanged() throws {
        let ranked = [try title("severance"), try title("fallout")]
        let merged = StableTitleOrder.merge(previous: [], ranked: ranked)
        XCTAssertEqual(merged.map(\.id), ["severance", "fallout"])
    }

    func testNewTitlesAreAppendedInsteadOfInsertedInTheMiddle() throws {
        let severance = try title("severance")
        let fallout = try title("fallout")
        let bear = try title("the-bear")

        // A later page re-ranks the bear to the top; shown order must not move.
        let merged = StableTitleOrder.merge(
            previous: ["severance", "fallout"],
            ranked: [bear, severance, fallout]
        )
        XCTAssertEqual(merged.map(\.id), ["severance", "fallout", "the-bear"])
    }

    func testDisappearedTitlesDropOutAndDuplicatesCollapse() throws {
        let severance = try title("severance")
        let bear = try title("the-bear")

        let merged = StableTitleOrder.merge(
            previous: ["fallout", "severance"],
            ranked: [bear, severance, severance]
        )
        XCTAssertEqual(merged.map(\.id), ["severance", "the-bear"])
    }
}
