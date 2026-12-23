import SwiftUI

/// Clean Apple TV Up Next screen: landscape Continue Watching cards + saved watchlist grid + Settings access.
struct UpNextHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var audience: WatchingAudience
    @Binding var selectedTab: AppTab

    @State private var path = NavigationPath()
    @State private var showsSettings = false
    @State private var showsFullLibrary = false

    private let gridColumns = PosterGrid.columns

    private var watchlistTitles: [MediaTitle] {
        var seen: Set<MediaTitle.ID> = []
        let board = model.voteBoard(for: audience)
        let liked = board.votes
            .filter { $0.memberID == board.currentMemberID && $0.choice == .like }
            .sorted { $0.votedAt > $1.votedAt }
            .compactMap { model.mediaTitle(withID: $0.titleID) }
        let planned = model.titles(in: .planned)
        return (liked + planned).filter { seen.insert($0.id).inserted }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if dynamicTypeSize.isAccessibilitySize {
                        AudienceMenuButton(audience: $audience)
                    }
                    continueWatchingSection

                    if !watchlistTitles.isEmpty {
                        watchlistSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 36)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if !dynamicTypeSize.isAccessibilitySize {
                    ToolbarItem(placement: .topBarLeading) {
                        AudienceMenuButton(audience: $audience)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
                // Narrow bars move the last items into an overflow menu, so Library comes first.
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Library", systemImage: "rectangle.stack") {
                        showsFullLibrary = true
                    }
                    .accessibilityIdentifier("upnext.library")

                    NavigationLink {
                        UpcomingCalendarView()
                    } label: {
                        Label("Upcoming calendar", systemImage: "calendar")
                    }
                    .accessibilityIdentifier("home.upcoming-calendar")

                    Button("Settings", systemImage: "gearshape") {
                        showsSettings = true
                    }
                    .accessibilityIdentifier("upnext.settings")
                }
            }
            .navigationDestination(for: MediaTitle.self) { title in
                MediaDetailView(titleID: title.id)
            }
            .sheet(isPresented: $showsSettings) {
                AppSettingsView()
            }
            .sheet(isPresented: $showsFullLibrary) {
                LibraryView(selectedTab: $selectedTab, showsDismissButton: true)
            }
        }
    }

    private var continueWatchingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Continue Watching")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            if model.upNext.isEmpty {
                VStack(spacing: 12) {
                    Text("Nothing in progress yet")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Swipe right on Picks or browse the Discovery Wall to start watching.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Browse Picks") {
                        selectedTab = .picks
                    }
                    .actionButton(prominent: true)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
            } else {
                ForEach(Array(model.upNext.enumerated()), id: \.element.id) { index, title in
                    continueCard(for: title, isLead: index == 0)
                }
            }
        }
    }

    private func continueCard(for title: MediaTitle, isLead: Bool) -> some View {
        let progress = model.progressSummary(for: title)
        return UpNextContinueCard(
            title: title,
            subtitle: continueSubtitle(for: title, progress: progress),
            progressFraction: progress.fraction,
            isLead: isLead,
            onOpen: { path.append(title) },
            onMarkNext: { model.markNextWatched(title.id) }
        )
    }

    private var watchlistSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Liked & Watchlist")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            LazyVGrid(columns: gridColumns, spacing: 10) {
                ForEach(watchlistTitles) { title in
                    Button {
                        path.append(title)
                    } label: {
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
                                if let provider = title.providers.first {
                                    Text(provider.name)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.7))
                                        .lineLimit(1)
                                }
                            }
                            .padding(10)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func continueSubtitle(for title: MediaTitle, progress: MediaProgressSummary) -> String {
        var parts: [String] = []
        if let provider = title.providers.first { parts.append(provider.name) }
        parts.append(progress.label)
        if model.isShared(title.id), let partner = model.primaryPartner {
            parts.append("With \(partner.name)")
        }
        return parts.joined(separator: " · ")
    }
}

private struct UpNextContinueCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: MediaTitle
    let subtitle: String
    let progressFraction: Double
    let isLead: Bool
    let onOpen: () -> Void
    let onMarkNext: () -> Void

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button(action: onOpen) {
                ZStack(alignment: .bottomLeading) {
                    BackdropArtwork(title: title, cornerRadius: 16)
                        .frame(height: dynamicTypeSize.isAccessibilitySize ? 300 : 176)
                        .frame(maxWidth: .infinity)

                    LinearGradient(
                        colors: [.black.opacity(0.05), .black.opacity(0.9)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .clipShape(.rect(cornerRadius: 16))

                    VStack(alignment: .leading, spacing: 5) {
                        Text(subtitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)

                        Text(title.title)
                            .font(.title2.weight(.heavy))
                            .foregroundStyle(.white)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.24))
                                Capsule()
                                    .fill(.white)
                                    .frame(width: proxy.size.width * progressFraction)
                            }
                        }
                        .frame(height: 3)
                        .padding(.top, 2)
                    }
                    .padding(16)
                    .padding(.trailing, 54)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(isLead ? "home.up-next-title" : "upnext.title.\(title.id)")

            Button(action: onMarkNext) {
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(width: 36, height: 36)
                    .background(.white, in: Circle())
                    .minimumTouchTarget()
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .buttonStyle(.plain)
            .padding(10)
            .accessibilityIdentifier(isLead ? "home.mark-next-watched" : "upnext.mark-next.\(title.id)")
            .accessibilityLabel(title.kind == .movie ? "Mark \(title.title) watched" : "Mark next episode of \(title.title) watched")
        }
    }
}
