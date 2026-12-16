import Foundation

struct SocialWhisper: Equatable, Sendable {
    let initials: String
    let text: String
}

extension AppModel {
    var suggestionVoteBoard: SuggestionVoteBoard {
        SuggestionVoteBoard(
            votes: (sharedSpace.suggestionVotes ?? []).filter { $0.isRemoved != true },
            currentMemberID: currentMemberID
        )
    }

    func voteBoard(for audience: WatchingAudience) -> SuggestionVoteBoard {
        audience == .solo
            ? SuggestionVoteBoard(votes: soloVotes, currentMemberID: SharedSpace.localMemberID)
            : suggestionVoteBoard
    }

    func matchingMember(for titleID: MediaTitle.ID) -> SpaceMember? {
        suggestionVoteBoard.otherLikedMemberIDs(for: titleID).compactMap { circleMember(id: $0) }.first
    }

    var hasSharingPartner: Bool {
        sharedSpace.members.contains { !$0.isCurrentUser }
    }

    var otherCircleMembers: [SpaceMember] {
        sharedSpace.members.filter { !$0.isCurrentUser }
    }

    var primaryPartner: SpaceMember? {
        otherCircleMembers.first
    }

    var circleDrops: [CircleDrop] {
        (sharedSpace.circleDrops ?? []).sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
    }

    func circleMember(id: SpaceMember.ID) -> SpaceMember? {
        sharedSpace.members.first { $0.id == id }
    }

    func socialWhisper(for titleID: MediaTitle.ID, audience: WatchingAudience) -> SocialWhisper? {
        guard audience != .solo else { return nil }
        let likedOthers = suggestionVoteBoard.otherLikedMemberIDs(for: titleID)
        if !likedOthers.isEmpty {
            let names = likedOthers.compactMap { circleMember(id: $0)?.name }
            let leadInitials = likedOthers.first
                .flatMap { circleMember(id: $0)?.initials }
                ?? "♡"
            if audience == .couple, let firstName = names.first {
                return SocialWhisper(initials: leadInitials, text: "\(firstName) swiped right")
            }
            if names.count == 1, let firstName = names.first {
                return SocialWhisper(initials: leadInitials, text: "\(firstName) liked this")
            }
            if names.count == 2 {
                return SocialWhisper(initials: leadInitials, text: "\(names[0]) & \(names[1]) liked this")
            }
            return SocialWhisper(initials: leadInitials, text: "\(likedOthers.count) in Circle liked this")
        }

        if let drop = circleDrops.first(where: { $0.titleID == titleID && $0.senderID != currentMemberID }) {
            let trimmed = drop.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = trimmed.isEmpty ? "\(drop.senderName) sent this" : "\(drop.senderName): “\(trimmed)”"
            return SocialWhisper(initials: drop.senderInitials, text: text)
        }
        return nil
    }

    /// The three starter cards for the chat home screen. With a partner connected they
    /// favour picks that suit both tastes.
    var dailySuggestionCards: [DiscoveryAssistantMatch] {
        DiscoveryAssistantEngine.suggestions(
            titles: discoverableTitles,
            selectedProviderIDs: selectedProviderIDs,
            tasteProfiles: sharedSpace.tasteProfiles ?? [],
            count: 3,
            forBothMembers: hasSharingPartner
        )
    }

