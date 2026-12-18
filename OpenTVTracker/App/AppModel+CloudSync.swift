import CloudKit
import Foundation

extension AppModel {
    func startCloudSyncIfNeeded() async {
        let cloudSpaceIDs = sharedSpaces.filter(\.isCloudSharingEnabled).map(\.id)
        for spaceID in cloudSpaceIDs {
            await syncSharedState(for: spaceID)
        }
    }

    func applyLatestCloudSharedState() async {
        let cloudSpaceIDs = sharedSpaces.filter(\.isCloudSharingEnabled).map(\.id)
        for spaceID in cloudSpaceIDs {
            await applyCachedSharedState(for: spaceID)
        }
    }

    func syncSharedStateSoon() {
        syncSharedStateSoon(for: sharedSpace.id)
    }

    func syncSharedStateSoon(for spaceID: SharedSpace.ID) {
        guard let space = sharedSpaces.first(where: { $0.id == spaceID }),
              space.isCloudSharingEnabled else { return }
        Task { await syncSharedState(for: spaceID) }
    }

    func flushSharedState() async {
        await syncSharedState(for: sharedSpace.id)
    }

    private func syncSharedState(for spaceID: SharedSpace.ID) async {
        guard let initialSpace = sharedSpaces.first(where: { $0.id == spaceID }),
              initialSpace.isCloudSharingEnabled else { return }
        let context = cloudSyncContext(for: initialSpace)
        do {
            await CloudKitSyncCoordinator.shared.start()
            guard let currentSpace = sharedSpaces.first(where: { $0.id == spaceID }),
                  currentSpace.isCloudSharingEnabled,
                  context == cloudSyncContext(for: currentSpace) else { return }
            if spaceID == sharedSpace.id {
                adoptPlaceholderSuggestionVotes()
            }
            await applyCachedSharedState(for: spaceID)
            guard let refreshedSpace = sharedSpaces.first(where: { $0.id == spaceID }),
                  refreshedSpace.isCloudSharingEnabled,
                  context == cloudSyncContext(for: refreshedSpace) else { return }
            if spaceID == sharedSpace.id {
                prepareSharedTitleMetadataForSync()
            }
            let latestSpace = sharedSpaces.first(where: { $0.id == spaceID }) ?? refreshedSpace
            if let feed = CloudSyncPayloadCodec.feed(from: latestSpace) {
                try await CloudKitSyncCoordinator.shared.enqueue(
                    payload: CloudSyncPayloadCodec.encode(feed),
                    recordType: "PartnerSpaceState",
                    stableID: CloudSyncPayloadCodec.feedID,
                    zoneID: context.zoneID,
                    parentStableID: "space-root",
                    scope: context.scope
                )
                guard let afterFeed = sharedSpaces.first(where: { $0.id == spaceID }),
                      afterFeed.isCloudSharingEnabled,
                      context == cloudSyncContext(for: afterFeed) else { return }
            }
            var snapshot = sharedSpaces.first(where: { $0.id == spaceID }) ?? latestSpace
            snapshot.circleDrops = nil
            let payload = try CloudSyncPayloadCodec.encode(snapshot)
            try await CloudKitSyncCoordinator.shared.enqueue(
                payload: payload,
                recordType: "PartnerSpaceState",
                stableID: "space-state",
                zoneID: context.zoneID,
                parentStableID: "space-root",
                scope: context.scope
            )
        } catch {
            persistenceError = "Your shared changes are saved locally and will retry with iCloud."
        }
    }

    private func applyCachedSharedState(for spaceID: SharedSpace.ID) async {
        guard let space = sharedSpaces.first(where: { $0.id == spaceID }) else { return }
        let context = cloudSyncContext(for: space)
        let state = await CloudKitSyncCoordinator.shared.cachedPayload(
            recordID: CKRecord.ID(recordName: "space-state", zoneID: context.zoneID), scope: context.scope
        )
        let feed = await CloudKitSyncCoordinator.shared.cachedPayload(
            recordID: CKRecord.ID(recordName: CloudSyncPayloadCodec.feedID, zoneID: context.zoneID), scope: context.scope
        )
        guard let latest = sharedSpaces.first(where: { $0.id == spaceID }),
              latest.isCloudSharingEnabled,
              context == cloudSyncContext(for: latest) else { return }
        await applySharedPayload(state: state, feed: feed, for: spaceID)
    }

