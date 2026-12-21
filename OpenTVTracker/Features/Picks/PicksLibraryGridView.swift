import SwiftUI

/// Discovery Wall: edge-to-edge hero banner + 2-column poster grid with 1-tap Recommend to Group.
struct PicksLibraryGridView: View {
    @Environment(AppModel.self) private var model
    let titles: [MediaTitle]
    /// Changes whenever the ranking should be recomputed from scratch (filters, audience,
    /// search, services). Between changes, newly loaded pages only append.
    let orderKey: String
    let audience: WatchingAudience
    @Binding var searchText: String
    @Binding var searchIncludesAllCatalog: Bool
    let onSelectTitle: (MediaTitle) -> Void
    let onRecommend: (MediaTitle) -> Void
    let onMatched: (MediaTitle) -> Void

    private struct OrderSnapshot: Equatable {
        var key: String
        var ids: [MediaTitle.ID]
    }

    @State private var snapshot = OrderSnapshot(key: "", ids: [])
    @State private var nearBottom = true

    /// Ranked titles, kept in the order the viewer first saw them.
    private var orderedTitles: [MediaTitle] {
        StableTitleOrder.merge(
            previous: snapshot.key == orderKey ? snapshot.ids : [],
            ranked: titles
        )
    }

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    fileprivate var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if trimmedSearch.isEmpty, let hero = orderedTitles.first {
                    heroBanner(for: hero)
                } else {
                    Color.clear.frame(height: 108)
                }

