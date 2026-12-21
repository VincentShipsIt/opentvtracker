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
