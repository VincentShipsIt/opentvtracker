import CloudKit
import Foundation

private extension CKRecordZone.ID {
    var syncPrefix: String {
        [ownerName, zoneName].map { Data($0.utf8).base64EncodedString() }.joined(separator: ":") + ":"
    }
}

private extension CKRecord.ID {
    var syncKey: String { zoneID.syncPrefix + Data(recordName.utf8).base64EncodedString() }
}

actor CloudKitSyncStore {
    private let scope: CloudDatabaseScope
    private let persistence: CloudKitSyncPersistence
    private var outbox: [String: CloudSyncMutation]
    private var cache: [String: Data]
    private var systemFields: [String: Data]
    private var applicationRetryCounts: [String: [String: Int]]
    private var pendingZoneRecoveries: Set<String>

    init(scope: CloudDatabaseScope) {
        self.init(scope: scope, persistence: CloudKitSyncPersistence(scope: scope))
    }

    init(scope: CloudDatabaseScope, persistence: CloudKitSyncPersistence) {
        self.scope = scope
        self.persistence = persistence
        // Older stores keyed pending work by record name. Only a queued mutation
        // can identify which destination owned a legacy retry or recovery flag.
        let saved = persistence.loadOutbox()
        var retries = persistence.loadApplicationRetryCounts()
        var recoveries = persistence.loadPendingZoneRecoveries()
        let savedFields = persistence.loadSystemFields()
        var fields = savedFields
        for (key, mutation) in saved where key != mutation.recordID.syncKey {
            let destination = mutation.recordID.syncKey
            if let counts = retries.removeValue(forKey: key) { retries[destination] = counts }
            if recoveries.remove(key) != nil { recoveries.insert(destination) }
        }
        for (key, data) in fields where !key.contains(":") {
            fields[key] = nil
            if let record = try? CloudRecordSystemFields.decode(data) {
                fields[record.recordID.syncKey] = data
            }
        }
        outbox = saved.values.keyedByKeepingLast(\.recordID.syncKey)
        cache = persistence.loadCache()
        systemFields = fields
        applicationRetryCounts = retries
        pendingZoneRecoveries = recoveries
        if saved != outbox || fields != savedFields {
            persistence.saveSystemFields(fields)
            persistence.saveApplicationRetryCounts(retries)
            persistence.savePendingZoneRecoveries(recoveries)
            persistence.saveOutbox(outbox)
        }
    }

    func enqueue(_ mutation: CloudSyncMutation) {
        outbox[mutation.recordID.syncKey] = mutation
        applicationRetryCounts[mutation.recordID.syncKey] = nil
        persistOutbox()
        persistApplicationRetryCounts()
    }

    func record(for recordID: CKRecord.ID) -> CKRecord? {
        guard var mutation = outbox[recordID.syncKey], mutation.recordID == recordID,
              let payload = mutation.payload else { return nil }
        // A fetch can advance the change tag while an offline edit is queued.
        // Merge that payload too or the queued snapshot can silently replace the other phone's changes.
        if ["space-state", CloudSyncPayloadCodec.feedID].contains(recordID.recordName),
           let cached = cachedPayload(recordID: recordID),
           let remote = try? CloudSyncPayloadCodec.decode(cached),
           let local = try? CloudSyncPayloadCodec.decode(payload),
           let union = try? CloudSyncPayloadCodec.encode(CloudSyncPayloadCodec.merge(server: remote, local: local)) {
            mutation = mutation.replacing(payload: union, updatedAt: mutation.updatedAt)
        }
        return CloudSyncRecordBuilder.record(
            for: mutation,
            systemFields: systemFields[recordID.syncKey]
        )
    }

    func cache(_ record: CKRecord) {
        persistSystemFields(for: record)
        cachePayload(record)
    }

    private func cachePayload(_ record: CKRecord) {
        if let payload = record["payload"] as? Data {
            cache[record.recordID.syncKey] = payload
            persistence.saveCache(cache)
        }
    }

    func removeCached(recordID: CKRecord.ID) {
        cache.removeValue(forKey: recordID.syncKey)
        systemFields.removeValue(forKey: recordID.syncKey)
        persistence.saveCache(cache)
        persistSystemFields()
    }

    func cachedPayload(recordID: CKRecord.ID) -> Data? {
        cache[recordID.syncKey]
    }

    func acknowledge(saved: [CKRecord], deleted: [CKRecord.ID]) {
        for record in saved {
            guard hasPendingMutation(for: record.recordID), persistSystemFields(for: record) else { continue }
            if record.recordID.recordName == CloudSyncPayloadCodec.feedID { cachePayload(record) }
            if let pending = outbox[record.recordID.syncKey],
               pending.recordID != record.recordID || pending.updatedAt > (record["updatedAt"] as? Date ?? .distantFuture) {
                continue
            }
            outbox.removeValue(forKey: record.recordID.syncKey)
            applicationRetryCounts[record.recordID.syncKey] = nil
            pendingZoneRecoveries.remove(record.recordID.syncKey)
        }
        for recordID in deleted {
            acknowledgeDeleted(recordID)
        }
        persistOutbox()
        persistApplicationRetryCounts()
        persistence.savePendingZoneRecoveries(pendingZoneRecoveries)
    }

    func acknowledgeDeleted(_ recordID: CKRecord.ID) {
        outbox.removeValue(forKey: recordID.syncKey)
        systemFields.removeValue(forKey: recordID.syncKey)
        applicationRetryCounts[recordID.syncKey] = nil
        pendingZoneRecoveries.remove(recordID.syncKey)
        persistOutbox()
        persistSystemFields()
        persistApplicationRetryCounts()
        persistence.savePendingZoneRecoveries(pendingZoneRecoveries)
    }

    func applicationRetryCount(
        for recordID: CKRecord.ID,
        reason: CloudSyncRetryReason
    ) -> Int {
        applicationRetryCounts[recordID.syncKey]?[reason.rawValue, default: 0] ?? 0
    }

    func prepareConflictRetry(_ serverRecord: CKRecord, recordID: CKRecord.ID) -> Bool {
        guard let mutation = outbox[recordID.syncKey],
              let mergedMutation = CloudSyncConflictResolver.merging(
                  mutation: mutation,
                  into: serverRecord
              ) else {
            return false
        }
        CloudSyncRecordBuilder.populate(serverRecord, from: mergedMutation)
        guard persistSystemFields(for: serverRecord) else { return false }
        outbox[recordID.syncKey] = mergedMutation
        persistOutbox()
        registerApplicationRetry(for: recordID, reason: .conflict)
        return true
    }

    func prepareRetryWithoutSystemFields(
        recordID: CKRecord.ID,
        reason: CloudSyncRetryReason
    ) {
        guard hasPendingMutation(for: recordID) else { return }
        systemFields.removeValue(forKey: recordID.syncKey)
        persistSystemFields()
        registerApplicationRetry(for: recordID, reason: reason)
    }

    func markZoneRecoveryRequired(for recordID: CKRecord.ID) {
        guard hasPendingMutation(for: recordID) else { return }
        pendingZoneRecoveries.insert(recordID.syncKey)
        persistence.savePendingZoneRecoveries(pendingZoneRecoveries)
    }

    func completeZoneRecovery(for recordID: CKRecord.ID) {
        pendingZoneRecoveries.remove(recordID.syncKey)
        persistence.savePendingZoneRecoveries(pendingZoneRecoveries)
    }

    func requiresZoneRecovery(for recordID: CKRecord.ID) -> Bool {
        pendingZoneRecoveries.contains(recordID.syncKey)
    }

    func registerZoneRecoveryFailure(for recordID: CKRecord.ID) {
        guard hasPendingMutation(for: recordID) else { return }
        registerApplicationRetry(for: recordID, reason: .zoneRecovery)
    }

    func mutation(for recordID: CKRecord.ID) -> CloudSyncMutation? {
        outbox[recordID.syncKey]
    }

    func hasPendingMutation(for recordID: CKRecord.ID) -> Bool {
        outbox[recordID.syncKey] != nil
    }

    func hasSystemFields(for recordID: CKRecord.ID) -> Bool {
        systemFields[recordID.syncKey] != nil
    }

    func handleAccountChange(_ change: CKSyncEngine.Event.AccountChange.ChangeType) {
        switch change {
        case .signIn(let currentUser):
            if let previousAccountID = persistence.loadAccountID(),
               previousAccountID != currentUser.recordName {
                purge()
            }
            persistence.saveAccountID(currentUser.recordName)
        case .signOut, .switchAccounts:
            purge()
        @unknown default:
            purge()
        }
    }

    func recordRecoverableError(_ message: String) {
        persistence.saveError(message)
    }

    func purge(zoneID: CKRecordZone.ID) {
        let prefix = zoneID.syncPrefix
        outbox = outbox.filter { !$0.key.hasPrefix(prefix) }
        cache = cache.filter { !$0.key.hasPrefix(prefix) }
        systemFields = systemFields.filter { !$0.key.hasPrefix(prefix) }
        applicationRetryCounts = applicationRetryCounts.filter { !$0.key.hasPrefix(prefix) }
        pendingZoneRecoveries = pendingZoneRecoveries.filter { !$0.hasPrefix(prefix) }
        persistOutbox()
        persistence.saveCache(cache)
        persistSystemFields()
        persistApplicationRetryCounts()
        persistence.savePendingZoneRecoveries(pendingZoneRecoveries)
    }

    func purge() {
        cache = [:]
        outbox = [:]
        systemFields = [:]
        applicationRetryCounts = [:]
        pendingZoneRecoveries = []
        persistence.purge()
    }

    private func persistOutbox() {
        persistence.saveOutbox(outbox)
    }

    @discardableResult
    private func persistSystemFields(for record: CKRecord) -> Bool {
        do {
            systemFields[record.recordID.syncKey] = try CloudRecordSystemFields.encode(record)
            persistSystemFields()
            return true
        } catch {
            let diagnostic = CloudKitDiagnostics.record(
                error,
                operation: .syncPersistSystemFields,
                scope: scope,
                retryDecision: .deferUntilNextSync
            )
            persistence.saveError(diagnostic.summary)
            return false
        }
    }

    private func persistSystemFields() {
        persistence.saveSystemFields(systemFields)
    }

    private func registerApplicationRetry(
        for recordID: CKRecord.ID,
        reason: CloudSyncRetryReason
    ) {
        applicationRetryCounts[recordID.syncKey, default: [:]][reason.rawValue, default: 0] += 1
        persistApplicationRetryCounts()
    }

    private func persistApplicationRetryCounts() {
        persistence.saveApplicationRetryCounts(applicationRetryCounts)
    }
}

