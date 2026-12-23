import SwiftUI

/// Everything that can make the next page due. Finishing a page changes `isLoading` and `page`,
/// so paging re-arms even when the filters hide every title that page brought in.
struct PagingTrigger: Equatable {
    var isNearBottom: Bool
    var isLoading: Bool
    var hasMore: Bool
    var hasError: Bool
    var page: Int

    var shouldLoad: Bool {
        isNearBottom && !isLoading && hasMore && !hasError
    }
}

extension AppModel {
    /// Paging state for browsing the catalog, shared by the Discovery Wall and the swipe deck.
    func browsePagingTrigger(isNearEnd: Bool) -> PagingTrigger {
        PagingTrigger(
            isNearBottom: isNearEnd,
            isLoading: isLoadingDiscoveryCatalog,
            // Loaded pages, not titles: a page can be valid and still hold nothing in the viewer's language.
            hasMore: hasMoreDiscoveryCatalogTitles && !discoveryCatalogPagination.loadedPages.isEmpty,
            hasError: discoveryCatalogError != nil,
            page: discoveryCatalogPagination.nextPage ?? 0
        )
    }

    func loadNextBrowsePage() async {
        if discoveryCatalogPagination.loadedPages.isEmpty {
            await refreshDiscoveryCatalog()
        } else {
            await loadMoreDiscoveryCatalog()
        }
    }
}

extension View {
    /// Mirrors whether the scroll position is within ~a screen of the content's end.
    func trackingNearBottom(_ isNear: Binding<Bool>) -> some View {
        onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.containerSize.height > geometry.contentSize.height - 900
        } action: { _, near in
            isNear.wrappedValue = near
        }
    }
}

/// Two posters across on iPhone, more on wider screens.
enum PosterGrid {
    static let columns = [GridItem(.adaptive(minimum: 150), spacing: 10)]
}