    /// Ranked titles for the full-screen swipe deck and Apple TV library grid.
    func rankedPicks(
        for audience: WatchingAudience,
        filter: PicksFilterState,
        excludeVoted: Bool,
        searchText: String = ""
    ) -> [MediaTitle] {
        let board = voteBoard(for: audience)
        var seenIDs: Set<MediaTitle.ID> = []
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let remote = !query.isEmpty && query == catalogSearchQuery ? catalogSearchResults : []
        let local = (discoverableTitles + recommendations).filter { title in
            query.isEmpty || title.title.localizedCaseInsensitiveContains(query)
                || title.genres.contains { $0.localizedCaseInsensitiveContains(query) }
                || title.providers.contains { $0.name.localizedCaseInsensitiveContains(query) }
        }
        let pool = (remote + local).filter { seenIDs.insert($0.id).inserted }

        let base = pool.filter { title in
            if excludeVoted, board.myChoice(for: title.id) != nil { return false }
            if excludeVoted, !title.isRecommendationEligible { return false }
            if let kind = filter.kind, title.kind != kind { return false }
            if !filter.runtime.matches(title.runtimeMinutes) { return false }
            if filter.mood != .any, title.mood != filter.mood { return false }
            return true
        }

        let candidates = selectedProviderIDs.isEmpty
            ? base
            : base.filter(isAvailableOnSelectedProviders)
        if !query.isEmpty { return candidates }

        let profiles = audience.prefersSharedTastes ? (sharedSpace.tasteProfiles ?? []) : []
        return candidates.sorted { lhs, rhs in
            let lhsOtherLiked = audience != .solo && !board.otherLikedMemberIDs(for: lhs.id).isEmpty
            let rhsOtherLiked = audience != .solo && !board.otherLikedMemberIDs(for: rhs.id).isEmpty
            if lhsOtherLiked != rhsOtherLiked { return lhsOtherLiked }

            let lhsScore = pickScore(for: lhs, tasteProfiles: profiles)
            let rhsScore = pickScore(for: rhs, tasteProfiles: profiles)
            if lhsScore != rhsScore { return lhsScore > rhsScore }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private func pickScore(for title: MediaTitle, tasteProfiles: [MemberTasteProfile]) -> Double {
        let providerBonus = isAvailableOnSelectedProviders(title) ? 2.5 : 0
        let artworkBonus = title.posterURL != nil ? 1.5 : 0
        let tasteBonus = tasteProfiles.reduce(0.0) { partial, profile in
            let genreOverlap = Set(title.genres.map { $0.lowercased() })
                .intersection(profile.preferredGenres.map { $0.lowercased() })
                .count
            let moodBonus = profile.preferredMoods.contains(title.mood) ? 1.0 : 0
            return partial + Double(genreOverlap) * 1.2 + moodBonus
        }
        return title.rating + providerBonus + artworkBonus + tasteBonus
    }

    /// Records the current member's vote on a title and shares it with the partner / circle.
    /// Changing your mind replaces the earlier vote. The title itself travels with the
    /// vote, so a pick that only exists in search results still renders for the partner.
    func castSuggestionVote(
        _ choice: SuggestionVoteChoice,
        for title: MediaTitle,
        audience: WatchingAudience = .circle,
        at date: Date = .now
    ) {
        if audience == .solo {
            soloVotes.removeAll { $0.titleID == title.id }
            soloVotes.append(SharedSuggestionVote(
                titleID: title.id, memberID: SharedSpace.localMemberID, choice: choice, votedAt: date
            ))
            if choice == .like { _ = ensureTrackableTitleIndex(for: title.id) }
            persist()
            return
        }
        let titleID = title.id
        let memberID = currentMemberID
        var votes = sharedSpace.suggestionVotes ?? []
        let prior = votes.first { $0.titleID == titleID && $0.memberID == memberID }
        votes.removeAll { $0.titleID == titleID && $0.memberID == memberID }
        votes.append(
            SharedSuggestionVote(
                titleID: titleID,
                memberID: memberID,
                choice: choice,
                votedAt: max(date, prior?.votedAt.addingTimeInterval(1) ?? date)
            )
        )
        sharedSpace.suggestionVotes = votes
        storeSharedTitleMetadata(title)
        prepareSharedTitleMetadataForSync()
        persist()
        syncSharedStateSoon()
    }

    /// Removes the current member's vote for a title (used by swipe Undo and grid heart toggle).
    func clearSuggestionVote(for titleID: MediaTitle.ID, audience: WatchingAudience = .circle) {
        if audience == .solo {
            soloVotes.removeAll { $0.titleID == titleID }
            persist()
            return
        }
        let memberID = currentMemberID
        guard var votes = sharedSpace.suggestionVotes,
              let index = votes.firstIndex(where: { $0.titleID == titleID && $0.memberID == memberID }) else { return }
        // CloudKit payload dates have second precision. A rapid undo must still win.
        votes[index].isRemoved = true
        votes[index].votedAt = max(.now, votes[index].votedAt.addingTimeInterval(1))
        sharedSpace.suggestionVotes = votes
        prepareSharedTitleMetadataForSync()
        persist()
        syncSharedStateSoon()
    }

    /// Drops a title with a short human pitch into the partner / close circle feed.
    func dropToCircle(_ title: MediaTitle, note: String, at date: Date = .now) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let sender = currentMember
        let drop = CircleDrop(
            id: UUID().uuidString,
            titleID: title.id,
            senderID: currentMemberID,
            senderName: sender.name,
            senderInitials: AppAccessibility.displayedInitials(sender.initials),
            note: trimmed.isEmpty ? "Watch this tonight?" : trimmed,
            createdAt: date
        )
        var drops = sharedSpace.circleDrops ?? []
        drops.insert(drop, at: 0)
        sharedSpace.circleDrops = drops
        castSuggestionVote(.like, for: title, at: date)
    }

    /// Promotes a matched title into Up Next / Watchlist so the user can start watching immediately.
    func addMatchedTitleToUpNext(_ title: MediaTitle) {
        if let index = ensureTrackableTitleIndex(for: title.id) {
            if titles[index].state == .planned {
                titles[index].state = .watching
            }
            titles[index].personalWatchlist = true
        } else {
            var tracked = title
            tracked.state = .watching
            tracked.personalWatchlist = true
            titles.append(tracked)
        }
        persist()
    }

    /// Moves votes cast before pairing under the current member's real ID.
    func adoptPlaceholderSuggestionVotes() {
        guard let votes = sharedSpace.suggestionVotes, !votes.isEmpty else { return }
        sharedSpace.suggestionVotes = SuggestionVoteReconciler.adoptingPlaceholder(
            votes,
            as: currentMemberID
        )
    }
}
