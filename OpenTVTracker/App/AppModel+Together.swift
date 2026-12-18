import CloudKit
import Foundation

enum TogetherConnectionPhase: Hashable, Sendable {
    case unconnected
    case waitingForPartner
    case connected
    case revoked
    case expired
    case left
}

extension AppModel {
    var currentMember: SpaceMember {
        sharedSpace.members.first(where: \.isCurrentUser)
            ?? SpaceMember(id: "local-user", name: "You", initials: "YOU", isCurrentUser: true)
    }

    var togetherConnectionPhase: TogetherConnectionPhase {
        switch sharedSpace.resolvedMembershipState {
        case .local: .unconnected
        case .pending: .waitingForPartner
        case .accepted: .connected
        case .revoked: .revoked
        case .expired: .expired
        case .left: .left
        }
    }

    var togetherActivity: [SharedActivity] {
        let currentMemberID = sharedSpace.resolvedCurrentMemberID
        return sharedSpace.activity.filter { activity in
            activity.memberID != currentMemberID
                || activity.description.localizedCaseInsensitiveContains(" together")
                || activity.description.lowercased().hasPrefix("added ")
        }
    }

    @discardableResult
    func addActivity(
        description: String,
        titleID: MediaTitle.ID? = nil,
        symbol: String = "checkmark",
        kind: SharedActivityKind = .general,
        occurredAt: Date = .now,
        watchEventID: SharedWatchEvent.ID? = nil,
        season: Int? = nil,
        episode: Int? = nil
    ) -> SharedActivity {
        let currentMember = sharedSpace.members.first(where: \.isCurrentUser)
        let activity = SharedActivity(
            id: UUID().uuidString,
            memberID: currentMember?.id ?? SharedSpace.localMemberID,
            description: description.trimmingCharacters(in: .whitespaces),
            relativeDate: "Now",
            symbol: symbol,
            titleID: titleID,
            kind: kind,
            occurredAt: occurredAt,
            watchEventID: watchEventID,
            season: season,
            episode: episode
        )
        sharedSpace.activity.insert(activity, at: 0)
        return activity
    }

    func toggleTogether(_ id: MediaTitle.ID) {
        if let index = sharedSpace.titleIDs.firstIndex(of: id) {
            sharedSpace.titleIDs.remove(at: index)
            sharedSpace.titleMetadata?.removeAll { $0.id == id }
        } else {
            // Adding to Our list is invitation-only. Removal still works if the title is
            // already shared so a leftover membership cannot trap a title on the list.
            guard sharedSpace.resolvedMembershipState == .accepted else { return }
            guard let titleIndex = trackableTitleIndex(for: id) else { return }
            let title = titles[titleIndex]
            sharedSpace.titleIDs.append(id)
            storeSharedTitleMetadata(title)
            addActivity(description: "added \(title.title)", titleID: title.id, symbol: "plus")
        }
        persist()
        syncSharedStateSoon()
    }

    func setSharedMembershipState(_ state: SharedMembershipState, for spaceID: SharedSpace.ID) {
        guard let index = sharedSpaces.firstIndex(where: { $0.id == spaceID }) else { return }
        let wasSharing = sharedSpaces[index].isCloudSharingEnabled
        let context = cloudSyncContext(for: sharedSpaces[index])
        sharedSpaces[index].membershipState = state
        sharedSpaces[index].isCloudSharingEnabled = state == .pending || state == .accepted
        if state == .revoked || state == .left {
            // A former partner's votes and circle drops must not resurface in the next shared space.
            sharedSpaces[index].suggestionVotes = nil
            sharedSpaces[index].circleDrops = nil
        }
        persist()
        if sharedSpaces[index].isCloudSharingEnabled {
            syncSharedStateSoon(for: spaceID)
        } else if wasSharing {
            Task {
                await CloudKitSyncCoordinator.shared.purge(zoneID: context.zoneID, scope: context.scope)
            }
        }
    }

    func markPartnerShareCreated() {
        let zoneID = CloudKitPartnerSharingService.zoneID(for: sharedSpace.id)
        sharedSpace.cloudZoneName = zoneID.zoneName
        sharedSpace.cloudOwnerName = zoneID.ownerName
        sharedSpace.isCurrentUserShareOwner = true
        if sharedSpace.resolvedMembershipState != .accepted {
            sharedSpace.membershipState = .pending
        }
        sharedSpace.isCloudSharingEnabled = true
        persist()
        Task { await partnerActivityNotifier.requestAuthorization() }
    }

    func markPartnerReinvitationRequired(for zoneID: CKRecordZone.ID) {
        guard let index = sharedSpaces.firstIndex(where: {
            $0.isCloudSharingEnabled && $0.isCurrentUserShareOwner == true && cloudSyncContext(for: $0).zoneID == zoneID
        }) else { return }
        sharedSpaces[index].membershipState = .expired
        persist()
    }