struct CloudKitSyncPersistence: @unchecked Sendable {
    private let scope: CloudDatabaseScope
    private let defaults: UserDefaults
    private let keyPrefix: String

    init(
        scope: CloudDatabaseScope,
        defaults: UserDefaults = .standard,
        keyPrefix: String = "opentv.cloudkit"
    ) {
        self.scope = scope
        self.defaults = defaults
        self.keyPrefix = keyPrefix
    }

    func loadState() -> CKSyncEngine.State.Serialization? {
        data(key: "state").flatMap {
            try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0)
        }
    }

    func saveState(_ state: CKSyncEngine.State.Serialization) {
        save(try? JSONEncoder().encode(state), key: "state")
    }

    func loadOutbox() -> [String: CloudSyncMutation] {
        data(key: "outbox")
            .flatMap { try? JSONDecoder().decode([String: CloudSyncMutation].self, from: $0) } ?? [:]
    }

    func saveOutbox(_ outbox: [String: CloudSyncMutation]) {
        save(try? JSONEncoder().encode(outbox), key: "outbox")
    }

    func loadCache() -> [String: Data] {
        data(key: "cache")
            .flatMap { try? JSONDecoder().decode([String: Data].self, from: $0) } ?? [:]
    }

    func saveCache(_ cache: [String: Data]) {
        save(try? JSONEncoder().encode(cache), key: "cache")
    }

    func loadSystemFields() -> [String: Data] {
        data(key: "system-fields")
            .flatMap { try? JSONDecoder().decode([String: Data].self, from: $0) } ?? [:]
    }

    func saveSystemFields(_ systemFields: [String: Data]) {
        save(try? JSONEncoder().encode(systemFields), key: "system-fields")
    }

    func loadApplicationRetryCounts() -> [String: [String: Int]] {
        data(key: "application-retries")
            .flatMap { try? JSONDecoder().decode([String: [String: Int]].self, from: $0) } ?? [:]
    }

    func saveApplicationRetryCounts(_ counts: [String: [String: Int]]) {
        save(try? JSONEncoder().encode(counts), key: "application-retries")
    }

    func loadPendingZoneRecoveries() -> Set<String> {
        data(key: "pending-zone-recoveries")
            .flatMap { try? JSONDecoder().decode(Set<String>.self, from: $0) } ?? []
    }

    func savePendingZoneRecoveries(_ recordNames: Set<String>) {
        save(try? JSONEncoder().encode(recordNames), key: "pending-zone-recoveries")
    }

    func saveAccountID(_ id: String) {
        defaults.set(id, forKey: key("account"))
    }

    func loadAccountID() -> String? {
        defaults.string(forKey: key("account"))
    }

    func saveError(_ message: String) {
        defaults.set(message, forKey: key("error"))
    }

    func purge() {
        let values = [
            "state", "outbox", "cache", "system-fields", "application-retries",
            "pending-zone-recoveries", "account", "error"
        ]
        for value in values {
            defaults.removeObject(forKey: key(value))
        }
    }

    private func data(key value: String) -> Data? {
        defaults.data(forKey: key(value))
    }

    private func save(_ data: Data?, key value: String) {
        defaults.set(data, forKey: key(value))
    }

    private func key(_ value: String) -> String {
        "\(keyPrefix).\(scope.rawValue).\(value)"
    }
}
