import SwiftUI

/// Clean Apple TV-style social tab: matches with your partner, pending circle picks, and friend drops.
struct CircleHomeView: View {
    @Environment(AppModel.self) private var model
    @Binding var audience: WatchingAudience
    let sharingService: any PartnerSharingProviding

    @State private var path = NavigationPath()
    @State private var showsInvite = false
    @State private var showsNewGroup = false

    private var matchedTitles: [MediaTitle] {
        model.suggestionVoteBoard.matchedTitleIDs.compactMap(model.mediaTitle(withID:))
    }

    private var waitingTitles: [MediaTitle] {
        model.suggestionVoteBoard.awaitingMyAnswerTitleIDs.compactMap(model.mediaTitle(withID:))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    WatchGroupsStripView(
                        groups: model.watchGroups,
                        activeGroupID: model.activeSharedSpaceID,
                        onSelect: { group in
                            model.selectWatchGroup(group.id)
                            if audience == .solo {
                                audience = group.members.count > 2 ? .circle : .couple
                            }
                        },
                        onCreateTapped: { showsNewGroup = true }
                    )

                    if model.togetherConnectionPhase != .connected {
                        inviteBanner
                    }

                    if !matchedTitles.isEmpty {
                        posterStripSection(
                            title: "Matches",
                            titles: matchedTitles
                        )
                    }

                    if !waitingTitles.isEmpty {
                        posterStripSection(
                            title: "Waiting on you",
                            titles: waitingTitles
                        )
                    }

                    dropsSection

                    if !model.sharedTitles.isEmpty {
                        posterStripSection(
                            title: "Shared list",
                            titles: model.sharedTitles
                        )
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 36)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Circle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AudienceMenuButton(audience: $audience)
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Invite to Circle", systemImage: "person.badge.plus") {
                        showsInvite = true
                    }
                    .accessibilityIdentifier("circle.invite")
                }
            }
            .navigationDestination(for: MediaTitle.self) { title in
                MediaDetailView(titleID: title.id)
            }
            .sheet(isPresented: $showsInvite) {
                PartnerInvitationView(
                    space: model.sharedSpace,
                    sharingService: sharingService
                )
            }
            .sheet(isPresented: $showsNewGroup) {
                CreateWatchGroupSheet { newGroup in
                    model.selectWatchGroup(newGroup.id)
                    if audience == .solo { audience = .circle }
                }
            }
        }
    }

    private var inviteBanner: some View {
        Button {
            showsInvite = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "person.2.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color(white: 0.25), in: Circle())

                VStack(alignment: .leading, spacing: 3) {
                    Text("Invite someone to watch")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Text("See which shows you both like.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("circle.invite-banner")
    }

    private func posterStripSection(title: String, titles: [MediaTitle]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(titles) { item in
                        Button {
                            path.append(item)
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                PosterArtwork(title: item, cornerRadius: 14, artworkOnly: true)
                                    .frame(width: 128, height: 186)

                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.92)],
                                    startPoint: .center,
                                    endPoint: .bottom
                                )
                                .clipShape(.rect(cornerRadius: 14))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                    Text(stripMeta(for: item))
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.7))
                                        .lineLimit(1)
                                }
                                .padding(10)
                            }
                            .frame(width: 128, height: 186)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var dropsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("From your circle")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            if model.circleDrops.isEmpty {
                Text("Tap Send on any show’s detail screen to pitch it to your Circle.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(model.circleDrops) { drop in
                        if let title = model.mediaTitle(withID: drop.titleID) {
                            dropRow(drop: drop, title: title)
                            if drop.id != model.circleDrops.last?.id {
                                Divider()
                                    .overlay(Color.white.opacity(0.1))
                            }
                        }
                    }
                }
            }
        }
    }

    private func dropRow(drop: CircleDrop, title: MediaTitle) -> some View {
        Button {
            path.append(title)
        } label: {
            HStack(spacing: 12) {
                PosterArtwork(title: title, cornerRadius: 10, artworkOnly: true)
                    .frame(width: 54, height: 78)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(drop.senderName): “\(drop.note)”")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(2)
                    Text("\(stripMeta(for: title)) · \(drop.createdAt.formatted(.relative(presentation: .named)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
    }

    private func stripMeta(for title: MediaTitle) -> String {
        if let provider = title.providers.first {
            return "\(provider.name) · \(title.runtimeMinutes)m"
        }
        return "\(title.runtimeMinutes)m"
    }
}

private struct WatchGroupsStripView: View {
    let groups: [SharedSpace]
    let activeGroupID: SharedSpace.ID
    let onSelect: (SharedSpace) -> Void
    let onCreateTapped: () -> Void

    private var heading: some View {
        Text("Your Groups")
            .font(.title3.weight(.bold))
            .foregroundStyle(.white)
    }

    private var newGroupButton: some View {
        Button(action: onCreateTapped) {
            Label("New", systemImage: "plus")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.white, in: Capsule())
                .minimumTouchTarget()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("circle.new-group")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    heading
                    Spacer()
                    newGroupButton
                }
                VStack(alignment: .leading) {
                    heading
                    newGroupButton
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(groups) { group in
                        let isActive = activeGroupID == group.id
                        Button {
                            onSelect(group)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: group.members.count > 2 ? "person.3.fill" : "person.2.fill")
                                    .font(.caption2.weight(.semibold))
                                Text(group.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isActive ? .black : .white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(
                                isActive ? Color.white : Color.white.opacity(0.1),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("circle.group-pill.\(group.id)")
                    }
                }
            }
        }
    }
}