    func acceptPartnerShare(_ location: PartnerShareLocation) {
        let member = PartnerDeviceIdentity.currentMember
        if let existingIndex = sharedSpaces.firstIndex(where: {
            $0.cloudZoneName == location.zoneName && $0.cloudOwnerName == location.ownerName
        }) {
            sharedSpaces[existingIndex] = sharedSpaces[existingIndex].joining(location, as: member)
            activeSharedSpaceID = sharedSpaces[existingIndex].id
        } else if !sharedSpace.isCloudSharingEnabled,
                  (sharedSpace.circleDrops ?? []).isEmpty,
                  (sharedSpace.suggestionVotes ?? []).isEmpty,
                  sharedSpace.titleIDs.isEmpty {
            sharedSpace = sharedSpace.joining(location, as: member)
        } else {
            let joined = SharedSpace(
                id: "group-\(UUID().uuidString.lowercased())",
                name: "Shared Group",
                members: [member],
                titleIDs: [],
                activity: [],
                isCloudSharingEnabled: true,
                membershipState: .accepted,
                watchEvents: [],
                tasteProfiles: [],
                reactions: [],
                notes: [],
                conversationDeletions: [],
                isCurrentUserShareOwner: false
            ).joining(location, as: member)
            sharedSpaces.append(joined)
            activeSharedSpaceID = joined.id
        }
        let targetID = activeSharedSpaceID
        persist()
        Task {
            await flushPendingPersistence()
            await startCloudSyncIfNeeded()
            await partnerActivityNotifier.requestAuthorization()
            syncSharedStateSoon(for: targetID)
        }
    }

    func markWatchedTogether(_ id: MediaTitle.ID) {
        guard let index = trackableTitleIndex(for: id) else { return }
        let watchedAt = Date.now
        let isRewatch = titles[index].kind == .movie && titles[index].state == .completed
        if titles[index].kind == .movie {
            titles[index].state = .completed
            titles[index].personalWatchlist = false
        } else if let next = nextUnwatchedEpisode(for: titles[index]) {
            markEpisodeWatchedTogether(titleID: id, season: next.season, episode: next.episode)
            return
        } else if var progress = titles[index].progress {
            guard progress.episode < progress.totalEpisodes else { return }
            progress.episode = min(progress.episode + 1, progress.totalEpisodes)
            titles[index].progress = progress
            titles[index].state = progress.episode == progress.totalEpisodes
                ? finishedState(for: titles[index])
                : .watching
        } else {
            return
        }
        titles[index].lastWatchedAt = watchedAt
        if titles[index].kind == .movie {
            if isRewatch {
                titles[index].rewatchCount = LibraryImportLimits.incrementedRewatchCount(
                    titles[index].completedRewatches
                )
            }
            appendDiaryWatch(title: titles[index], watchedAt: watchedAt, isRewatch: isRewatch)
        }
        let currentMemberID = sharedSpace.resolvedCurrentMemberID
        let watchEventKind: WatchEventKind = isRewatch ? .rewatch : .watchedTogether
        var conversationWatchEvent: SharedWatchEvent?
        for member in sharedSpace.members {
            let event = appendWatchEvent(
                title: titles[index],
                kind: watchEventKind,
                memberID: member.id,
                occurredAt: watchedAt
            )
            if member.id == currentMemberID || conversationWatchEvent == nil {
                conversationWatchEvent = event
            }
        }
        addActivity(
            description: "watched \(titles[index].title) together",
            titleID: titles[index].id,
            kind: .watchedTogether,
            watchEventID: conversationWatchEvent?.id
        )
        persist()
        syncSharedStateSoon()
    }

    func isShared(_ id: MediaTitle.ID) -> Bool {
        sharedSpace.titleIDs.contains(id)
    }

