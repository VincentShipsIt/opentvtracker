import Foundation

struct SocialWhisper: Equatable, Sendable {
    let initials: String
    let text: String
}

extension AppModel {
    var sharedSpace: SharedSpace {
        get {
            sharedSpaces.first(where: { $0.id == activeSharedSpaceID })
                ?? sharedSpaces.first
                ?? LibrarySnapshot.empty.sharedSpace
        }
        set {
            if let index = sharedSpaces.firstIndex(where: { $0.id == newValue.id }) {
                sharedSpaces[index] = newValue
                activeSharedSpaceID = newValue.id
            } else if let activeIndex = sharedSpaces.firstIndex(where: { $0.id == activeSharedSpaceID }) {
                sharedSpaces[activeIndex] = newValue
                activeSharedSpaceID = newValue.id
            } else {
                sharedSpaces.insert(newValue, at: 0)
                activeSharedSpaceID = newValue.id
            }
        }
    }

    var watchGroups: [SharedSpace] { sharedSpaces }
    var activeWatchGroup: SharedSpace { sharedSpace }

    func selectWatchGroup(_ id: SharedSpace.ID) {
        guard sharedSpaces.contains(where: { $0.id == id }) else { return }
        activeSharedSpaceID = id
        persist()
        if sharedSpace.isCloudSharingEnabled { syncSharedStateSoon(for: id) }
    }

    @discardableResult
    func createWatchGroup(named rawName: String) -> SharedSpace {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Watch Group \(sharedSpaces.count + 1)" : trimmed
        let group = SharedSpace(
            id: "group-\(UUID().uuidString.lowercased())",
            name: name,
            members: [currentMember],
            titleIDs: [],
            activity: [],
            isCloudSharingEnabled: false,
            membershipState: .local,
            watchEvents: [],
            tasteProfiles: [],
            reactions: [],
            notes: [],
            conversationDeletions: [],
            isCurrentUserShareOwner: true
        )
        sharedSpaces.append(group)
        activeSharedSpaceID = group.id
        persist()
        return group
    }

    func renameWatchGroup(_ id: SharedSpace.ID, to rawName: String) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = sharedSpaces.firstIndex(where: { $0.id == id }) else { return }
        sharedSpaces[index].name = trimmed
        persist()
        syncSharedStateSoon(for: id)
    }

    func deleteWatchGroup(_ id: SharedSpace.ID) {
        guard sharedSpaces.count > 1, let index = sharedSpaces.firstIndex(where: { $0.id == id }) else { return }
        sharedSpaces.remove(at: index)
        if activeSharedSpaceID == id, let fallback = sharedSpaces.first {
            activeSharedSpaceID = fallback.id
        }
        persist()
    }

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

    /// Ranked titles for the Discovery Wall and full-screen swipe deck.
    func rankedPicks(
        for audience: WatchingAudience,
        filter: PicksFilterState,
        excludeVoted: Bool,
        searchText: String = "",
        restrictToSelectedProviders: Bool = true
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

        let candidates = (!restrictToSelectedProviders || selectedProviderIDs.isEmpty)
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

    /// Drops a title with a short human pitch into the active watch group's feed.
    func dropToCircle(_ title: MediaTitle, note: String, at date: Date = .now) {
        dropToGroup(title, groupID: sharedSpace.id, note: note, at: date)
    }

    /// Drops a title with a short human pitch into a specific watch group's feed and syncs it.
    func dropToGroup(
        _ title: MediaTitle,
        groupID: SharedSpace.ID,
        note: String,
        at date: Date = .now
    ) {
        guard let index = sharedSpaces.firstIndex(where: { $0.id == groupID }) else { return }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let sender = sharedSpaces[index].members.first(where: \.isCurrentUser) ?? currentMember
        let drop = CircleDrop(
            id: UUID().uuidString,
            titleID: title.id,
            senderID: sharedSpaces[index].resolvedCurrentMemberID,
            senderName: sender.name,
            senderInitials: AppAccessibility.displayedInitials(sender.initials),
            note: trimmed.isEmpty ? "Watch this tonight?" : trimmed,
            createdAt: date
        )
        var drops = sharedSpaces[index].circleDrops ?? []
        drops.insert(drop, at: 0)
        sharedSpaces[index].circleDrops = drops

        var metadata = sharedSpaces[index].titleMetadata ?? []
        if let existingMetaIndex = metadata.firstIndex(where: { $0.id == title.id }) {
            metadata[existingMetaIndex] = sharedMetadataCopy(of: title)
        } else {
            metadata.append(sharedMetadataCopy(of: title))
        }
        sharedSpaces[index].titleMetadata = metadata

        let memberID = sharedSpaces[index].resolvedCurrentMemberID
        var votes = sharedSpaces[index].suggestionVotes ?? []
        let prior = votes.first { $0.titleID == title.id && $0.memberID == memberID }
        votes.removeAll { $0.titleID == title.id && $0.memberID == memberID }
        votes.append(
            SharedSuggestionVote(
                titleID: title.id,
                memberID: memberID,
                choice: .like,
                votedAt: max(date, prior?.votedAt.addingTimeInterval(1) ?? date)
            )
        )
        sharedSpaces[index].suggestionVotes = votes

        if groupID == sharedSpace.id {
            prepareSharedTitleMetadataForSync()
        }
        persist()
        syncSharedStateSoon(for: groupID)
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
