import SwiftUI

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