    func togetherMemberProgressSummary(
        for title: MediaTitle,
        memberID: SpaceMember.ID
    ) -> MediaProgressSummary {
        let allEvents = sharedSpace.watchEvents ?? []
        let supersededEventIDs = Set(allEvents.compactMap { event in
            event.kind == .correction ? event.supersedesEventID : nil
        })
        let watchedEvents = allEvents.filter { event in
            event.titleID == title.id
                && event.memberID == memberID
                && !supersededEventIDs.contains(event.id)
                && (event.kind == .watched || event.kind == .watchedTogether || event.kind == .rewatch)
        }

        if title.kind == .movie {
            if !watchedEvents.isEmpty {
                return MediaProgressSummary(label: "Watched", fraction: 1)
            }
            return memberFallbackProgress(for: title, memberID: memberID)
        }

        let countedEpisodeKeys = Set((title.seasons ?? [])
            .filter { $0.number > 0 }
            .flatMap { season in
                season.episodes.map { "\(season.number):\($0.number)" }
            })
        let watchedEpisodes = Set(watchedEvents.compactMap { event -> String? in
            guard let season = event.season, let episode = event.episode else { return nil }
            return "\(season):\(episode)"
        }).intersection(countedEpisodeKeys)
        let totalEpisodeCount = countedEpisodeKeys.count

        if totalEpisodeCount > 0, !watchedEpisodes.isEmpty {
            return MediaProgressSummary(
                label: "\(watchedEpisodes.count) of \(CountLabel.episodes(totalEpisodeCount))",
                fraction: Double(watchedEpisodes.count) / Double(totalEpisodeCount)
            )
        }

        if let latestEvent = watchedEvents.max(by: { $0.occurredAt < $1.occurredAt }),
           let season = latestEvent.season,
           let episode = latestEvent.episode {
            return MediaProgressSummary(label: "Season \(season), episode \(episode)", fraction: 0)
        }

        return memberFallbackProgress(for: title, memberID: memberID)
    }

    func prepareSharedTitleMetadataForSync() {
        let existingByID = CollectionUniquing.dictionary(keepingLast: (sharedSpace.titleMetadata ?? []).map { ($0.id, $0) })
        let listTitleIDs = (sharedSpace.sharedLists ?? [])
            .filter { !$0.isDeleted }
            .flatMap(\.titleIDs)
        let voteTitleIDs = suggestionVoteBoard.votes.map(\.titleID)
        let dropTitleIDs = (sharedSpace.circleDrops ?? []).map(\.titleID)
        let sharedTitleIDs = Array(Set(sharedSpace.titleIDs + listTitleIDs + voteTitleIDs + dropTitleIDs)).sorted()
        let catalog = discoverableTitles
        sharedSpace.titleMetadata = sharedTitleIDs.compactMap { id in
            if let title = titles.first(where: { $0.id == id }) ?? catalog.first(where: { $0.id == id }) {
                return sharedMetadataCopy(of: title)
            }
            return existingByID[id]
        }
    }

    func mergeSharedTitleMetadataIntoLibrary(_ metadata: [MediaTitle]) {
        mergeCatalogTitles(metadata)
    }

    func storeSharedTitleMetadata(_ title: MediaTitle) {
        var metadata = sharedSpace.titleMetadata ?? []
        metadata.removeAll { $0.id == title.id }
        metadata.append(sharedMetadataCopy(of: title))
        sharedSpace.titleMetadata = metadata
    }

    func sharedMetadataCopy(of title: MediaTitle) -> MediaTitle {
        var metadata = title
        metadata.state = .planned
        metadata.progress = nil
        metadata.userRating = nil
        metadata.notes = nil
        metadata.rewatchCount = nil
        metadata.lastWatchedAt = nil
        metadata.isDismissed = nil
        metadata.isDisliked = nil
        metadata.personalWatchlist = false
        metadata.watchedEpisodeIDs = nil
        metadata.isUpNextPinned = nil
        metadata.upNextSnoozedUntil = nil
        metadata.upNextManualOrder = nil
        return metadata
    }

    private func memberFallbackProgress(
        for title: MediaTitle,
        memberID: SpaceMember.ID
    ) -> MediaProgressSummary {
        guard sharedSpace.members.first(where: { $0.id == memberID })?.isCurrentUser == true else {
            return MediaProgressSummary(label: "No progress yet", fraction: 0)
        }
        return progressSummary(for: title)
    }
}

private enum PartnerDeviceIdentity {
    private static let defaultsKey = "opentv.partner.member-id"

    static var currentMember: SpaceMember {
        let defaults = UserDefaults.standard
        let id: String
        if let existingID = defaults.string(forKey: defaultsKey) {
            id = existingID
        } else {
            id = "partner-\(UUID().uuidString.lowercased())"
            defaults.set(id, forKey: defaultsKey)
        }
        return SpaceMember(id: id, name: "Partner", initials: "P", isCurrentUser: true)
    }
}

extension SharedSpace {
    func joining(_ location: PartnerShareLocation, as member: SpaceMember) -> SharedSpace {
        if isCurrentUserShareOwner == false, isCloudSharingEnabled,
           cloudZoneName == location.zoneName, cloudOwnerName == location.ownerName {
            return self
        }
        // Never relabel another circle’s notes, votes, or pitches with a new destination.
        var space = LibrarySnapshot.empty.sharedSpace
        space.id = id
        space.cloudZoneName = location.zoneName
        space.cloudOwnerName = location.ownerName
        space.isCurrentUserShareOwner = false
        space.members = [member]
        space.membershipState = .accepted
        space.isCloudSharingEnabled = true
        return space
    }
}
