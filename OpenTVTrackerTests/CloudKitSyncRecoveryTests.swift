import CloudKit
import XCTest
@testable import OpenTVTracker

final class CloudKitSyncRecoveryTests: XCTestCase {
    func testBatchResultValidationSurfacesPerItemFailures() {
        let zoneID = CKRecordZone.ID(zoneName: "partner-test")
        let recordID = CKRecord.ID(recordName: "space-root", zoneID: zoneID)
        let quotaError = CKError(
            _nsError: NSError(domain: CKErrorDomain, code: CKError.quotaExceeded.rawValue)
        )

        XCTAssertThrowsError(
            try CloudKitBatchResultValidator.savedZone(
                zoneID,
                in: [zoneID: .failure(quotaError)]
            )
        )
        XCTAssertThrowsError(
            try CloudKitBatchResultValidator.savedRecords(
                [recordID],
                in: [recordID: .failure(quotaError)]
            )
        )
    }

    func testPartialZoneRecoveryPersistsUntilFreshSyncCanResume() async throws {
        let persistence = Self.persistence()
        defer { persistence.purge() }
        let mutation = try Self.mutation()
        let firstStore = CloudKitSyncStore(scope: .privateDatabase, persistence: persistence)
        await firstStore.enqueue(mutation)
        await firstStore.markZoneRecoveryRequired(for: mutation.recordID)
        await firstStore.registerZoneRecoveryFailure(for: mutation.recordID)

        let reloadedStore = CloudKitSyncStore(scope: .privateDatabase, persistence: persistence)
        let requiresRecovery = await reloadedStore.requiresZoneRecovery(for: mutation.recordID)
        let priorAttempts = await reloadedStore.applicationRetryCount(
            for: mutation.recordID,
            reason: .zoneRecovery
        )
        XCTAssertTrue(requiresRecovery)
        XCTAssertEqual(priorAttempts, 1)
        XCTAssertEqual(
            CloudSyncFailurePolicy.pendingZoneRecoveryDecision(applicationRetryCount: priorAttempts),
            .deferUntilNextSync
        )

        await reloadedStore.enqueue(mutation)
        let freshAttempts = await reloadedStore.applicationRetryCount(
            for: mutation.recordID,
            reason: .zoneRecovery
        )
        let stillRequiresRecovery = await reloadedStore.requiresZoneRecovery(for: mutation.recordID)
        XCTAssertTrue(stillRequiresRecovery)
        XCTAssertEqual(freshAttempts, 0)
        XCTAssertEqual(
            CloudSyncFailurePolicy.pendingZoneRecoveryDecision(applicationRetryCount: freshAttempts),
            .recreateZoneAndRetry
        )

        await reloadedStore.completeZoneRecovery(for: mutation.recordID)
        let completedRecovery = await reloadedStore.requiresZoneRecovery(for: mutation.recordID)
        XCTAssertFalse(completedRecovery)
    }

    func testPendingZoneRecoveryResumesForPrivateMissingRecord() {
        let missingRecord = CKError(
            _nsError: NSError(domain: CKErrorDomain, code: CKError.unknownItem.rawValue)
        )

        XCTAssertEqual(
            CloudSyncFailurePolicy.saveDecision(
                for: missingRecord,
                scope: .privateDatabase,
                applicationRetryCount: 0,
                pendingZoneRecovery: true
            ),
            .recreateZoneAndRetry
        )
        XCTAssertEqual(
            CloudSyncFailurePolicy.retryReason(
                for: missingRecord,
                scope: .privateDatabase,
                pendingZoneRecovery: true
            ),
            .zoneRecovery
        )
        XCTAssertEqual(
            CloudSyncFailurePolicy.saveDecision(
                for: missingRecord,
                scope: .sharedDatabase,
                applicationRetryCount: 0,
                pendingZoneRecovery: true
            ),
            .retryWithoutSystemFields
        )
    }

