import SwiftUI

struct MediaDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.watchingAudience) private var audience
    @Environment(\.partnerSharingService) private var partnerSharingService
    let titleID: MediaTitle.ID
    @State private var presentedTrailer: TrailerPresentation?
    @State private var listPickerTitle: MediaTitle?
    @State private var presentsMoreLikeThis = false
    @State private var showsTrackingEditor = false
    @State private var showsSharedNoteEditor = false
    @State private var showsReminderEditor = false
    @State private var showsPartnerInvitation = false
    @State private var showsCircleDropSheet = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let title {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        hero(title)

                        VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {
                            quickSocialBar(title)
                            story(title)
                            actions(title)
                            MediaRatingSummary(title: title)
                            sourceAttribution(title)
                            availability(title)
                            MediaEpisodeSection(title: title)
                            if title.kind == .movie {
                                TitleCinemaAvailability(title: title)
                            }
                            community(title)
                        }
                        .padding(.horizontal, AppTheme.horizontalPadding)
                        .padding(.top, 16)
                        .padding(.bottom, 120)
                    }
                }
                .ignoresSafeArea(edges: .top)
            } else {
                ContentUnavailableView("Title unavailable", systemImage: "questionmark.folder")
            }
        }
        .navigationTitle(title?.title ?? "Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: titleID) {
            await model.refreshCatalogDetails(for: titleID)
        }
        .sheet(item: $presentedTrailer) { trailer in
            TrailerPlayerView(trailer: trailer)
        }
        .sheet(item: $listPickerTitle) { title in
            AddToListsView(title: title)
        }
        .sheet(isPresented: $showsTrackingEditor) {
            if let title {
                TrackingEditorView(title: title)
            }
        }
        .sheet(isPresented: $showsSharedNoteEditor) {
            if let title { SharedNoteEditorView(title: title) }
        }
        .sheet(isPresented: $showsReminderEditor) {
            if let title {
                TitleReminderEditorView(
                    title: title,
                    leadTime: model.reminderLeadTime(for: title.id)
                )
            }
        }
        .sheet(isPresented: $showsPartnerInvitation) {
            PartnerInvitationView(
                space: model.sharedSpace,
                sharingService: partnerSharingService
            )
        }
        .sheet(isPresented: $showsCircleDropSheet) {
            if let title {
                RecommendToGroupSheet(title: title)
            }
        }
        .navigationDestination(isPresented: $presentsMoreLikeThis) {
            MoreLikeThisView(sourceTitleID: titleID)
        }
        .navigationDestination(for: SeasonEpisodesRoute.self) { route in
            SeasonEpisodesView(route: route)
        }
        .navigationDestination(for: CommunityReview.self) { CommunityReviewDetailView(review: $0) }
        .navigationDestination(for: CommunityReviewsRoute.self) { route in
            CommunityReviewsView(titleID: route.titleID)
        }
    }

    private var title: MediaTitle? { model.mediaTitle(withID: titleID) }

    private func hero(_ title: MediaTitle) -> some View {
        MediaDetailHero(title: title)
    }

    private func quickSocialBar(_ title: MediaTitle) -> some View {
        let isLiked = model.voteBoard(for: audience).myChoice(for: title.id) == .like
        return HStack(spacing: 10) {
            Button {
                if isLiked {
                    model.clearSuggestionVote(for: title.id, audience: audience)
                } else {
                    model.castSuggestionVote(.like, for: title, audience: audience)
                }
            } label: {
                Label(isLiked ? "Liked" : "Like", systemImage: isLiked ? "heart.fill" : "heart")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 46)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("detail.like")

            Button {
                showsCircleDropSheet = true
            } label: {
                Label("Send", systemImage: "paperplane.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 46)
                    .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("detail.send-to-circle")
        }
    }

    private func actions(_ title: MediaTitle) -> some View {
        MediaDetailActions(
            title: title,
            presentedTrailer: $presentedTrailer,
            listPickerTitle: $listPickerTitle,
            presentsMoreLikeThis: $presentsMoreLikeThis,
            showsTrackingEditor: $showsTrackingEditor,
            showsSharedNoteEditor: $showsSharedNoteEditor,
            showsReminderEditor: $showsReminderEditor,
            showsPartnerInvitation: $showsPartnerInvitation
        )
    }

    private func story(_ title: MediaTitle) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "The story")
            Text(title.synopsis)
                .font(.body)
                .lineSpacing(4)
        }
    }

    @ViewBuilder
    private func sourceAttribution(_ title: MediaTitle) -> some View {
        if let sourceURL = SourceLinks.catalog(for: title) {
            Link(destination: sourceURL) {
                Label(
                    "Metadata from \(title.metadataSource?.displayName ?? "the catalog")",
                    systemImage: "arrow.up.right.square"
                )
                .font(.footnote.weight(.semibold))
            }
            .accessibilityHint("Opens the original metadata source")
        }
    }

    @ViewBuilder
    private func availability(_ title: MediaTitle) -> some View {
        if !title.providers.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(
                    title: "Where to watch",
                    subtitle: title.metadataSource == .tmdb
                        ? "Availability varies by region · data by JustWatch"
                        : "Availability reported by \(title.metadataSource?.displayName ?? "the catalog")"
                )
                HorizontalShelf {
                    HStack(spacing: 10) {
                        ForEach(title.providers) { provider in
                            ProviderBadge(provider: provider)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func community(_ title: MediaTitle) -> some View {
        if !title.reviews.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(title: "Community notes", subtitle: "Spoilers stay hidden unless you ask")
                ForEach(Array(title.reviews.prefix(3))) { review in
                    ReviewCard(review: review)
                }

                NavigationLink(value: CommunityReviewsRoute(titleID: title.id)) {
                    Label("See all reviews", systemImage: "text.bubble")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .actionButton()
                .accessibilityHint("Loads more source-attributed community reviews in OpenTV")

                HStack {
                    if let sourceURL = SourceLinks.catalog(for: title) {
                        Link("Open on \(title.metadataSource?.displayName ?? "source")", destination: sourceURL)
                    }
                    Spacer()
                    if let imdbURL = SourceLinks.imdbSearch(title: title.title, year: title.year) {
                        Link("Find on IMDb", destination: imdbURL)
                    }
                }
                .font(.footnote.weight(.semibold))
            }
        }
    }
}

private struct MediaDetailHero: View {
    let title: MediaTitle

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            BackdropArtwork(title: title, cornerRadius: 0)
                .frame(height: 390)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.45), location: 0),
                    .init(color: .clear, location: 0.35),
                    .init(color: .black.opacity(0.75), location: 0.72),
                    .init(color: .black, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text(metaLine)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))

                Text(title.title)
                    .font(.system(size: 32, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(3)

                if let reason = title.recommendationReason, !reason.isEmpty {
                    Text(reason)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, AppTheme.horizontalPadding)
            .padding(.bottom, 16)
        }
        .accessibilityElement(children: .contain)
    }

    private var metaLine: String {
        var parts: [String] = []
        if let provider = title.providers.first { parts.append(provider.name) }
        parts.append(title.displayYear)
        parts.append("★ \(title.rating.formatted(.number.precision(.fractionLength(1))))")
        parts.append("\(title.runtimeMinutes)m")
        if let progress = title.progress { parts.append(progress.label) }
        return parts.joined(separator: " · ")
    }
}