    func applySharedPayload(state: Data?, feed: Data?) async {
        await applySharedPayload(state: state, feed: feed, for: sharedSpace.id)
    }

    func applySharedPayload(state: Data?, feed: Data?, for spaceID: SharedSpace.ID) async {
        guard let spaceIndex = sharedSpaces.firstIndex(where: { $0.id == spaceID }) else { return }
        let localSpace = sharedSpaces[spaceIndex]
        let context = cloudSyncContext(for: localSpace)
        guard var remoteSpace = cachedSnapshot(state: state, feed: feed, fallback: localSpace) else { return }
        remoteSpace.id = localSpace.id
        let currentMemberID = localSpace.resolvedCurrentMemberID
        let newConversationEvents = newConversationEvents(in: remoteSpace, against: localSpace)
        remoteSpace.members = mergingMembers(
            remote: remoteSpace.members,
            local: localSpace.members,
            currentMemberID: currentMemberID
        )
        remoteSpace.titleIDs = Array(Set(remoteSpace.titleIDs + localSpace.titleIDs)).sorted()
        remoteSpace.activity = merging(remoteSpace.activity, localSpace.activity)
        remoteSpace.watchEvents = merging(remoteSpace.watchEvents ?? [], localSpace.watchEvents ?? [])
        remoteSpace.sharedLists = mergingSharedLists(
            remote: remoteSpace.sharedLists ?? [],
            local: localSpace.sharedLists ?? []
        )
        let retainedConversationEvents = reconcileConversation(
            in: &remoteSpace,
            against: localSpace,
            newEvents: newConversationEvents
        )
        let remoteMetadata = remoteSpace.titleMetadata ?? []
        let localMetadata = localSpace.titleMetadata ?? []
        remoteSpace.titleMetadata = mergingTitleMetadata(remote: remoteMetadata, local: localMetadata)
        mergeSharedTitleMetadataIntoLibrary(remoteSpace.titleMetadata ?? [])
        let hasPartner = remoteSpace.members.contains { !$0.isCurrentUser }
        remoteSpace.membershipState = resolvedCloudMembershipState(for: localSpace, hasPartner: hasPartner)
        remoteSpace.isCloudSharingEnabled = true
        remoteSpace.cloudZoneName = context.zoneID.zoneName
        remoteSpace.cloudOwnerName = context.zoneID.ownerName
        remoteSpace.isCurrentUserShareOwner = localSpace.isCurrentUserShareOwner
        if let refreshedIndex = sharedSpaces.firstIndex(where: { $0.id == spaceID }) {
            sharedSpaces[refreshedIndex] = remoteSpace
        }
        persist()
        await sharedConversationNotifier.notify(
            about: retainedConversationEvents,
            in: remoteSpace
        )
        await partnerActivityNotifier.notify(
            about: remoteSpace.activity,
            in: remoteSpace
        )
        await partnerActivityNotifier.notify(
            about: remoteSpace.circleDrops ?? [],
            in: remoteSpace
        )
    }

    private func cachedSnapshot(state: Data?, feed: Data?, fallback: SharedSpace) -> SharedSpace? {
        let cachedSpace = state.flatMap { try? CloudSyncPayloadCodec.decode($0) }
        let cachedFeed = feed.flatMap { try? CloudSyncPayloadCodec.decode($0) }
        guard cachedSpace != nil || cachedFeed != nil else { return nil }
        var remoteSpace = cachedSpace ?? fallback
        if let cachedFeed {
            remoteSpace.circleDrops = CircleDropReconciler.merge(
                remote: cachedFeed.circleDrops ?? [], local: remoteSpace.circleDrops ?? []
            )
            remoteSpace.titleMetadata = mergingTitleMetadata(
                remote: remoteSpace.titleMetadata ?? [], local: cachedFeed.titleMetadata ?? []
            )
        }
        return remoteSpace
    }

    private func newConversationEvents(
        in remoteSpace: SharedSpace,
        against localSpace: SharedSpace
    ) -> [SharedConversationNotificationEvent] {
        let localNoteIDs = Set((localSpace.notes ?? []).map(\.id))
        let localReactionsByID = (localSpace.reactions ?? []).reduce(
            into: [SharedReaction.ID: SharedReaction]()
        ) { $0[$1.id] = $1 }
        let notes = (remoteSpace.notes ?? [])
            .filter { !localNoteIDs.contains($0.id) }
            .map(SharedConversationNotificationEvent.note)
        let reactions = (remoteSpace.reactions ?? [])
            .filter { remoteReaction in
                guard let localReaction = localReactionsByID[remoteReaction.id] else { return true }
                return remoteReaction.occurredAt > localReaction.occurredAt
            }
            .map(SharedConversationNotificationEvent.reaction)
        return notes + reactions
    }

