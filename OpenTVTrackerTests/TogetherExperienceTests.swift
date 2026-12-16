import XCTest
@testable import OpenTVTracker

@MainActor
final class TogetherExperienceTests: XCTestCase {
    func testPartnerInvitationRequestGateRejectsOverlappingRequests() {
        var gate = PartnerInvitationRequestGate()

        XCTAssertTrue(gate.begin())
        XCTAssertTrue(gate.isRunning)
        XCTAssertFalse(gate.begin())

        gate.finish()

        XCTAssertFalse(gate.isRunning)
        XCTAssertTrue(gate.begin())
    }

    func testConnectionPhaseTracksMembershipLifecycle() {
        let model = AppModel(store: MemoryLibraryStore(), seed: .empty)

        XCTAssertEqual(model.togetherConnectionPhase, .unconnected)

        model.sharedSpace.membershipState = .pending
        XCTAssertEqual(model.togetherConnectionPhase, .waitingForPartner)

        model.sharedSpace.membershipState = .accepted
        XCTAssertEqual(model.togetherConnectionPhase, .connected)

        model.sharedSpace.membershipState = .revoked
        XCTAssertEqual(model.togetherConnectionPhase, .revoked)

        model.sharedSpace.membershipState = .expired
        XCTAssertEqual(model.togetherConnectionPhase, .expired)

        model.sharedSpace.membershipState = .left
        XCTAssertEqual(model.togetherConnectionPhase, .left)
    }

    func testZoneRecreationRequiresOwnerToCreateFreshInvitation() {
        var snapshot = LibrarySnapshot.empty
        snapshot.sharedSpace.isCurrentUserShareOwner = true
        snapshot.sharedSpace.isCloudSharingEnabled = true
        snapshot.sharedSpace.membershipState = .accepted
        let model = AppModel(store: MemoryLibraryStore(), seed: snapshot)

        model.markPartnerReinvitationRequired()

        XCTAssertEqual(model.togetherConnectionPhase, .expired)
        XCTAssertTrue(model.sharedSpace.isCloudSharingEnabled)
    }

    func testMemberProgressIsScopedAndIgnoresSupersededEvents() throws {
        var snapshot = LibrarySnapshot.sample
        let titleIndex = try XCTUnwrap(snapshot.titles.firstIndex(where: { $0.id == "severance" }))
        snapshot.titles[titleIndex].seasons = Self.episodeTrackingSeasons
        snapshot.sharedSpace.watchEvents = Self.memberWatchEvents
        let model = AppModel(store: MemoryLibraryStore(), seed: snapshot)
        let title = try XCTUnwrap(model.mediaTitle(withID: "severance"))

        let currentUser = model.togetherMemberProgressSummary(for: title, memberID: "vincent")
        let partner = model.togetherMemberProgressSummary(for: title, memberID: "partner")

        XCTAssertEqual(currentUser.label, "1 of 4 episodes")
        XCTAssertEqual(currentUser.fraction, 0.25, accuracy: 0.001)
        XCTAssertEqual(partner.label, "2 of 4 episodes")
        XCTAssertEqual(partner.fraction, 0.5, accuracy: 0.001)
    }

    func testMemberProgressIgnoresSpecialsAndUnknownEpisodes() throws {
        var snapshot = LibrarySnapshot.sample
        let titleIndex = try XCTUnwrap(snapshot.titles.firstIndex(where: { $0.id == "severance" }))
        snapshot.titles[titleIndex].seasons = Self.episodeTrackingSeasons
        snapshot.sharedSpace.watchEvents = [
            Self.watchEvent(id: "regular", memberID: "partner", season: 1, episode: 1, timestamp: 1),
            Self.watchEvent(id: "special", memberID: "partner", season: 0, episode: 1, timestamp: 2),
            Self.watchEvent(id: "unknown", memberID: "partner", season: 3, episode: 1, timestamp: 3)
        ]
        let model = AppModel(store: MemoryLibraryStore(), seed: snapshot)
        let title = try XCTUnwrap(model.mediaTitle(withID: "severance"))

        let summary = model.togetherMemberProgressSummary(for: title, memberID: "partner")

        XCTAssertEqual(summary.label, "1 of 4 episodes")
        XCTAssertEqual(summary.fraction, 0.25, accuracy: 0.001)
    }

