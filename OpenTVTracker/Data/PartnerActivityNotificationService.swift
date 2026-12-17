import Foundation
import UserNotifications

struct PartnerActivityNotificationRequest: Equatable, Sendable {
    let identifier: String
    let title: String
    let body: String
    let titleID: MediaTitle.ID?
}

protocol PartnerNotificationCenterProviding: Sendable {
    func authorization() async -> ReminderAuthorization
    func requestAuthorization() async
    func add(_ request: PartnerActivityNotificationRequest) async throws
}

struct SystemPartnerNotificationCenter: PartnerNotificationCenterProviding, @unchecked Sendable {
    private let center = UNUserNotificationCenter.current()

    func authorization() async -> ReminderAuthorization {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .authorized: .authorized
        case .provisional: .provisional
        case .ephemeral: .ephemeral
        @unknown default: .denied
        }
    }

    func requestAuthorization() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func add(_ request: PartnerActivityNotificationRequest) async throws {
        let content = UNMutableNotificationContent()
        content.title = request.title
        content.body = request.body
        content.sound = .default
        content.interruptionLevel = .active
        if let titleID = request.titleID {
            content.userInfo["titleID"] = titleID
        }
        try await center.add(UNNotificationRequest(
            identifier: request.identifier,
            content: content,
            trigger: nil
        ))
    }
}

actor PartnerActivityNotificationService: PartnerActivityNotifying {
    private static let seenActivityIDsKey = "opentv.partner-notifications.seen-activity-ids"
    private static let seenDropIDsKey = "opentv.partner-notifications.seen-drop-ids"

    private let notificationCenter: any PartnerNotificationCenterProviding
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private var inFlightActivityIDs: Set<SharedActivity.ID> = []
    private var inFlightDropIDs: Set<CircleDrop.ID> = []

    init(
        notificationCenter: any PartnerNotificationCenterProviding = SystemPartnerNotificationCenter(),
        defaults: UserDefaults = .standard,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.notificationCenter = notificationCenter
        self.defaults = defaults
        self.now = now
    }

    func requestAuthorization() async {
        guard await notificationCenter.authorization() == .notDetermined else { return }
        await notificationCenter.requestAuthorization()
    }

    func notify(
        about activities: [SharedActivity],
        in space: SharedSpace
    ) async {
        guard !activities.isEmpty else { return }

        let seenActivityIDs = defaults.stringArray(forKey: Self.seenActivityIDsKey) ?? []
        let notifications = PartnerActivityNotificationPlanner.notifications(
            for: activities,
            in: space,
            excluding: Set(seenActivityIDs).union(inFlightActivityIDs),
            now: now()
        )
        guard !notifications.isEmpty else { return }

        // Claim the planned IDs before the first await so a concurrent sync cannot
        // plan the same activity twice while these notifications are being posted.
        let plannedActivityIDs = Set(notifications.map(\.id))
        inFlightActivityIDs.formUnion(plannedActivityIDs)
        defer { inFlightActivityIDs.subtract(plannedActivityIDs) }
        guard (await notificationCenter.authorization()).allowsScheduling else { return }

        var deliveredActivityIDs: [SharedActivity.ID] = []
        for notification in notifications {
            do {
                try await notificationCenter.add(PartnerActivityNotificationRequest(
                    identifier: "partner-activity-\(notification.id)",
                    title: "\(notification.memberName) watched with you",
                    body: notification.activityDescription,
                    titleID: notification.titleID
                ))
                deliveredActivityIDs.append(notification.id)
            } catch {
                continue
            }
        }
        if !deliveredActivityIDs.isEmpty {
            let currentSeenActivityIDs = defaults.stringArray(forKey: Self.seenActivityIDsKey) ?? []
            defaults.set(
                PartnerActivitySeenState.appending(
                    deliveredActivityIDs,
                    to: currentSeenActivityIDs
                ),
                forKey: Self.seenActivityIDsKey
            )
        }
    }

    func notify(
        about drops: [CircleDrop],
        in space: SharedSpace
    ) async {
        guard !drops.isEmpty else { return }

        let seenDropIDs = defaults.stringArray(forKey: Self.seenDropIDsKey) ?? []
        let notifications = CircleDropNotificationPlanner.notifications(
            for: drops,
            in: space,
            excluding: Set(seenDropIDs).union(inFlightDropIDs),
            now: now()
        )
        guard !notifications.isEmpty else { return }

        let plannedDropIDs = Set(notifications.map(\.id))
        inFlightDropIDs.formUnion(plannedDropIDs)
        defer { inFlightDropIDs.subtract(plannedDropIDs) }
        guard (await notificationCenter.authorization()).allowsScheduling else { return }

        var deliveredDropIDs: [CircleDrop.ID] = []
        for notification in notifications {
            do {
                try await notificationCenter.add(PartnerActivityNotificationRequest(
                    identifier: "circle-drop-\(notification.id)",
                    title: notification.title,
                    body: notification.body,
                    titleID: notification.titleID
                ))
                deliveredDropIDs.append(notification.id)
            } catch {
                continue
            }
        }
        if !deliveredDropIDs.isEmpty {
            let currentSeenDropIDs = defaults.stringArray(forKey: Self.seenDropIDsKey) ?? []
            defaults.set(
                PartnerActivitySeenState.appending(
                    deliveredDropIDs,
                    to: currentSeenDropIDs
                ),
                forKey: Self.seenDropIDsKey
            )
        }
    }
}

