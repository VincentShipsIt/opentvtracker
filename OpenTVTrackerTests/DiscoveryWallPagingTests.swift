import SwiftUI
import XCTest
@testable import OpenTVTracker

/// Hosts the real Discovery Wall, because the stall lived in how the view drove the model.
@MainActor
final class DiscoveryWallPagingTests: XCTestCase {
    func testPagingContinuesWhenTheGridChangesDuringARequest() async throws {
        let service = SlowCatalogStub(titles: LibrarySnapshot.sample.titles, lastPage: 5)
        let model = AppModel(store: MemoryLibraryStore(), catalogService: service, seed: .empty)
        await model.refreshDiscoveryCatalog()
        XCTAssertEqual(model.discoveryCatalogPagination.nextPage, 3)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: WallHost().environment(model))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        try await waitUntil { await service.requestedPages.contains(3) }
        let countBefore = WallHost.titles(in: model).count
        model.toggleProvider(StreamingProvider.disneyPlus.id)
        XCTAssertNotEqual(WallHost.titles(in: model).count, countBefore, "The grid must change mid-request")

        try await waitUntil { !model.hasMoreDiscoveryCatalogTitles }
        XCTAssertFalse(model.hasMoreDiscoveryCatalogTitles, "Paging stalled")
        XCTAssertNil(model.discoveryCatalogError)
        let pages = await service.requestedPages
        XCTAssertEqual(pages, [1, 2, 3, 4, 5, 6], "Each page is requested once, in order")
    }

    func testSwipeDeckLoadsMorePagesBeforeItRunsOut() async throws {
        try await assertDeckLoadsEveryPage(firstPagesAreEmpty: false)
    }

    func testSwipeDeckKeepsLoadingWhenTheFirstPagesAreEmpty() async throws {
        try await assertDeckLoadsEveryPage(firstPagesAreEmpty: true)
    }

    private func assertDeckLoadsEveryPage(firstPagesAreEmpty: Bool) async throws {
        let service = SlowCatalogStub(
            titles: LibrarySnapshot.sample.titles,
            lastPage: 5,
            firstPagesAreEmpty: firstPagesAreEmpty
        )
        let model = AppModel(store: MemoryLibraryStore(), catalogService: service, seed: .empty)
        await model.refreshDiscoveryCatalog()

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: DeckHost().environment(model))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        XCTAssertLessThan(DeckHost.titles(in: model).count, 6, "The deck must start nearly empty")
        try await waitUntil { !model.hasMoreDiscoveryCatalogTitles }
        let pages = await service.requestedPages
        XCTAssertEqual(pages, [1, 2, 3, 4, 5, 6])
    }

    func testPageIsOnlyDueNearTheBottomWhileIdleWithMoreToLoad() {
        let due = PagingTrigger(isNearBottom: true, isLoading: false, hasMore: true, hasError: false, page: 3)
        XCTAssertTrue(due.shouldLoad)
        for change in [\PagingTrigger.isLoading, \.hasError] {
            var blocked = due
            blocked[keyPath: change] = true
            XCTAssertFalse(blocked.shouldLoad)
        }
        for change in [\PagingTrigger.isNearBottom, \.hasMore] {
            var blocked = due
            blocked[keyPath: change] = false
            XCTAssertFalse(blocked.shouldLoad)
        }
    }

    private func waitUntil(_ condition: () async -> Bool) async throws {
        for _ in 0..<100 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw WaitTimeout()
    }

    private struct WaitTimeout: Error {}
}

private struct WallHost: View {
    @Environment(AppModel.self) private var model
    @State private var searchText = ""
    @State private var includesAll = false

    static func titles(in model: AppModel) -> [MediaTitle] {
        model.rankedPicks(for: .solo, filter: PicksFilterState(), excludeVoted: false)
    }

    var body: some View {
        PicksLibraryGridView(
            titles: Self.titles(in: model),
            orderKey: "wall",
            hasMatchesOffServices: false,
            audience: .solo,
            searchText: $searchText,
            searchIncludesAllCatalog: $includesAll,
            onSelectTitle: { _ in },
            onRecommend: { _ in },
            onMatched: { _ in }
        )
    }
}

private struct DeckHost: View {
    @Environment(AppModel.self) private var model
    @State private var audience = WatchingAudience.solo
    @State private var history: [MediaTitle.ID] = []

    static func titles(in model: AppModel) -> [MediaTitle] {
        model.rankedPicks(for: .solo, filter: PicksFilterState(), excludeVoted: true)
    }

    var body: some View {
        PicksSwipeDeckView(
            titles: Self.titles(in: model),
            orderKey: "deck",
            audience: $audience,
            swipeHistory: $history,
            onSelectTitle: { _ in },
            onSwitchToGrid: {},
            onOpenAgent: {},
            onResetFilters: {},
            onMatched: { _ in }
        )
    }
}

/// Serves pages 3 and up slowly, and honours cancellation the way `URLSession` does.
private actor SlowCatalogStub: CatalogProviding {
    private let titles: [MediaTitle]
    private let lastPage: Int
    private let firstPagesAreEmpty: Bool
    private(set) var requestedPages: [Int] = []

    init(titles: [MediaTitle], lastPage: Int, firstPagesAreEmpty: Bool = false) {
        self.firstPagesAreEmpty = firstPagesAreEmpty
        self.titles = titles
        self.lastPage = lastPage
    }

    func search(_ query: MediaSearchQuery) async throws -> [MediaTitle] {
        requestedPages.append(query.page)
        guard query.page <= lastPage else { throw CatalogServiceError.notFound }
        let slowPages = lastPage - 2
        guard query.page > 2 else { return firstPagesAreEmpty ? [] : Array(titles.dropLast(slowPages)) }
        try await Task.sleep(for: .milliseconds(400))
        return [titles[titles.count - slowPages + query.page - 3]]
    }

    func title(kind: MediaKind, catalogID: Int, region: StreamingRegion) async throws -> MediaTitle {
        throw CatalogServiceError.notFound
    }
}
