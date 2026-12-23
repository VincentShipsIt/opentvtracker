import SwiftUI

/// Full-bleed edge-to-edge Tinder × Apple TV swipe deck.
/// Drag right to like/match, drag left to pass, tap anywhere on the poster to open details.
struct PicksSwipeDeckView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let titles: [MediaTitle]
    /// Changes whenever the deck should be re-ranked; otherwise newly loaded titles go underneath.
    let orderKey: String
    @Binding var audience: WatchingAudience
    @Binding var swipeHistory: [MediaTitle.ID]
    let onSelectTitle: (MediaTitle) -> Void
    let onSwitchToGrid: () -> Void
    let onOpenAgent: () -> Void
    let onResetFilters: () -> Void
    let onMatched: (MediaTitle) -> Void

    @State private var dragOffset: CGSize = .zero
    @State private var isAnimatingOut = false
    @State private var snapshot = TitleOrderSnapshot()

    private let swipeThreshold: CGFloat = 105
    /// Load the next catalog page while this many cards are still left to swipe.
    private let refillThreshold = 6

    private var deck: [MediaTitle] { snapshot.ordered(titles, key: orderKey) }

    private var pagingTrigger: PagingTrigger {
        model.browsePagingTrigger(isNearEnd: titles.count < refillThreshold)
    }

    var body: some View {
        let deck = deck
        ZStack {
            Color.black.ignoresSafeArea()

            if let topTitle = deck.first {
                if deck.count > 1 {
                    SwipeDeckPosterView(
                        title: deck[1],
                        whisper: model.socialWhisper(for: deck[1].id, audience: audience)
                    )
                        .scaleEffect(0.96 + min(abs(dragOffset.width) / 1400, 0.04))
                        .opacity(0.65 + min(abs(dragOffset.width) / 350, 0.35))
                        .allowsHitTesting(false)
                }

                SwipeDeckPosterView(
                    title: topTitle,
                    whisper: model.socialWhisper(for: topTitle.id, audience: audience)
                )
                    .overlay { swipeStamps }
                    .offset(x: dragOffset.width, y: dragOffset.height * 0.18)
                    .rotationEffect(.degrees(Double(dragOffset.width) * 0.035))
                    .opacity(isAnimatingOut ? 0 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !isAnimatingOut, abs(dragOffset.width) < 8 else { return }
                        onSelectTitle(topTitle)
                    }
                    .gesture(dragGesture(for: topTitle))
                    .accessibilityIdentifier("picks.top-card")

                bottomControls(for: topTitle)
            } else if model.isLoadingDiscoveryCatalog {
                VStack(spacing: 16) {
                    ProgressView("Finding more picks…")
                        .foregroundStyle(.white)
                    undoLastSwipeButton
                }
            } else {
                emptyDeckState
            }
        }
        .ignoresSafeArea()
        .onChange(of: TitleOrderSnapshot(key: orderKey, ids: deck.map(\.id)), initial: true) { _, new in
            snapshot = new
        }
        .onChange(of: pagingTrigger, initial: true) { _, trigger in
            guard trigger.shouldLoad else { return }
            Task { await model.loadNextBrowsePage() }
        }
    }

    private var swipeStamps: some View {
        ZStack {
            HStack {
                Text("WATCH")
                    .font(.title3.weight(.black))
                    .tracking(1.6)
                    .foregroundStyle(.green)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(.green, lineWidth: 2.5)
                    }
                    .rotationEffect(.degrees(-10))
                    .opacity(dragOffset.width > 16 ? min(Double(dragOffset.width / swipeThreshold), 1) : 0)

                Spacer()

                Text("PASS")
                    .font(.title3.weight(.black))
                    .tracking(1.6)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(.white, lineWidth: 2.5)
                    }
                    .rotationEffect(.degrees(10))
                    .opacity(dragOffset.width < -16 ? min(Double(-dragOffset.width / swipeThreshold), 1) : 0)
            }
            .padding(.horizontal, 24)
            .padding(.top, 126)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }

    private func bottomControls(for title: MediaTitle) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 20) {
                Button {
                    undoLastSwipe()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white.opacity(swipeHistory.isEmpty ? 0.35 : 0.9))
                        .frame(width: 44, height: 44)
                        .background(Color(white: 0.16), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(swipeHistory.isEmpty)
                .accessibilityLabel("Undo last swipe")
                .accessibilityIdentifier("picks.undo")

                Button {
                    triggerSwipe(.pass, for: title)
                } label: {
                    Image(systemName: "xmark")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Color(white: 0.16), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pass on \(title.title)")
                .accessibilityIdentifier("picks.pass")

                Button {
                    triggerSwipe(.like, for: title)
                } label: {
                    Image(systemName: "heart.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 56, height: 56)
                        .background(Color.white, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Like \(title.title)")
                .accessibilityIdentifier("picks.like")
            }
            .padding(.bottom, 106)
        }
    }

    /// Undo for an empty deck, where the round controls are gone.
    @ViewBuilder
    private var undoLastSwipeButton: some View {
        if !swipeHistory.isEmpty {
            Button("Undo last swipe", systemImage: "arrow.uturn.backward", action: undoLastSwipe)
                .actionButton()
                .accessibilityIdentifier("picks.undo")
        }
    }

    private var emptyDeckState: some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles.tv")
                .font(.largeTitle)
                .foregroundStyle(.white.opacity(0.7))
            Text("All caught up")
                .font(.title2.weight(.bold))
                .foregroundStyle(.white)
            Text("Browse the Discovery Wall, ask the Agent, or clear filters for fresh picks.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)

            HStack(spacing: 12) {
                Button("Discovery Wall", action: onSwitchToGrid)
                    .actionButton(prominent: true)
                Button("Ask Agent", action: onOpenAgent)
                    .actionButton()
            }
            if model.discoveryCatalogError != nil {
                Button("Couldn’t load more. Try again", systemImage: "arrow.clockwise") {
                    Task { await model.loadNextBrowsePage() }
                }
                .actionButton()
            }
            undoLastSwipeButton
            Button("Reset filters", action: onResetFilters)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
        .padding(32)
    }

    private func dragGesture(for title: MediaTitle) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                guard !isAnimatingOut else { return }
                dragOffset = value.translation
            }
            .onEnded { value in
                guard !isAnimatingOut else { return }
                let predicted = value.predictedEndTranslation.width
                if value.translation.width > swipeThreshold || predicted > 240 {
                    triggerSwipe(.like, for: title)
                } else if value.translation.width < -swipeThreshold || predicted < -240 {
                    triggerSwipe(.pass, for: title)
                } else {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2)) {
                        dragOffset = .zero
                    }
                }
            }
    }

    private func triggerSwipe(_ choice: SuggestionVoteChoice, for title: MediaTitle) {
        guard !isAnimatingOut else { return }
        let targetX: CGFloat = choice == .like ? 480 : -480
        isAnimatingOut = true
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
            dragOffset = CGSize(width: targetX, height: 24)
        }

        let context = model.swipeContext(for: audience)
        Task { @MainActor in
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard context == model.swipeContext(for: audience) else { return }
            let wasOtherLiked = audience != .solo
                && !model.suggestionVoteBoard.otherLikedMemberIDs(for: title.id).isEmpty
            model.castSuggestionVote(choice, for: title, audience: audience)
            swipeHistory.append(title.id)
            dragOffset = .zero
            isAnimatingOut = false
            if choice == .like && wasOtherLiked {
                onMatched(title)
            }
        }
    }

    private func undoLastSwipe() {
        guard let lastID = swipeHistory.popLast() else { return }
        snapshot.moveToFront(lastID)
        model.clearSuggestionVote(for: lastID, audience: audience)
    }
}

