import Foundation

/// Who you are picking a show for right now.
enum WatchingAudience: String, CaseIterable, Hashable, Identifiable, Codable, Sendable {
    case couple
    case circle
    case solo

    var id: Self { self }

    var label: String {
        switch self {
        case .couple: "Us"
        case .circle: "Circle"
        case .solo: "Solo"
        }
    }

    var menuSubtitle: String {
        switch self {
        case .couple: "You & partner"
        case .circle: "Close circle"
        case .solo: "Just you"
        }
    }

    var symbol: String {
        switch self {
        case .couple: "heart.fill"
        case .circle: "person.3.fill"
        case .solo: "person.fill"
        }
    }

    var prefersSharedTastes: Bool {
        self != .solo
    }
}

/// A show recommended directly to your partner or close circle with an optional short note.
struct CircleDrop: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let titleID: MediaTitle.ID
    let senderID: SpaceMember.ID
    let senderName: String
    let senderInitials: String
    let note: String
    let createdAt: Date
}

enum CircleDropReconciler {
    static func merge(remote: [CircleDrop], local: [CircleDrop]) -> [CircleDrop] {
        var byID: [String: CircleDrop] = [:]
        for drop in remote + local {
            if let existing = byID[drop.id], existing.createdAt > drop.createdAt {
                continue
            }
            byID[drop.id] = drop
        }
        return byID.values.sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
    }
}

/// How one member felt about a suggested title.
enum SuggestionVoteChoice: String, Codable, CaseIterable, Sendable {
    case like
    case maybe
    case pass

    var label: String {
        switch self {
        case .like: "Yes"
        case .maybe: "Maybe"
        case .pass: "Pass"
        }
    }

    var symbol: String {
        switch self {
        case .like: "hand.thumbsup.fill"
        case .maybe: "questionmark.circle.fill"
        case .pass: "hand.thumbsdown.fill"
        }
    }
}

/// One member's vote on one title. Stored inside the shared space payload, so it needs no
/// new CloudKit record type. A member has at most one vote per title; the latest wins.
struct SharedSuggestionVote: Codable, Hashable, Identifiable, Sendable {
    let titleID: MediaTitle.ID
    let memberID: SpaceMember.ID
    var choice: SuggestionVoteChoice
    var votedAt: Date
    // Keep an undo in the merge stream until every device has seen it.
    var isRemoved: Bool?

    var id: String { Self.id(titleID: titleID, memberID: memberID) }

    static func id(titleID: MediaTitle.ID, memberID: SpaceMember.ID) -> String {
        "\(memberID):\(titleID)"
    }
}

enum SuggestionVoteReconciler {
    /// Keeps the most recent vote per member and title, so either device can change its mind.
    static func merge(
        remote: [SharedSuggestionVote],
        local: [SharedSuggestionVote]
    ) -> [SharedSuggestionVote] {
        var votesByID: [String: SharedSuggestionVote] = [:]
        for vote in remote + local {
            if let existing = votesByID[vote.id], existing.votedAt > vote.votedAt {
                continue
            }
            votesByID[vote.id] = vote
        }
        return votesByID.values.sorted { ($0.votedAt, $0.id) < ($1.votedAt, $1.id) }
    }
}

extension SuggestionVoteReconciler {
    /// Votes cast before a partner joined carry the placeholder member ID. Once the current
    /// member has a real ID they are theirs, and a later vote under the real ID still wins.
    static func adoptingPlaceholder(
        _ votes: [SharedSuggestionVote],
        as memberID: SpaceMember.ID
    ) -> [SharedSuggestionVote] {
        guard memberID != SharedSpace.localMemberID else { return votes }
        let adopted = votes.map { vote -> SharedSuggestionVote in
            guard vote.memberID == SharedSpace.localMemberID else { return vote }
            return SharedSuggestionVote(
                titleID: vote.titleID,
                memberID: memberID,
                choice: vote.choice,
                votedAt: vote.votedAt,
                isRemoved: vote.isRemoved
            )
        }
        return merge(remote: [], local: adopted)
    }
}

/// Keeps today's picks steady while the catalog loads, so a card you voted on does not
/// vanish when a higher-ranked title arrives. New titles only fill open slots.
enum DailySuggestionPicker {
    static func stable(
        current: [DiscoveryAssistantMatch],
        fresh: [DiscoveryAssistantMatch],
        count: Int = 3
    ) -> [DiscoveryAssistantMatch] {
        var picks = Array(current.prefix(count))
        var seenIDs = Set(picks.map(\.id))
        for match in fresh where picks.count < count && seenIDs.insert(match.id).inserted {
            picks.append(match)
        }
        return picks
    }
}

