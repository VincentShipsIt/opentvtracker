import XCTest
@testable import OpenTVTracker

final class DiscoveryAssistantTests: XCTestCase {
    private let defaultProviderIDs: Set<StreamingProvider.ID> = [
        StreamingProvider.netflix.id,
        StreamingProvider.primeVideo.id,
        StreamingProvider.appleTV.id
    ]

    func testParserUnderstandsKindMoodAndRuntime() {
        let intent = DiscoveryAssistantEngine.parse("A funny show under 60 minutes")

        XCTAssertEqual(intent.kind, .series)
        XCTAssertEqual(intent.mood, .funny)
        XCTAssertEqual(intent.maximumRuntimeMinutes, 60)
    }

    func testAssistantHonorsSelectedServicesAndRating() {
        let response = DiscoveryAssistantEngine.respond(
            to: "A highly rated movie",
            titles: LibrarySnapshot.sample.titles,
            selectedProviderIDs: [StreamingProvider.primeVideo.id],
            tasteProfiles: LibrarySnapshot.sample.sharedSpace.tasteProfiles ?? []
        )

        XCTAssertFalse(response.matches.isEmpty)
        XCTAssertTrue(response.matches.allSatisfy { $0.title.kind == .movie })
        XCTAssertTrue(response.matches.allSatisfy { $0.title.rating >= 7.5 })
        XCTAssertTrue(response.matches.allSatisfy { match in
            match.title.providers.contains(where: { $0.id == StreamingProvider.primeVideo.id })
        })
    }

    func testAssistantUsesBothTasteProfilesForSharedRequest() {
        let shared = DiscoveryAssistantEngine.respond(
            to: "Something thoughtful we would both like",
            titles: LibrarySnapshot.sample.titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: LibrarySnapshot.sample.sharedSpace.tasteProfiles ?? []
        )
        let personal = DiscoveryAssistantEngine.respond(
            to: "Something thoughtful",
            titles: LibrarySnapshot.sample.titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: LibrarySnapshot.sample.sharedSpace.tasteProfiles ?? []
        )

        XCTAssertFalse(shared.matches.isEmpty)
        XCTAssertNotEqual(shared.matches.map(\.score), personal.matches.map(\.score))
    }

    func testGroupPromptPreservesUserTextAndMatchesCatalogGenreNames() throws {
        var title = try XCTUnwrap(LibrarySnapshot.sample.titles.first { $0.id == "severance" })
        title.genres = ["Sci-Fi & Fantasy"]
        var conversation = DiscoveryConversation()
        let turn = conversation.ask(
            "Mind-bending sci-fi like Severance",
            titles: [title],
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: [],
            forGroup: true
        )
        XCTAssertEqual(turn.prompt, "Mind-bending sci-fi like Severance")
        XCTAssertEqual(turn.response.matches.first?.title.id, title.id)
    }

    func testAssistantReturnsClearEmptyState() {
        let response = DiscoveryAssistantEngine.respond(
            to: "A movie rated above 9.9 under 10 minutes",
            titles: LibrarySnapshot.sample.titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: []
        )

        XCTAssertTrue(response.matches.isEmpty)
        XCTAssertTrue(response.summary.contains("No exact match"))
    }

    func testParserTreatsNegatedGenresAsExclusions() {
        let intent = DiscoveryAssistantEngine.parse("A show with no sci-fi, comedy instead")

        XCTAssertEqual(intent.excludedGenres, ["Sci-Fi"])
        XCTAssertEqual(intent.genres, ["Comedy"])
    }

    func testAssistantNeverReturnsAnExcludedGenre() {
        let response = DiscoveryAssistantEngine.respond(
            to: "A show, not sci-fi",
            titles: LibrarySnapshot.sample.titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: []
        )

        XCTAssertFalse(response.matches.isEmpty)
        XCTAssertTrue(response.matches.allSatisfy { $0.title.kind == .series })
        XCTAssertTrue(response.matches.allSatisfy { !$0.title.genres.contains("Sci-Fi") })
    }

    func testRefinedIntentKeepsEarlierConstraintsAndLetsFollowUpOverride() {
        let base = DiscoveryAssistantEngine.parse("A funny show under 60 minutes")
        let refined = base.refined(by: DiscoveryAssistantEngine.parse("make it a movie"))

        XCTAssertEqual(refined.kind, .movie)
        XCTAssertEqual(refined.mood, .funny)
        XCTAssertEqual(refined.maximumRuntimeMinutes, 60)
    }

    func testRefinedIntentSwapsRuledOutGenreForNewOne() {
        let base = DiscoveryAssistantEngine.parse("A sci-fi show")
        let refined = base.refined(by: DiscoveryAssistantEngine.parse("no sci-fi, comedy instead"))

        XCTAssertEqual(refined.genres, ["Comedy"])
        XCTAssertEqual(refined.excludedGenres, ["Sci-Fi"])
    }