    func testProgressFallbackUsesPersonalStateOnlyForCurrentMember() throws {
        var snapshot = LibrarySnapshot.sample
        snapshot.sharedSpace.watchEvents = []
        let model = AppModel(store: MemoryLibraryStore(), seed: snapshot)
        let title = try XCTUnwrap(model.mediaTitle(withID: "past-lives"))

        let currentUser = model.togetherMemberProgressSummary(for: title, memberID: "vincent")
        let partner = model.togetherMemberProgressSummary(for: title, memberID: "partner")

        XCTAssertEqual(currentUser, model.progressSummary(for: title))
        XCTAssertEqual(partner, MediaProgressSummary(label: "No progress yet", fraction: 0))
    }

    private static let memberWatchEvents = [
        watchEvent(id: "vincent-1", memberID: "vincent", season: 1, episode: 1, timestamp: 1),
        watchEvent(id: "vincent-2", memberID: "vincent", season: 1, episode: 2, timestamp: 2),
        SharedWatchEvent(
            id: "vincent-correction",
            titleID: "severance",
            memberID: "vincent",
            kind: .correction,
            season: 1,
            episode: 2,
            occurredAt: Date(timeIntervalSince1970: 3),
            supersedesEventID: "vincent-2"
        ),
        watchEvent(id: "partner-1", memberID: "partner", season: 1, episode: 1, timestamp: 4),
        watchEvent(id: "partner-2", memberID: "partner", season: 2, episode: 1, timestamp: 5)
    ]

    private static let episodeTrackingSeasons = [
        SeasonSummary(
            id: "season-1",
            number: 1,
            title: "Season 1",
            episodes: [
                EpisodeSummary(id: "s1e1", number: 1, title: "Episode 1", airDate: nil, runtimeMinutes: 50),
                EpisodeSummary(id: "s1e2", number: 2, title: "Episode 2", airDate: nil, runtimeMinutes: 52)
            ]
        ),
        SeasonSummary(
            id: "season-2",
            number: 2,
            title: "Season 2",
            episodes: [
                EpisodeSummary(id: "s2e1", number: 1, title: "Episode 1", airDate: nil, runtimeMinutes: 48),
                EpisodeSummary(id: "s2e2", number: 2, title: "Episode 2", airDate: nil, runtimeMinutes: 54)
            ]
        )
    ]

    private static func watchEvent(
        id: String,
        memberID: String,
        season: Int,
        episode: Int,
        timestamp: TimeInterval
    ) -> SharedWatchEvent {
        SharedWatchEvent(
            id: id,
            titleID: "severance",
            memberID: memberID,
            kind: .watched,
            season: season,
            episode: episode,
            occurredAt: Date(timeIntervalSince1970: timestamp),
            supersedesEventID: nil
        )
    }
}

extension TogetherExperienceTests {
    func testSoloVoteSurvivesReloadWithoutTouchingSharedVotes() throws {
        let model = AppModel(store: MemoryLibraryStore(), seed: .sample)
        let title = try XCTUnwrap(model.titles.first)
        model.castSuggestionVote(.pass, for: title, audience: .circle)
        let before = model.sharedSpace
        model.castSuggestionVote(.like, for: title, audience: .solo)
        let data = try JSONEncoder().encode(model.snapshot)
        let reloaded = AppModel(store: MemoryLibraryStore(), seed: try JSONDecoder().decode(LibrarySnapshot.self, from: data))
        XCTAssertEqual(reloaded.voteBoard(for: .solo).myChoice(for: title.id), .like)
        XCTAssertEqual(reloaded.suggestionVoteBoard.myChoice(for: title.id), .pass)
        reloaded.clearSuggestionVote(for: title.id, audience: .solo)
        XCTAssertNil(reloaded.voteBoard(for: .solo).myChoice(for: title.id))
        XCTAssertEqual(reloaded.sharedSpace, before)
    }