/// Where a title stands between two people.
enum SuggestionVerdict: Equatable, Sendable {
    /// Nobody has voted yet.
    case open
    case waitingForPartner
    case waitingForYou
    /// Both said yes.
    case match
    /// Somebody passed, so it is off the table.
    case passed
    /// Both voted and at least one is unsure.
    case undecided
}

/// A read-only view of the votes from the current member's point of view.
struct SuggestionVoteBoard: Equatable, Sendable {
    let votes: [SharedSuggestionVote]
    let currentMemberID: SpaceMember.ID

    func myChoice(for titleID: MediaTitle.ID) -> SuggestionVoteChoice? {
        latestVote(for: titleID) { $0.memberID == currentMemberID }?.choice
    }

    func partnerChoice(for titleID: MediaTitle.ID) -> SuggestionVoteChoice? {
        latestVote(for: titleID) { $0.memberID != currentMemberID }?.choice
    }

    /// Every member's latest vote for a title, preserving distinct close-circle members.
    func votesByMember(for titleID: MediaTitle.ID) -> [SpaceMember.ID: SuggestionVoteChoice] {
        var latestByMember: [SpaceMember.ID: SharedSuggestionVote] = [:]
        for vote in votes where vote.titleID == titleID {
            if let existing = latestByMember[vote.memberID], existing.votedAt > vote.votedAt {
                continue
            }
            latestByMember[vote.memberID] = vote
        }
        return latestByMember.mapValues(\.choice)
    }

    /// Member IDs who liked this title (including the current user when applicable).
    func likedMemberIDs(for titleID: MediaTitle.ID) -> [SpaceMember.ID] {
        votesByMember(for: titleID)
            .filter { $0.value == .like }
            .map(\.key)
            .sorted()
    }

    /// Other members (partner or close circle) who liked this title.
    func otherLikedMemberIDs(for titleID: MediaTitle.ID) -> [SpaceMember.ID] {
        likedMemberIDs(for: titleID).filter { $0 != currentMemberID }
    }

    func likeCount(for titleID: MediaTitle.ID) -> Int {
        likedMemberIDs(for: titleID).count
    }

    /// True when the current user and at least one other member both liked this title.
    func isMatched(for titleID: MediaTitle.ID) -> Bool {
        myChoice(for: titleID) == .like && !otherLikedMemberIDs(for: titleID).isEmpty
    }

    func verdict(for titleID: MediaTitle.ID) -> SuggestionVerdict {
        switch (myChoice(for: titleID), partnerChoice(for: titleID)) {
        case (nil, nil): .open
        case (.some, nil): .waitingForPartner
        case (nil, .some): .waitingForYou
        case (.like, .like): .match
        case (.pass, _), (_, .pass): .passed
        default: .undecided
        }
    }

    /// Titles liked by me and at least one other member, newest agreement first.
    var matchedTitleIDs: [MediaTitle.ID] {
        let candidates = Set(votes.map(\.titleID))
        return candidates
            .filter { isMatched(for: $0) }
            .sorted { agreementDate(for: $0) > agreementDate(for: $1) }
    }

    /// A pass from a third member does not cancel another member’s invitation.
    var awaitingMyAnswerTitleIDs: [MediaTitle.ID] {
        let candidates = Set(votes.map(\.titleID))
        return candidates
            .filter { titleID in
                let choices = votesByMember(for: titleID)
                return choices[currentMemberID] == nil && choices.values.contains { $0 != .pass }
            }
            .sorted()
    }

    private func latestVote(
        for titleID: MediaTitle.ID,
        where belongs: (SharedSuggestionVote) -> Bool
    ) -> SharedSuggestionVote? {
        votes
            .filter { $0.titleID == titleID && belongs($0) }
            .max { $0.votedAt < $1.votedAt }
    }

    private func agreementDate(for titleID: MediaTitle.ID) -> Date {
        let likes = Set(likedMemberIDs(for: titleID))
        return votes
            .filter { $0.titleID == titleID && likes.contains($0.memberID) && $0.choice == .like }
            .map(\.votedAt)
            .max() ?? .distantPast
    }
}