private struct SwipeDeckPosterView: View {
    let title: MediaTitle
    let whisper: SocialWhisper?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            PosterArtwork(title: title, cornerRadius: 0, artworkOnly: true)
                .ignoresSafeArea()

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.55), location: 0.0),
                    .init(color: .black.opacity(0.08), location: 0.22),
                    .init(color: .clear, location: 0.48),
                    .init(color: .black.opacity(0.68), location: 0.72),
                    .init(color: .black.opacity(0.96), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 6) {
                if let whisper {
                    HStack(spacing: 7) {
                        Text(whisper.initials)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color(white: 0.25), in: Circle())
                        Text(whisper.text)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                    }
                }

                Text(title.title)
                    .font(.system(size: 34, weight: .heavy, design: .default))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 2)

                HStack {
                    Text(metadataLine)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    Text("Details")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 192)
            .allowsHitTesting(false)
        }
    }

    private var metadataLine: String {
        var parts: [String] = []
        if let provider = title.providers.first {
            parts.append(provider.name)
        }
        if let genre = title.genres.first {
            parts.append(genre)
        }
        if title.runtimeMinutes > 0 { parts.append("\(title.runtimeMinutes)m") }
        return parts.joined(separator: " · ")
    }
}

struct SwipeContext: Hashable {
    let audience: WatchingAudience
    let groupID: SharedSpace.ID
    let zone: String?
    let owner: String?
    let memberID: SpaceMember.ID
}

extension AppModel {
    func swipeContext(for audience: WatchingAudience) -> SwipeContext {
        let group = sharedSpace
        return SwipeContext(
            audience: audience,
            groupID: group.id,
            zone: group.cloudZoneName,
            owner: group.cloudOwnerName,
            memberID: currentMemberID
        )
    }
}