    func testPendingZoneRecoveryDoesNotMaskConflictOrTransientFailures() {
        let transient = CKError(
            _nsError: NSError(domain: CKErrorDomain, code: CKError.networkFailure.rawValue)
        )
        let serverRecord = CKRecord(recordType: "PartnerSpaceState")
        let conflict = CKError(
            _nsError: NSError(
                domain: CKErrorDomain,
                code: CKError.serverRecordChanged.rawValue,
                userInfo: [CKRecordChangedErrorServerRecordKey: serverRecord]
            )
        )

        XCTAssertEqual(
            CloudSyncFailurePolicy.saveDecision(
                for: transient,
                scope: .privateDatabase,
                applicationRetryCount: 0,
                pendingZoneRecovery: true
            ),
            .engineManaged
        )
        XCTAssertEqual(
            CloudSyncFailurePolicy.saveDecision(
                for: conflict,
                scope: .privateDatabase,
                applicationRetryCount: 0,
                pendingZoneRecovery: true
            ),
            .retryServerRecord
        )
    }

    func testAccountSignInPurgesSyncStateWhenPersistedAccountChanges() async throws {
        let persistence = Self.persistence()
        defer { persistence.purge() }
        let mutation = try Self.mutation()
        let store = CloudKitSyncStore(scope: .privateDatabase, persistence: persistence)
        persistence.saveAccountID("first-account")
        await store.enqueue(mutation)

        await store.handleAccountChange(
            .signIn(currentUser: CKRecord.ID(recordName: "second-account"))
        )

        let hasPendingMutation = await store.hasPendingMutation(for: mutation.recordID)
        XCTAssertFalse(hasPendingMutation)
        XCTAssertEqual(persistence.loadAccountID(), "second-account")
    }

    func testAccountSignInPreservesSyncStateForSamePersistedAccount() async throws {
        let persistence = Self.persistence()
        defer { persistence.purge() }
        let mutation = try Self.mutation()
        let store = CloudKitSyncStore(scope: .privateDatabase, persistence: persistence)
        persistence.saveAccountID("current-account")
        await store.enqueue(mutation)

        await store.handleAccountChange(
            .signIn(currentUser: CKRecord.ID(recordName: "current-account"))
        )

        let hasPendingMutation = await store.hasPendingMutation(for: mutation.recordID)
        XCTAssertTrue(hasPendingMutation)
        XCTAssertEqual(persistence.loadAccountID(), "current-account")
    }
}

private extension CloudKitSyncRecoveryTests {
    static func mutation(zoneID: CKRecordZone.ID = CKRecordZone.ID(zoneName: "partner-test")) throws -> CloudSyncMutation {
        let space = SharedSpace(
            id: "space",
            name: "Our space",
            members: [
                SpaceMember(id: "local-member", name: "You", initials: "Y", isCurrentUser: true)
            ],
            titleIDs: [],
            activity: [],
            isCloudSharingEnabled: true,
            membershipState: .accepted,
            isCurrentUserShareOwner: true
        )
        return CloudSyncMutation(
            id: "space-state",
            recordType: "PartnerSpaceState",
            recordName: "space-state",
            zoneName: zoneID.zoneName,
            ownerName: zoneID.ownerName,
            parentRecordName: "space-root",
            payload: try CloudSyncPayloadCodec.encode(space),
            updatedAt: Date(timeIntervalSince1970: 100)
        )
    }

    static func persistence() -> CloudKitSyncPersistence {
        CloudKitSyncPersistence(
            scope: .privateDatabase,
            keyPrefix: "opentv.cloudkit.recovery-tests.\(UUID().uuidString)"
        )
    }
}

extension CloudKitSyncRecoveryTests {
    func testOfflineSaveIncludesPartnerChangesFetchedAfterEnqueue() async throws {
        let persistence = Self.persistence()
        defer { persistence.purge() }
        let store = CloudKitSyncStore(scope: .privateDatabase, persistence: persistence)
        let original = try Self.mutation()
        var space = try CloudSyncPayloadCodec.decode(XCTUnwrap(original.payload))
        space.titleIDs = ["local"]
        let mutation = original.replacing(payload: try CloudSyncPayloadCodec.encode(space), updatedAt: .now)
        space.titleIDs = ["remote"]
        await store.enqueue(mutation)
        let remote = CKRecord(recordType: mutation.recordType, recordID: mutation.recordID)
        remote["payload"] = try CloudSyncPayloadCodec.encode(space) as CKRecordValue
        await store.cache(remote)
        let reloaded = CloudKitSyncStore(scope: .privateDatabase, persistence: persistence)
        let queued = await reloaded.record(for: mutation.recordID)
        let payload = try XCTUnwrap(queued?["payload"] as? Data)
        XCTAssertEqual(Set(try CloudSyncPayloadCodec.decode(payload).titleIDs), ["local", "remote"])
        XCTAssertEqual(queued?.parent?.recordID.recordName, "space-root")
    }
}