struct CircleDropNotification: Hashable, Sendable {
    let id: CircleDrop.ID
    let title: String
    let body: String
    let titleID: MediaTitle.ID
}

enum CircleDropNotificationPlanner {
    private static let maximumAge: TimeInterval = 24 * 60 * 60
    private static let maximumFutureClockSkew: TimeInterval = 5 * 60
    private static let maximumNotificationsPerSync = 3

    static func notifications(
        for drops: [CircleDrop],
        in space: SharedSpace,
        excluding seenDropIDs: Set<CircleDrop.ID>,
        now: Date
    ) -> [CircleDropNotification] {
        let currentMemberID = space.resolvedCurrentMemberID
        let titlesByID = (space.titleMetadata ?? []).keyedByKeepingFirst(\.id)
        let groupName = space.name.trimmingCharacters(in: .whitespacesAndNewlines)

        return drops
            .filter { drop in
                guard drop.senderID != currentMemberID,
                      !seenDropIDs.contains(drop.id) else {
                    return false
                }
                let age = now.timeIntervalSince(drop.createdAt)
                return age <= maximumAge && age >= -maximumFutureClockSkew
            }
            .sorted { $0.createdAt < $1.createdAt }
            .suffix(maximumNotificationsPerSync)
            .map { drop in
                let titleName = titlesByID[drop.titleID]?.title ?? "a show"
                let note = drop.note.trimmingCharacters(in: .whitespacesAndNewlines)
                let heading = groupName.isEmpty
                    ? "\(drop.senderName) recommended \(titleName)"
                    : "\(drop.senderName) in \(groupName)"
                let body = note.isEmpty
                    ? "Recommended \(titleName) to watch together."
                    : "\(titleName): “\(note)”"
                return CircleDropNotification(
                    id: drop.id,
                    title: heading,
                    body: body,
                    titleID: drop.titleID
                )
            }
    }
}

enum PartnerActivitySeenState {
    static func appending(
        _ newIDs: [SharedActivity.ID],
        to existingIDs: [SharedActivity.ID],
        limit: Int = 500
    ) -> [SharedActivity.ID] {
        let newIDSet = Set(newIDs)
        return Array((existingIDs.filter { !newIDSet.contains($0) } + newIDs).suffix(limit))
    }
}

struct PartnerActivityNotification: Hashable, Sendable {
    let id: SharedActivity.ID
    let memberName: String
    let activityDescription: String
    let titleID: MediaTitle.ID?
}

enum PartnerActivityNotificationPlanner {
    private static let maximumAge: TimeInterval = 24 * 60 * 60
    private static let maximumFutureClockSkew: TimeInterval = 5 * 60
    private static let maximumNotificationsPerSync = 3

    static func notifications(
        for activities: [SharedActivity],
        in space: SharedSpace,
        excluding seenActivityIDs: Set<SharedActivity.ID>,
        now: Date
    ) -> [PartnerActivityNotification] {
        let currentMemberID = space.resolvedCurrentMemberID
        let membersByID = space.members.keyedByKeepingFirst(\.id)

        return activities
            .filter { activity in
                guard activity.kind == .watchedTogether,
                      activity.memberID != currentMemberID,
                      !seenActivityIDs.contains(activity.id),
                      let occurredAt = activity.occurredAt else {
                    return false
                }
                // Stale activity is not worth interrupting for, and a small amount of
                // future skew is expected when the partner's clock runs ahead of ours.
                let age = now.timeIntervalSince(occurredAt)
                return age <= maximumAge && age >= -maximumFutureClockSkew
            }
            .sorted {
                ($0.occurredAt ?? .distantPast) < ($1.occurredAt ?? .distantPast)
            }
            .suffix(maximumNotificationsPerSync)
            .map { activity in
                let member = membersByID[activity.memberID]
                let memberName = member?.id == "local-user"
                    || member?.name.localizedCaseInsensitiveCompare("You") == .orderedSame
                    ? "Your partner"
                    : member?.name ?? "Your partner"
                return PartnerActivityNotification(
                    id: activity.id,
                    memberName: memberName,
                    activityDescription: activity.description.prefix(1).uppercased()
                        + String(activity.description.dropFirst()),
                    titleID: activity.titleID
                )
            }
    }
}