    func testSuggestionsReturnThreeDistinctEligibleTitles() {
        let suggestions = DiscoveryAssistantEngine.suggestions(
            titles: LibrarySnapshot.sample.titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: []
        )

        XCTAssertEqual(suggestions.count, 3)
        XCTAssertEqual(Set(suggestions.map(\.id)).count, 3)
        XCTAssertTrue(suggestions.allSatisfy { $0.title.isRecommendationEligible })
        XCTAssertEqual(suggestions.map(\.score), suggestions.map(\.score).sorted(by: >))
    }

    func testSuggestionsAreEmptyWithoutSelectedServices() {
        let suggestions = DiscoveryAssistantEngine.suggestions(
            titles: LibrarySnapshot.sample.titles,
            selectedProviderIDs: [],
            tasteProfiles: []
        )

        XCTAssertTrue(suggestions.isEmpty)
    }

    func testConversationRefinesAndDoesNotRepeatSuggestedTitles() {
        let titles = LibrarySnapshot.sample.titles
        let all = DiscoveryAssistantEngine.respond(
            to: "A show",
            titles: titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: [],
            limit: 10
        ).matches
        XCTAssertGreaterThan(all.count, 2)

        var conversation = DiscoveryConversation()
        let first = conversation.ask(
            "A show",
            titles: titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: [],
            limit: 2
        )
        let second = conversation.ask(
            "another one",
            titles: titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: [],
            limit: 10
        )

        XCTAssertEqual(conversation.turns.count, 2)
        XCTAssertEqual(first.response.matches.count, 2)
        XCTAssertEqual(second.response.matches.count, all.count - 2)
        XCTAssertTrue(second.response.matches.allSatisfy { $0.title.kind == .series })
        XCTAssertTrue(
            Set(first.response.matches.map(\.id)).isDisjoint(with: Set(second.response.matches.map(\.id)))
        )
    }

    func testConversationResetForgetsEarlierConstraints() {
        let titles = LibrarySnapshot.sample.titles
        var conversation = DiscoveryConversation()
        conversation.ask(
            "A movie",
            titles: titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: []
        )
        conversation.reset()
        let turn = conversation.ask(
            "A show",
            titles: titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: []
        )

        XCTAssertEqual(conversation.turns.count, 1)
        XCTAssertFalse(turn.response.matches.isEmpty)
        XCTAssertTrue(turn.response.matches.allSatisfy { $0.title.kind == .series })
    }

    func testFollowUpWithInsteadReplacesEarlierGenreButAlsoAddsOne() {
        let base = DiscoveryAssistantEngine.parse("A sci-fi show")

        let replaced = base.refined(by: DiscoveryAssistantEngine.parse("comedy instead"))
        let added = base.refined(by: DiscoveryAssistantEngine.parse("also comedy"))

        XCTAssertEqual(replaced.genres, ["Comedy"])
        XCTAssertEqual(added.genres, ["Sci-Fi", "Comedy"])
    }

    func testNegationCoversEveryGenreInACoordinatedList() {
        let intent = DiscoveryAssistantEngine.parse("A show with no sci-fi or horror")

        XCTAssertEqual(intent.excludedGenres, ["Sci-Fi", "Horror"])
        XCTAssertTrue(intent.genres.isEmpty)
    }

    func testNegationDoesNotLeakPastUnrelatedWords() {
        let intent = DiscoveryAssistantEngine.parse("Not too long and sci-fi")

        XCTAssertEqual(intent.genres, ["Sci-Fi"])
        XCTAssertTrue(intent.excludedGenres.isEmpty)
    }

    func testSuggestionsIgnoreDuplicateTitles() {
        let titles = LibrarySnapshot.sample.titles
        let suggestions = DiscoveryAssistantEngine.suggestions(
            titles: titles + titles,
            selectedProviderIDs: defaultProviderIDs,
            tasteProfiles: []
        )

        XCTAssertEqual(Set(suggestions.map(\.id)).count, suggestions.count)
    }
}

extension DiscoveryAssistantTests {
    @MainActor
    func testSwipeContextChangesWhenLocalGroupJoinsInPlace() {
        let model = AppModel(store: MemoryLibraryStore(), seed: .sample)
        let local = model.swipeContext(for: .couple)
        model.sharedSpace.cloudZoneName = "primary"
        model.sharedSpace.cloudOwnerName = "alice"
        let joined = model.swipeContext(for: .couple)
        XCTAssertEqual(joined.groupID, local.groupID)
        XCTAssertNotEqual(joined, local)
        model.sharedSpace.cloudOwnerName = "bob"
        XCTAssertNotEqual(model.swipeContext(for: .couple), joined)
        XCTAssertNotEqual(model.swipeContext(for: .solo), model.swipeContext(for: .couple))
    }
}