    private func resolvedCloudMembershipState(for localSpace: SharedSpace, hasPartner: Bool) -> SharedMembershipState {
        if localSpace.isCurrentUserShareOwner == true,
           localSpace.resolvedMembershipState == .expired {
            return .expired
        }
        return localSpace.isCurrentUserShareOwner == true && !hasPartner ? .pending : .accepted
    }

    private func reconcileConversation(
        in remoteSpace: inout SharedSpace,
        against localSpace: SharedSpace,
        newEvents: [SharedConversationNotificationEvent]
    ) -> [SharedConversationNotificationEvent] {
        let conversation = SharedConversationReconciler.reconcile(
            remote: remoteSpace,
            local: localSpace
        )
        remoteSpace.reactions = conversation.reactions
        remoteSpace.notes = conversation.notes
        remoteSpace.conversationDeletions = conversation.deletions
        remoteSpace.suggestionVotes = SuggestionVoteReconciler.merge(
            remote: remoteSpace.suggestionVotes ?? [],
            local: SuggestionVoteReconciler.adoptingPlaceholder(
                localSpace.suggestionVotes ?? [],
                as: remoteSpace.resolvedCurrentMemberID
            )
        )
        remoteSpace.circleDrops = CircleDropReconciler.merge(
            remote: remoteSpace.circleDrops ?? [],
            local: localSpace.circleDrops ?? []
        )
        let retainedNoteEventIDs = Set(conversation.notes.map { "note:\($0.id)" })
        let retainedReactionEventIDs = Set(conversation.reactions.map {
            "reaction:\($0.id):\($0.occurredAt.timeIntervalSince1970)"
        })
        return newEvents.filter {
            retainedNoteEventIDs.contains($0.id) || retainedReactionEventIDs.contains($0.id)
        }
    }

    private func mergingMembers(
        remote: [SpaceMember],
        local: [SpaceMember],
        currentMemberID: SpaceMember.ID
    ) -> [SpaceMember] {
        var membersByID = remote.keyedByKeepingLast(\.id)
        for member in local {
            membersByID[member.id] = member
        }
        return membersByID.values
            .map { member in
                SpaceMember(
                    id: member.id,
                    name: member.name,
                    initials: member.initials,
                    isCurrentUser: member.id == currentMemberID
                )
            }
            .sorted { $0.id < $1.id }
    }

    private func mergingSharedLists(
        remote: [SharedMediaList],
        local: [SharedMediaList]
    ) -> [SharedMediaList] {
        var valuesByID = local.keyedByKeepingNewest(\.id, updatedAt: \.updatedAt)
        for list in remote where list.updatedAt > (valuesByID[list.id]?.updatedAt ?? .distantPast) {
            valuesByID[list.id] = list
        }
        return valuesByID.values.sorted { $0.id < $1.id }
    }

    private func merging<Value: Identifiable>(_ remote: [Value], _ local: [Value]) -> [Value] {
        var seen = Set<Value.ID>()
        return (remote + local).filter { seen.insert($0.id).inserted }
    }

    private func mergingTitleMetadata(
        remote: [MediaTitle],
        local: [MediaTitle]
    ) -> [MediaTitle] {
        var valuesByID = local.keyedByKeepingLast(\.id)
        for title in remote {
            valuesByID[title.id] = title
        }
        return valuesByID.values.sorted { $0.id < $1.id }
    }

    private func cloudSyncContext(for space: SharedSpace) -> (zoneID: CKRecordZone.ID, scope: CloudDatabaseScope) {
        let defaultZoneID = CloudKitPartnerSharingService.zoneID(for: space.id)
        let zoneID = CKRecordZone.ID(
            zoneName: space.cloudZoneName ?? defaultZoneID.zoneName,
            ownerName: space.cloudOwnerName ?? defaultZoneID.ownerName
        )
        let scope: CloudDatabaseScope = space.isCurrentUserShareOwner == false
            ? .sharedDatabase
            : .privateDatabase
        return (zoneID, scope)
    }
}