extension CloudKitSyncRecoveryTests {
    func testSameNameAcrossOwnersAndZonesSurvivesReloadAcknowledgementAndPurge() async throws {
        let persistence = Self.persistence()
        defer { persistence.purge() }
        let first = try Self.mutation(zoneID: .init(zoneName: "primary", ownerName: "alice"))
        let second = try Self.mutation(zoneID: .init(zoneName: "primary", ownerName: "bob"))
        let third = try Self.mutation(zoneID: .init(zoneName: "friends", ownerName: "bob"))
        let store = CloudKitSyncStore(scope: .privateDatabase, persistence: persistence)
        for mutation in [first, second, third] {
            await store.enqueue(mutation)
            await store.markZoneRecoveryRequired(for: mutation.recordID)
            await store.registerZoneRecoveryFailure(for: mutation.recordID)
            await store.cache(CloudSyncRecordBuilder.record(for: mutation, systemFields: nil))
        }
        let restored = CloudKitSyncStore(scope: .privateDatabase, persistence: persistence)
        await restored.acknowledge(saved: [CloudSyncRecordBuilder.record(for: first, systemFields: nil)], deleted: [])
        await restored.purge(zoneID: third.recordID.zoneID)
        // Simulate retry and save callbacks arriving after the user leaves.
        await restored.markZoneRecoveryRequired(for: third.recordID)
        await restored.prepareRetryWithoutSystemFields(recordID: third.recordID, reason: .missingRecord)
        await restored.registerZoneRecoveryFailure(for: third.recordID)
        await restored.acknowledge(saved: [CloudSyncRecordBuilder.record(for: third, systemFields: nil)], deleted: [])
        let finalStore = CloudKitSyncStore(scope: .privateDatabase, persistence: persistence)
        let queued = await finalStore.mutation(for: second.recordID)
        let fields = await finalStore.hasSystemFields(for: second.recordID)
        let recovery = await finalStore.requiresZoneRecovery(for: second.recordID)
        let retries = await finalStore.applicationRetryCount(for: second.recordID, reason: .zoneRecovery)
        let cached = await finalStore.cachedPayload(recordID: second.recordID)
        XCTAssertEqual(queued, second)
        XCTAssertTrue(fields)
        XCTAssertTrue(recovery)
        XCTAssertEqual(retries, 1)
        XCTAssertEqual(cached, second.payload)
        XCTAssertEqual(persistence.loadOutbox().count, 1)
        XCTAssertEqual(persistence.loadCache().count, 2)
        XCTAssertEqual(persistence.loadSystemFields().count, 2)
        XCTAssertEqual(persistence.loadPendingZoneRecoveries().count, 1)
        XCTAssertEqual(persistence.loadApplicationRetryCounts().count, 1)
    }

    func testMigratesLegacyRecordNameKeysToTheirOriginalDestination() async throws {
        let persistence = Self.persistence()
        defer { persistence.purge() }
        let mutation = try Self.mutation()
        let record = CloudSyncRecordBuilder.record(for: mutation, systemFields: nil)
        persistence.saveOutbox([mutation.id: mutation])
        persistence.saveSystemFields([mutation.id: try CloudRecordSystemFields.encode(record)])
        persistence.savePendingZoneRecoveries([mutation.id])
        persistence.saveApplicationRetryCounts([mutation.id: [CloudSyncRetryReason.zoneRecovery.rawValue: 1]])
        let store = CloudKitSyncStore(scope: .privateDatabase, persistence: persistence)
        let queued = await store.mutation(for: mutation.recordID)
        let fields = await store.hasSystemFields(for: mutation.recordID)
        let recovery = await store.requiresZoneRecovery(for: mutation.recordID)
        let retries = await store.applicationRetryCount(for: mutation.recordID, reason: .zoneRecovery)
        XCTAssertEqual(queued, mutation)
        XCTAssertTrue(fields)
        XCTAssertTrue(recovery)
        XCTAssertEqual(retries, 1)
        XCTAssertNil(persistence.loadOutbox()[mutation.id])
    }
}
