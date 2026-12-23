import SwiftUI

/// Primary front door: Discovery Wall with 1-tap toggle to the full-screen Tinder-style swipe deck.
struct PicksHomeView: View {
    @Environment(AppModel.self) private var model
    @Binding var audience: WatchingAudience
    @Binding var selectedTab: AppTab

    @State private var layoutMode: PicksLayoutMode = .grid
    @State private var filter = PicksFilterState()
    @State private var searchText = ""
    @State private var searchIncludesAllCatalog = false
    @State private var showsFilters = false
    @State private var path = NavigationPath()
    /// Clears the floating bar: the status bar on iPhone, plus the tab bar on iPad.
    @State private var topBarClearance: CGFloat = 108
    @State private var swipeHistory: [MediaTitle.ID] = []
    @State private var matchedTitle: MediaTitle?
    @State private var recommendTitle: MediaTitle?

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .top) {
                switch layoutMode {
                case .swipe:
                    PicksSwipeDeckView(
                        titles: model.rankedPicks(for: audience, filter: filter, excludeVoted: true),
                        orderKey: rankingKey,
                        audience: $audience,
                        swipeHistory: $swipeHistory,
                        onSelectTitle: { path.append($0) },
                        onSwitchToGrid: { layoutMode = .grid },
                        onOpenAgent: { selectedTab = .agent },
                        onResetFilters: { filter.reset() },
                        onMatched: { matchedTitle = $0 }
                    )
                    .id(model.swipeContext(for: audience))
                case .grid:
                    PicksLibraryGridView(
                        titles: model.rankedPicks(
                            for: audience,
                            filter: filter,
                            excludeVoted: false,
                            searchText: searchText,
                            restrictToSelectedProviders: searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || !searchIncludesAllCatalog
                        ),
                        orderKey: gridOrderKey,
                        hasMatchesOffServices: hasMatchesOffServices,
                        audience: audience,
                        topBarClearance: topBarClearance,
                        searchText: $searchText,
                        searchIncludesAllCatalog: $searchIncludesAllCatalog,
                        onSelectTitle: { path.append($0) },
                        onRecommend: { recommendTitle = $0 },
                        onMatched: { matchedTitle = $0 }
                    )
                }

                floatingTopBar
            }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top + 64 } action: { topBarClearance = $0 }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MediaTitle.self) { title in
                MediaDetailView(titleID: title.id)
            }
            .sheet(isPresented: $showsFilters) {
                PicksFilterSheet(filter: $filter)
            }
            .sheet(item: $recommendTitle) { title in
                RecommendToGroupSheet(title: title)
            }
            .overlay {
                if let matchedTitle {
                    MatchCelebrationOverlay(
                        title: matchedTitle,
                        partner: model.matchingMember(for: matchedTitle.id),
                        onAddToUpNext: {
                            model.addMatchedTitleToUpNext(matchedTitle)
                            self.matchedTitle = nil
                            selectedTab = .upNext
                        },
                        onKeepBrowsing: {
                            self.matchedTitle = nil
                        }
                    )
                }
            }
            .onChange(of: model.swipeContext(for: audience)) { swipeHistory.removeAll() }
        }
    }

    /// Whether dropping only the services restriction would show something, filters included.
    private var hasMatchesOffServices: Bool {
        guard !searchIncludesAllCatalog,
              !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return !model.rankedPicks(
            for: audience,
            filter: filter,
            excludeVoted: false,
            searchText: searchText,
            restrictToSelectedProviders: false
        ).isEmpty
    }

    /// Identity of the ranking: a change re-ranks from scratch, anything else only appends.
    private var rankingKey: String {
        [
            // Includes the group: switching groups changes the votes and tastes behind the ranking.
            String(describing: model.swipeContext(for: audience)),
            String(describing: filter),
            String(model.hasLoaded),
            model.selectedProviderIDs.map(\.rawValue).sorted().joined(separator: ",")
        ].joined(separator: "|")
    }

    private var gridOrderKey: String {
        [
            rankingKey,
            searchText.trimmingCharacters(in: .whitespacesAndNewlines),
            String(searchIncludesAllCatalog)
        ].joined(separator: "|")
    }

    private var floatingTopBar: some View {
        HStack {
            AudienceMenuButton(audience: $audience)

            Spacer()

            HStack(spacing: 4) {
                OverlayIconButton(
                    systemImage: layoutMode == .swipe ? "square.grid.2x2" : "rectangle.stack",
                    accessibilityLabel: layoutMode == .swipe ? "Switch to Discovery Wall" : "Switch to Swipe Deck",
                    isActive: layoutMode == .grid
                ) {
                    layoutMode = layoutMode == .swipe ? .grid : .swipe
                }
                .accessibilityIdentifier("picks.layout-toggle")

                OverlayIconButton(
                    systemImage: "slider.horizontal.3",
                    accessibilityLabel: "Filters",
                    showsDot: filter.isActive
                ) {
                    showsFilters = true
                }
                .accessibilityIdentifier("picks.filters")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}

private struct MatchCelebrationOverlay: View {
    @Environment(AppModel.self) private var model
    let title: MediaTitle
    let partner: SpaceMember?
    let onAddToUpNext: () -> Void
    let onKeepBrowsing: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.88)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                HStack(spacing: -12) {
                    avatarCircle(
                        AppAccessibility.displayedInitials(model.currentMember.initials),
                        tint: .blue
                    )
                    avatarCircle(
                        AppAccessibility.displayedInitials(partner?.initials ?? "US"),
                        tint: Color(white: 0.25)
                    )
                }

                Text("MATCHED")
                    .font(.caption.weight(.black))
                    .tracking(2)
                    .foregroundStyle(.green)

                Text(title.title)
                    .font(.largeTitle.weight(.heavy))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                Text("You and \(partner?.name ?? "someone in your Circle") both swiped right.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                VStack(spacing: 10) {
                    Button {
                        onAddToUpNext()
                    } label: {
                        Text("Add to Up Next")
                            .font(.headline)
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(.white, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)

                    Button {
                        onKeepBrowsing()
                    } label: {
                        Text("Keep Browsing")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 10)
            }
            .padding(28)
        }
        .accessibilityIdentifier("picks.match-overlay")
    }

    private func avatarCircle(_ initials: String, tint: Color) -> some View {
        Text(initials)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 52, height: 52)
            .background(tint.gradient, in: Circle())
            .overlay { Circle().strokeBorder(.black, lineWidth: 3) }
    }
}
