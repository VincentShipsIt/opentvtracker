import SwiftUI

enum AppTab: Hashable {
    case picks
    case agent
    case circle
    case upNext

    /// Picks (Swipe + Library Grid) is the front door.
    static var launchDefault: AppTab {
        .picks
    }
}

enum AppSpaceMode: String, CaseIterable, Hashable, Identifiable {
    case personal
    case shared

    var id: Self { self }

    var label: String {
        switch self {
        case .personal: "Personal"
        case .shared: "Shared"
        }
    }

    var symbol: String {
        switch self {
        case .personal: "person.fill"
        case .shared: "person.2.fill"
        }
    }

    var accent: Color {
        switch self {
        case .personal: .accentColor
        case .shared: .pink
        }
    }

    var ambientWash: Color {
        switch self {
        case .personal: .indigo
        case .shared: .purple
        }
    }
}

extension EnvironmentValues {
    @Entry var partnerSharingService: any PartnerSharingProviding = PreviewPartnerSharingService()
    @Entry var appSpaceMode: AppSpaceMode = .personal
    @Entry var appSpaceModeSelection: Binding<AppSpaceMode>?
}

extension View {
    func suspendsSpaceSwitchWhenCovered() -> some View { self }
    func spaceModeToolbar() -> some View { self }
}

struct RootTabView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: AppTab = AppTab.launchDefault
    @State private var audience: WatchingAudience = .couple
    @State private var presentsFirstRun = false
    let partnerSharingService: any PartnerSharingProviding

    var body: some View {
        TabView(selection: $selection) {
            Tab("Picks", systemImage: "rectangle.stack.fill", value: .picks) {
                PicksHomeView(audience: $audience, selectedTab: $selection)
                    .accessibilityIdentifier("tab.picks")
            }

            Tab("Agent", systemImage: "sparkles", value: .agent) {
                ChatHomeView(audience: $audience)
                    .accessibilityIdentifier("tab.agent")
            }

            Tab("Circle", systemImage: "person.2.fill", value: .circle) {
                CircleHomeView(audience: $audience, sharingService: partnerSharingService)
                    .accessibilityIdentifier("tab.circle")
            }

            Tab("Up Next", systemImage: "play.fill", value: .upNext) {
                UpNextHomeView(audience: $audience, selectedTab: $selection)
                    .accessibilityIdentifier("tab.upnext")
            }
        }
        .tint(.white)
        .environment(\.partnerSharingService, partnerSharingService)
        .environment(\.appSpaceMode, audience == .solo ? .personal : .shared)
        .fullScreenCover(isPresented: $presentsFirstRun) {
            FirstRunView(partnerSharingService: partnerSharingService)
        }
        .task(id: model.hasLoaded) {
            guard model.hasLoaded, !model.hasCompletedFirstRun else { return }
            presentsFirstRun = true
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    RootTabView(partnerSharingService: PreviewPartnerSharingService())
        .environment(AppModel(store: MemoryLibraryStore(), seed: .sample))
        .environment(\.allowsRemoteArtwork, false)
}
