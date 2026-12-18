import CloudKit
import SwiftUI
import UIKit
import UserNotifications

struct PartnerShareLocation: Equatable, Sendable {
    let zoneName: String
    let ownerName: String
}

final class OpenTVAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    weak var model: AppModel?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Register for APNs so CloudKit CKSyncEngine database subscriptions deliver
        // silent pushes when a group member sends a show recommendation or votes.
        #if !targetEnvironment(simulator)
        application.registerForRemoteNotifications()
        #endif
        // A shake is the space switch, and UIKit's own shake-to-undo would otherwise eat
        // the same gesture behind a system alert. Nothing in the app edits text outside a
        // field that manages its own undo, so there is nothing to give up here.
        application.applicationSupportsShakeToEdit = false
        return true
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard CKNotification(fromRemoteNotificationDictionary: userInfo) != nil else {
            completionHandler(.noData)
            return
        }
        Task {
            await CloudKitSyncCoordinator.shared.start()
            guard let model, model.hasLoaded else {
                completionHandler(.noData)
                return
            }
            await model.applyLatestCloudSharedState()
            await model.flushPendingPersistence()
            completionHandler(.newData)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = PartnerSceneDelegate.self
        return configuration
    }
}

final class PartnerSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata {
            PartnerShareInbox.shared.receive(metadata)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        PartnerShareInbox.shared.receive(metadata)
    }
}

/// Scene connection can precede both the SwiftUI view and restoration of the saved library.
@MainActor
final class PartnerShareInbox {
    static let shared = PartnerShareInbox()
    typealias Outcome = Result<PartnerShareLocation, PartnerSharingError>
    private var pending: [Outcome] = []
    private var handler: ((Outcome) -> Void)?
    private var accepting = Set<CKRecord.ID>()

    func attach(_ handler: @escaping (Outcome) -> Void) {
        self.handler = handler
        let buffered = pending
        pending.removeAll()
        buffered.forEach(handler)
    }

    func deliver(_ outcome: Outcome) {
        if let handler {
            handler(outcome)
        } else {
            pending.append(outcome)
        }
    }

    func receive(_ metadata: CKShare.Metadata) {
        guard metadata.containerIdentifier == CloudKitPartnerSharingService.containerIdentifier,
              let root = metadata.hierarchicalRootRecordID, root.recordName == "space-root",
              root.zoneID.zoneName.hasPrefix("partner-"), metadata.participantRole != .owner else {
            deliver(.failure(.acceptanceUnavailable))
            return
        }
        guard accepting.insert(root).inserted else { return }
        Task {
            defer { accepting.remove(root) }
            do {
                if metadata.participantStatus != .accepted {
                    try await CloudKitPartnerSharingService().accept(metadata: metadata)
                }
                deliver(.success(PartnerShareLocation(
                    zoneName: root.zoneID.zoneName, ownerName: root.zoneID.ownerName
                )))
            } catch {
                deliver(.failure(.acceptanceUnavailable))
            }
        }
    }
}

@main
struct OpenTVTrackerApp: App {
    @UIApplicationDelegateAdaptor(OpenTVAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: AppModel
    private let partnerSharingService: any PartnerSharingProviding
    private let allowsRemoteArtwork: Bool
    private let forcesTrailerPlaybackFailure: Bool

    init() {
        #if DEBUG
        let processInfo = ProcessInfo.processInfo
        let isBulkWatchUITest = processInfo.arguments.contains("-ui-testing-bulk-watch")
        let isFirstRunUITest = processInfo.arguments.contains("-ui-testing-first-run")
        let isCoreJourneyUITest = processInfo.arguments.contains("-ui-testing-core-journeys")
        let uiTestSeed: LibrarySnapshot? = if isBulkWatchUITest {
            .bulkWatchUITest
        } else if isFirstRunUITest {
            .firstRunUITest
        } else if isCoreJourneyUITest {
            .coreJourneyUITest
        } else {
            nil
        }

        if let uiTestSeed {
            _model = State(initialValue: AppModel(
                store: MemoryLibraryStore(),
                recommendationService: DeterministicRecommendationService(),
                sharedConversationNotifier: NoopSharedConversationNotifier(),
                reminderScheduler: NoopReminderScheduler(),
                partnerActivityNotifier: NoopPartnerActivityNotifier(),
                catalogService: LocalCatalogService(titles: uiTestSeed.titles),
                traktService: UnconfiguredTraktSyncService(),
                seed: uiTestSeed
            ))
        } else {
            _model = State(initialValue: AppModel())
        }
        partnerSharingService = uiTestSeed != nil
            || processInfo.environment["XCTestConfigurationFilePath"] != nil
            ? PreviewPartnerSharingService()
            : CloudKitPartnerSharingService()
        allowsRemoteArtwork = uiTestSeed == nil
        forcesTrailerPlaybackFailure = isCoreJourneyUITest
        #else
        _model = State(initialValue: AppModel())
        partnerSharingService = CloudKitPartnerSharingService()
        allowsRemoteArtwork = true
        forcesTrailerPlaybackFailure = false
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(partnerSharingService: partnerSharingService)
                .environment(model)
                .environment(\.allowsRemoteArtwork, allowsRemoteArtwork)
                .environment(\.forcesTrailerPlaybackFailure, forcesTrailerPlaybackFailure)
                .task {
                    appDelegate.model = model
                    await model.load()
                    var joinedDuringLaunch = false
                    PartnerShareInbox.shared.attach { outcome in
                        switch outcome {
                        case .success(let location):
                            joinedDuringLaunch = true
                            model.acceptPartnerShare(location)
                        case .failure(let error): model.persistenceError = error.localizedDescription
                        }
                    }
                    if !joinedDuringLaunch { await model.startCloudSyncIfNeeded() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .openTVCloudSharedStateChanged)) { _ in
                    Task { await model.applyLatestCloudSharedState() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .openTVCloudShareRequiresInvitation)) { event in
                    if let zoneID = event.object as? CKRecordZone.ID {
                        model.markPartnerReinvitationRequired(for: zoneID)
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .inactive || phase == .background {
                        Task { await model.prepareForSuspension() }
                        return
                    }
                    guard phase == .active else { return }
                    Task {
                        await model.startCloudSyncIfNeeded()
                        await model.refreshReminderCapability()
                        await model.refreshReminders()
                        model.publishWidgetSnapshot()
                    }
                }
        }
    }
}