    func testJoiningAnotherOwnerDoesNotForwardCircleData() throws {
        let model = AppModel(store: MemoryLibraryStore(), seed: .sample)
        model.dropToCircle(try XCTUnwrap(model.titles.first), note: "Private")
        var space = model.sharedSpace
        space.isCloudSharingEnabled = true
        space.isCurrentUserShareOwner = false
        space.cloudZoneName = "same-name"
        space.cloudOwnerName = "first"
        let same = PartnerShareLocation(zoneName: "same-name", ownerName: "first")
        XCTAssertEqual(space.joining(same, as: model.currentMember), space)
        let other = PartnerShareLocation(zoneName: "same-name", ownerName: "second")
        let joined = space.joining(other, as: model.currentMember)
        XCTAssertNil(joined.circleDrops)
        XCTAssertNil(joined.suggestionVotes)
        XCTAssertNil(joined.titleMetadata)
        XCTAssertEqual(joined.cloudOwnerName, "second")
    }
}

extension TogetherExperienceTests {
    func testUndoWinsAgainstCachedLikeAndAllowsAnotherVote() throws {
        let model = AppModel(store: MemoryLibraryStore(), seed: .sample)
        let title = try XCTUnwrap(model.titles.first)
        model.castSuggestionVote(.like, for: title)
        let server = model.sharedSpace
        model.clearSuggestionVote(for: title.id)
        let undo = try CloudSyncPayloadCodec.decode(CloudSyncPayloadCodec.encode(model.sharedSpace))
        model.sharedSpace = CloudSyncPayloadCodec.merge(server: server, local: undo)
        XCTAssertNil(model.suggestionVoteBoard.myChoice(for: title.id))
        model.castSuggestionVote(.like, for: title)
        model.sharedSpace = CloudSyncPayloadCodec.merge(server: undo, local: model.sharedSpace)
        XCTAssertEqual(model.suggestionVoteBoard.myChoice(for: title.id), .like)
    }

    func testSearchOnlyPitchRemainsAccessibleAfterSearchClears() throws {
        let model = AppModel(store: MemoryLibraryStore(), seed: .empty)
        let title = try XCTUnwrap(LibrarySnapshot.sample.titles.first)
        model.catalogSearchResults = [title]
        model.dropToCircle(title, note: "Tonight?")
        model.catalogSearchResults = []
        XCTAssertEqual(model.mediaTitle(withID: title.id)?.title, title.title)
    }

    func testPicksRespectsServicesFormatAndSearchRelevance() throws {
        var seed = LibrarySnapshot.empty
        seed.selectedProviderIDs = [StreamingProvider.netflix.id]
        let model = AppModel(store: MemoryLibraryStore(), seed: seed)
        var remote = Array(LibrarySnapshot.sample.titles.prefix(3))
        XCTAssertEqual(remote.count, 3)
        for index in remote.indices {
            remote[index].kind = .series
            remote[index].providers = [.netflix]
        }
        remote[1].providers = [.appleTV]
        model.catalogSearchResults = remote + remote
        model.catalogSearchQuery = "fuzzy"
        var filter = PicksFilterState()
        filter.kind = .movie
        XCTAssertTrue(model.rankedPicks(for: .solo, filter: filter, excludeVoted: false, searchText: "fuzzy").isEmpty)
        filter.kind = .series
        let results = model.rankedPicks(for: .solo, filter: filter, excludeVoted: false, searchText: "fuzzy")
        XCTAssertEqual(results.map(\.id), [remote[0].id, remote[2].id])
        model.titles = [remote[1]]
        XCTAssertTrue(model.rankedPicks(for: .solo, filter: filter, excludeVoted: false).isEmpty)
    }

    func testDeckExcludesDismissedAndCaughtUpWhileGridKeepsThem() {
        var seed = LibrarySnapshot.sample
        seed.selectedProviderIDs = []
        seed.titles = Array(seed.titles.prefix(2))
        seed.titles[0].isDismissed = true
        seed.titles[1].state = .caughtUp
        let model = AppModel(store: MemoryLibraryStore(), seed: seed)
        XCTAssertTrue(model.rankedPicks(for: .solo, filter: .init(), excludeVoted: true).isEmpty)
        XCTAssertEqual(model.rankedPicks(for: .solo, filter: .init(), excludeVoted: false).count, 2)
        XCTAssertTrue(PicksRuntimeFilter.short.matches(40))
        XCTAssertFalse(PicksRuntimeFilter.standard.matches(40))
        XCTAssertTrue(PicksRuntimeFilter.standard.matches(65))
        XCTAssertFalse(PicksRuntimeFilter.feature.matches(65))
    }
}