                VStack(alignment: .leading, spacing: 14) {
                    searchField

                    HStack(alignment: .firstTextBaseline) {
                        Text(sectionHeading)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                        Spacer()
                        if !trimmedSearch.isEmpty, !model.selectedProviderIDs.isEmpty {
                            Button {
                                searchIncludesAllCatalog.toggle()
                            } label: {
                                Text(searchIncludesAllCatalog ? "All catalog" : "My services")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(searchIncludesAllCatalog ? .black : .white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        searchIncludesAllCatalog ? Color.white : Color.white.opacity(0.14),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("picks.search-catalog-scope")
                        }
                        Text("\(gridTitles.count) titles")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(gridTitles) { title in
                            gridTile(for: title)
                        }
                    }
                    // One sentinel instead of a per-tile trigger: it re-arms after every page,
                    // so a page the filters hide entirely can't stall the scroll. It only
                    // loads while the user is within reach of the bottom, so paging follows
                    // the scroll instead of draining the whole catalog at once.
                    Color.clear
                        .frame(height: 1)
                        .task(id: "\(nearBottom)-\(gridTitles.count)-\(model.discoveryCatalogTitles.count)-\(model.catalogSearchResults.count)") {
                            await loadMoreIfNeeded()
                        }
                    resultFooter
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 108)
            }
        }
        .background(Color.black)
        .ignoresSafeArea(edges: .top)
        .scrollDismissesKeyboard(.interactively)
        .trackingNearBottom($nearBottom)
        .accessibilityIdentifier("picks.library-grid")
        .task(id: trimmedSearch) { await model.searchCatalog(text: trimmedSearch) }
        .onChange(of: OrderSnapshot(key: orderKey, ids: orderedTitles.map(\.id)), initial: true) { _, new in
            snapshot = new
        }
    }

    @ViewBuilder
    private var resultFooter: some View {
        let browsing = trimmedSearch.isEmpty
        let loading = browsing ? model.isLoadingDiscoveryCatalog : model.isSearchingCatalog
        let error = browsing ? model.discoveryCatalogError : model.catalogSearchError
        let hasMore = browsing ? model.hasMoreDiscoveryCatalogTitles : model.hasMoreCatalogResults
        if loading || (browsing && !model.hasLoaded && orderedTitles.isEmpty) {
            ProgressView().frame(maxWidth: .infinity)
        } else if error != nil {
            VStack(spacing: 10) {
                Text(browsing ? "Couldn’t load more picks." : "Couldn’t finish searching the catalog.")
                Button("Try again") { Task { await loadNextPage() } }
                    .actionButton()
            }
            .frame(maxWidth: .infinity)
        } else {
            if orderedTitles.isEmpty {
                emptyState(browsing: browsing)
            }
            if hasMore {
                Button("Load more") { Task { await loadNextPage() } }
                    .actionButton()
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var sectionHeading: String {
        if !trimmedSearch.isEmpty { return "Search results" }
        switch audience {
        case .couple, .circle:
            return "Discover for \(model.activeWatchGroup.name)"
        case .solo:
            return "Discover Solo"
        }
    }

    private var gridTitles: [MediaTitle] {
        guard trimmedSearch.isEmpty else { return orderedTitles }
        return Array(orderedTitles.dropFirst())
    }

    private func heroBanner(for title: MediaTitle) -> some View {
        Button {
            onSelectTitle(title)
        } label: {
            ZStack(alignment: .bottomLeading) {
                BackdropArtwork(title: title, cornerRadius: 0)
                    .frame(height: 410)
                    .frame(maxWidth: .infinity)

                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.5), location: 0),
                        .init(color: .black.opacity(0.05), location: 0.28),
                        .init(color: .black.opacity(0.55), location: 0.72),
                        .init(color: .black, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 5) {
                    Text(heroKicker.uppercased())
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.75))

                    Text(title.title)
                        .font(.system(size: 32, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    Text(heroSubtitle(for: title))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("picks.grid-hero")
    }

    private var heroKicker: String {
        switch audience {
        case .couple, .circle: "Top pick for \(model.activeWatchGroup.name)"
        case .solo: "Top pick tonight"
        }
    }

    private func heroSubtitle(for title: MediaTitle) -> String {
        var parts: [String] = []
        if let provider = title.providers.first { parts.append(provider.name) }
        if let genre = title.genres.first { parts.append(genre) }
        if title.runtimeMinutes > 0 { parts.append("\(title.runtimeMinutes)m") }
        parts.append("★ \(title.rating.formatted(.number.precision(.fractionLength(1))))")
        return parts.joined(separator: " · ")
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField("Search shows, movies, genres", text: $searchText)
                .textFieldStyle(.plain)
                .foregroundStyle(.white)
                .submitLabel(.search)
                .accessibilityIdentifier("picks.grid-search")
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private func gridTile(for title: MediaTitle) -> some View {
        let board = model.voteBoard(for: audience)
        let isLiked = board.myChoice(for: title.id) == .like
        let otherLiked = audience != .solo && !board.otherLikedMemberIDs(for: title.id).isEmpty
        return PicksGridTile(
            title: title,
            isLiked: isLiked,
            partnerInitials: otherLiked ? model.matchingMember(for: title.id).map { AppAccessibility.displayedInitials($0.initials) } : nil,
            onSelect: { onSelectTitle(title) },
            onRecommend: { onRecommend(title) },
            onToggleLike: {
                if isLiked {
                    model.clearSuggestionVote(for: title.id, audience: audience)
                } else {
                    model.castSuggestionVote(.like, for: title, audience: audience)
                    if otherLiked { onMatched(title) }
                }
            }
        )
    }
}

private struct PicksGridTile: View {
    let title: MediaTitle
    let isLiked: Bool
    let partnerInitials: String?
    let onSelect: () -> Void
    let onRecommend: () -> Void
    let onToggleLike: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onSelect) {
                ZStack(alignment: .bottomLeading) {
                    PosterArtwork(title: title, cornerRadius: 14, artworkOnly: true)
                        .aspectRatio(2 / 3, contentMode: .fit)

                    LinearGradient(
                        colors: [.clear, .black.opacity(0.92)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .clipShape(.rect(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(tileSubtitle)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    .padding(10)
                }
            }
            .buttonStyle(.plain)

            if let partnerInitials {
                Text(partnerInitials)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color(white: 0.25), in: Circle())
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(8)
                    .allowsHitTesting(false)
            }

            HStack(spacing: 0) {
                Button(action: onRecommend) {
                    Image(systemName: "paperplane.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Color.black.opacity(0.55), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Recommend \(title.title) to a group")
                .accessibilityIdentifier("picks.grid-recommend.\(title.id)")

                Button(action: onToggleLike) {
                    Image(systemName: isLiked ? "heart.fill" : "heart")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(isLiked ? .black : .white)
                        .frame(width: 30, height: 30)
                        .background(isLiked ? Color.green : Color.black.opacity(0.55), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isLiked ? "Remove like for \(title.title)" : "Like \(title.title)")
            }
            .padding(2)
        }
        .accessibilityIdentifier("picks.grid-tile.\(title.id)")
    }

    private var tileSubtitle: String {
        guard title.runtimeMinutes > 0 else { return title.providers.first?.name ?? title.genres.first ?? "" }
        if let provider = title.providers.first {
            return "\(provider.name) · \(title.runtimeMinutes)m"
        }
        return "\(title.runtimeMinutes)m"
    }
}

extension PicksLibraryGridView {
    @ViewBuilder
    fileprivate func emptyState(browsing: Bool) -> some View {
        if !browsing, !searchIncludesAllCatalog, !model.catalogSearchResults.isEmpty {
            ContentUnavailableView {
                Label("Not on your services", systemImage: "tv.slash")
            } description: {
                Text("“\(trimmedSearch)” matched titles outside your selected services.")
            } actions: {
                Button("Search the whole catalog") { searchIncludesAllCatalog = true }
                    .actionButton()
            }
        } else {
            ContentUnavailableView(
                browsing ? "No matching picks" : "No results for “\(trimmedSearch)”",
                systemImage: "film.stack",
                description: Text("Try clearing a filter or searching another title.")
            )
        }
    }
}

extension PicksLibraryGridView {
    fileprivate func loadMoreIfNeeded() async {
        guard nearBottom else { return }
        if trimmedSearch.isEmpty {
            guard model.hasMoreDiscoveryCatalogTitles, model.discoveryCatalogError == nil,
                  !model.discoveryCatalogTitles.isEmpty else { return }
            await model.loadMoreDiscoveryCatalog()
        } else {
            guard model.catalogSearchError == nil else { return }
            await model.loadMoreCatalogResults(text: trimmedSearch)
        }
    }

    fileprivate func loadNextPage() async {
        if trimmedSearch.isEmpty {
            if model.discoveryCatalogTitles.isEmpty {
                await model.refreshDiscoveryCatalog()
            } else {
                await model.loadMoreDiscoveryCatalog()
            }
        } else if model.catalogSearchPage == 0 {
            await model.searchCatalog(text: trimmedSearch)
        } else {
            await model.loadMoreCatalogResults(text: trimmedSearch)
        }
    }
}
