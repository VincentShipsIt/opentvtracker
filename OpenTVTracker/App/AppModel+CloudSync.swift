import CloudKit
import Foundation

extension AppModel {
    func startCloudSyncIfNeeded() async {
        guard sharedSpace.isCloudSharingEnabled else { return }
        await syncSharedState()
    }

    func applyLatestCloudSharedState() async {
        guard sharedSpace.isCloudSharingEnabled else { return }
        await applyCachedSharedState()
    }

    func syncSharedStateSoon() {
        guard sharedSpace.isCloudSharingEnabled else { return }
        Task { await syncSharedState() }
    }

    func flushSharedState() async {
        await syncSharedState()
    }

    private func syncSharedState() async {
        guard sharedSpace.isCloudSharingEnabled else { return }
        let context = cloudSyncContext
        do {
            await CloudKitSyncCoordinator.shared.start()
            guard sharedSpace.isCloudSharingEnabled, context == cloudSyncContext else { return }
            adoptPlaceholderSuggestionVotes()
            await applyCachedSharedState()
            guard sharedSpace.isCloudSharingEnabled, context == cloudSyncContext else { return }
            prepareSharedTitleMetadataForSync()
            if let feed = CloudSyncPayloadCodec.feed(from: sharedSpace) {
                try await CloudKitSyncCoordinator.shared.enqueue(
                    payload: CloudSyncPayloadCodec.encode(feed),
                    recordType: "PartnerSpaceState",
                    stableID: CloudSyncPayloadCodec.feedID,
                    zoneID: context.zoneID,
                    parentStableID: "space-root",
                    scope: context.scope
                )
                guard sharedSpace.isCloudSharingEnabled, context == cloudSyncContext else { return }
            }
            var snapshot = sharedSpace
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

    private func applyCachedSharedState() async {
        let context = cloudSyncContext
        let state = await CloudKitSyncCoordinator.shared.cachedPayload(
            recordID: CKRecord.ID(recordName: "space-state", zoneID: context.zoneID), scope: context.scope
        )
        let feed = await CloudKitSyncCoordinator.shared.cachedPayload(
            recordID: CKRecord.ID(recordName: CloudSyncPayloadCodec.feedID, zoneID: context.zoneID), scope: context.scope
        )
        guard sharedSpace.isCloudSharingEnabled, context == cloudSyncContext else { return }
        await applySharedPayload(state: state, feed: feed)
    }

    func applySharedPayload(state: Data?, feed: Data?) async {
        let context = cloudSyncContext
        guard var remoteSpace = cachedSnapshot(state: state, feed: feed) else { return }
        let currentMemberID = sharedSpace.resolvedCurrentMemberID
        let newConversationEvents = newConversationEvents(in: remoteSpace)
        remoteSpace.members = mergingMembers(
            remote: remoteSpace.members,
            local: sharedSpace.members,
            currentMemberID: currentMemberID
        )
        remoteSpace.titleIDs = Array(Set(remoteSpace.titleIDs + sharedSpace.titleIDs)).sorted()
        remoteSpace.activity = merging(remoteSpace.activity, sharedSpace.activity)
        remoteSpace.watchEvents = merging(remoteSpace.watchEvents ?? [], sharedSpace.watchEvents ?? [])
        remoteSpace.sharedLists = mergingSharedLists(
            remote: remoteSpace.sharedLists ?? [],
            local: sharedSpace.sharedLists ?? []
        )
        let retainedConversationEvents = reconcileConversation(
            in: &remoteSpace,
            newEvents: newConversationEvents
        )
        let remoteMetadata = remoteSpace.titleMetadata ?? []
        let localMetadata = sharedSpace.titleMetadata ?? []
        remoteSpace.titleMetadata = mergingTitleMetadata(remote: remoteMetadata, local: localMetadata)
        mergeSharedTitleMetadataIntoLibrary(remoteSpace.titleMetadata ?? [])
        let hasPartner = remoteSpace.members.contains { !$0.isCurrentUser }
        remoteSpace.membershipState = resolvedCloudMembershipState(hasPartner: hasPartner)
        remoteSpace.isCloudSharingEnabled = true
        remoteSpace.cloudZoneName = context.zoneID.zoneName
        remoteSpace.cloudOwnerName = context.zoneID.ownerName
        remoteSpace.isCurrentUserShareOwner = sharedSpace.isCurrentUserShareOwner
        sharedSpace = remoteSpace
        persist()
        await sharedConversationNotifier.notify(
            about: retainedConversationEvents,
            in: remoteSpace
        )
        await partnerActivityNotifier.notify(
            about: remoteSpace.activity,
            in: remoteSpace
        )
    }

    private func cachedSnapshot(state: Data?, feed: Data?) -> SharedSpace? {
        let cachedSpace = state.flatMap { try? CloudSyncPayloadCodec.decode($0) }
        let cachedFeed = feed.flatMap { try? CloudSyncPayloadCodec.decode($0) }
        guard cachedSpace != nil || cachedFeed != nil else { return nil }
        var remoteSpace = cachedSpace ?? sharedSpace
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
        in remoteSpace: SharedSpace
    ) -> [SharedConversationNotificationEvent] {
        let localNoteIDs = Set((sharedSpace.notes ?? []).map(\.id))
        let localReactionsByID = (sharedSpace.reactions ?? []).reduce(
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

    private func resolvedCloudMembershipState(hasPartner: Bool) -> SharedMembershipState {
        if sharedSpace.isCurrentUserShareOwner == true,
           sharedSpace.resolvedMembershipState == .expired {
            return .expired
        }
        return sharedSpace.isCurrentUserShareOwner == true && !hasPartner ? .pending : .accepted
    }

    private func reconcileConversation(
        in remoteSpace: inout SharedSpace,
        newEvents: [SharedConversationNotificationEvent]
    ) -> [SharedConversationNotificationEvent] {
        let conversation = SharedConversationReconciler.reconcile(
            remote: remoteSpace,
            local: sharedSpace
        )
        remoteSpace.reactions = conversation.reactions
        remoteSpace.notes = conversation.notes
        remoteSpace.conversationDeletions = conversation.deletions
        remoteSpace.suggestionVotes = SuggestionVoteReconciler.merge(
            remote: remoteSpace.suggestionVotes ?? [],
            local: SuggestionVoteReconciler.adoptingPlaceholder(
                sharedSpace.suggestionVotes ?? [],
                as: remoteSpace.resolvedCurrentMemberID
            )
        )
        remoteSpace.circleDrops = CircleDropReconciler.merge(
            remote: remoteSpace.circleDrops ?? [],
            local: sharedSpace.circleDrops ?? []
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

    private var cloudSyncContext: (zoneID: CKRecordZone.ID, scope: CloudDatabaseScope) {
        let defaultZoneID = CloudKitPartnerSharingService.zoneID(for: sharedSpace.id)
        let zoneID = CKRecordZone.ID(
            zoneName: sharedSpace.cloudZoneName ?? defaultZoneID.zoneName,
            ownerName: sharedSpace.cloudOwnerName ?? defaultZoneID.ownerName
        )
        let scope: CloudDatabaseScope = sharedSpace.isCurrentUserShareOwner == false
            ? .sharedDatabase
            : .privateDatabase
        return (zoneID, scope)
    }
}