private struct CircleDropEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: MediaTitle
    @State private var note = "Watch this tonight?"

    var body: some View {
        NavigationStack {
            Form {
                Section("Pitch to your circle") {
                    TextField("Add a short note", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                }
                Section {
                    Text("Sending likes \(title.title) and drops it into your Circle tab.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Send \(title.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        model.dropToCircle(title, note: note)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct SharedNoteEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: MediaTitle
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Note for both of you") {
                    TextEditor(text: $text)
                        .frame(minHeight: 140)
                        .accessibilityLabel("Shared note about \(title.title)")
                }
                Section {
                    Text("This note enters the invitation-only partner space. Personal tracking notes remain local.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Shared note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        model.addSharedNote(text, titleID: title.id)
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

enum SourceLinks {
    static func catalog(for title: MediaTitle) -> URL? {
        if let sourceURL = title.sourceURL { return sourceURL }
        guard title.metadataSource == nil || title.metadataSource == .tmdb else { return nil }
        return tmdb(kind: title.kind, catalogID: title.catalogID)
    }

    static func tmdb(kind: MediaKind, catalogID: Int) -> URL? {
        let path = kind == .movie ? "movie" : "tv"
        return URL(string: "https://www.themoviedb.org/\(path)/\(catalogID)")
    }

    static func imdbSearch(title: String, year: Int) -> URL? {
        var components = URLComponents(string: "https://www.imdb.com/find/")
        components?.queryItems = [URLQueryItem(name: "q", value: "\(title) \(year)")]
        return components?.url
    }
}

#Preview {
    NavigationStack {
        MediaDetailView(titleID: "severance")
            .environment(AppModel(store: MemoryLibraryStore(), seed: .sample))
            .environment(\.allowsRemoteArtwork, false)
    }
}
