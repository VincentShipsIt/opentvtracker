import SwiftUI

struct PartnerInvitationRequestGate {
    private(set) var isRunning = false

    mutating func begin() -> Bool {
        guard !isRunning else { return false }
        isRunning = true
        return true
    }

    mutating func finish() {
        isRunning = false
    }
}

struct PartnerInvitationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let space: SharedSpace
    let sharingService: any PartnerSharingProviding
    @State private var availability: PartnerSharingAvailability?
    @State private var invitationLinks: [PartnerInvitationLink] = []
    @State private var nearbyPairingRoute: NearbyPairingRoute?
    @State private var requestGate = PartnerInvitationRequestGate()
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackdrop()
                ScrollView {
                    VStack(spacing: 28) {
                        OpenTVMark()
                            .padding(.top, 36)

                        VStack(spacing: 12) {
                            Text(space.name)
                                .font(.largeTitle.bold())
                            Text(invitationDescription)
                                .font(.body)
                                .foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.center)

                        if availability == .available {
                            if model.sharedSpace.isCurrentUserShareOwner != false {
                                invitationLinksList
                                invitationAction
                            }
                            nearbyPairingActions
                        } else if availability == nil {
                            ProgressView("Checking iCloud…")
                        } else {
                            Button("Check again") {
                                Task { await refreshAvailability() }
                            }
                            .actionButton(prominent: true)
                        }

                        Label("Your personal library stays private.", systemImage: "lock.fill")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        if model.sharedSpace.isCurrentUserShareOwner == true,
                           model.sharedSpace.isCloudSharingEnabled {
                            Button("Revoke shared space", role: .destructive) {
                                beginRevokingInvitation()
                            }
                            .disabled(isWorking)
                        }

                        if model.sharedSpace.isCurrentUserShareOwner == false,
                           model.sharedSpace.resolvedMembershipState == .accepted {
                            Button("Leave shared space", role: .destructive) {
                                beginLeavingSpace()
                            }
                            .disabled(isWorking)
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(AppTheme.horizontalPadding)
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle("Connect partner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .task {
                await refreshAvailability()
                await refreshInvitationLinks()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task {
                    await refreshAvailability()
                    await refreshInvitationLinks()
                }
            }
            .sheet(item: $nearbyPairingRoute) { route in
                switch route {
                case .host(let invitationURL):
                    NearbyPartnerPairingView(
                        role: .host(
                            invitationURL: invitationURL,
                            displayName: currentMemberName,
                            spaceName: space.name
                        )
                    )
                case .join:
                    NearbyPartnerPairingView(role: .join)
                }
            }
        }
        .presentationBackground(.black)
        .tint(.white)
    }
}

private extension PartnerInvitationView {
    private var nearbyPairingActions: some View {
        VStack(spacing: 12) {
            if model.sharedSpace.isCurrentUserShareOwner != false,
               model.sharedSpace.resolvedMembershipState != .accepted {
                Button {
                    beginNearbyHosting()
                } label: {
                    if isWorking {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Label("Pair nearby", systemImage: "dot.radiowaves.left.and.right")
                            .frame(maxWidth: .infinity)
                    }
                }
                .actionButton()
                .disabled(isWorking || availability != .available)
                .accessibilityHint("Creates a fresh private invitation and a secure code to connect a nearby partner's iPhone")
            }

            if !model.sharedSpace.isCloudSharingEnabled {
                Button {
                    nearbyPairingRoute = .join
                } label: {
                    Label("Join partner nearby", systemImage: "iphone.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity)
                }
                .actionButton()
                .disabled(isWorking || availability != .available)
                .accessibilityHint("Finds a partner who is showing a nearby pairing code")
            }
        }
    }

    @ViewBuilder
    private var invitationLinksList: some View {
        if !invitationLinks.isEmpty {
            ContentPanel(cornerRadius: AppTheme.compactRadius) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(invitationLinks.enumerated()), id: \.element.id) { index, link in
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(index == 0 ? "Latest invitation" : "Private invitation")
                                    .font(.subheadline.weight(.semibold))
                                Text(link.createdAt, style: .relative)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            ShareLink(
                                item: link.url,
                                subject: Text("Join \(space.name) on OpenTV")
                            ) {
                                Label("Send again", systemImage: "square.and.arrow.up")
                            }
                            .font(.subheadline.weight(.semibold))
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("together.invitation-link")
                    }
                }
                .padding(16)
            }
            .accessibilityIdentifier("together.invitation-links")
        }
    }

    @ViewBuilder
    private var invitationAction: some View {
        Button {
            beginCreatingInvitation()
        } label: {
            if isWorking {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                Label(actionTitle, systemImage: "person.badge.plus")
                    .frame(maxWidth: .infinity)
            }
        }
        .actionButton(prominent: true)
        .disabled(isWorking || availability != .available)
    }

    private var actionTitle: String {
        invitationLinks.isEmpty ? "Create private invitation" : "Create another invitation"
    }

    private var invitationDescription: String {
        switch availability {
        case .iCloudAccountRequired:
            "Sign in to iCloud in Settings to share picks with a partner."
        case .notConfigured:
            "iCloud sharing is unavailable in this version of OpenTV."
        case .available:
            if model.sharedSpace.isCurrentUserShareOwner == false {
                "You’re sharing picks with your partner through iCloud."
            } else {
                "Invite someone to see which shows you both like. Share a private link or pair your iPhones nearby."
            }
        case nil:
            "Share picks and see which shows you both like."
        }
    }

    private var currentMemberName: String {
        model.sharedSpace.members.first(where: \.isCurrentUser)?.name ?? "Partner"
    }

    private var isWorking: Bool {
        requestGate.isRunning
    }

    private func beginNearbyHosting() {
        guard requestGate.begin() else { return }
        Task { await prepareNearbyHosting() }
    }

    private func beginCreatingInvitation() {
        guard requestGate.begin() else { return }
        Task { await createInvitation() }
    }

    private func beginRevokingInvitation() {
        guard requestGate.begin() else { return }
        Task { await revokeInvitation() }
    }

    private func beginLeavingSpace() {
        guard requestGate.begin() else { return }
        Task { await leaveSpace() }
    }

    private func requestInvitation() async -> URL? {
        defer { requestGate.finish() }
        do {
            let url = try await sharingService.inviteURL(for: space.id)
            guard model.sharedSpace.id == space.id, model.sharedSpace.isCurrentUserShareOwner != false else {
                return nil
            }
            model.markPartnerShareCreated()
            await model.flushSharedState()
            errorMessage = nil
            await refreshInvitationLinks()
            return url
        } catch {
            errorMessage = error.localizedDescription
            await refreshInvitationLinks()
            return nil
        }
    }

    private func prepareNearbyHosting() async {
        // Nearby join has to receive a freshly minted URL every pairing attempt.
        guard let url = await requestInvitation() else { return }
        nearbyPairingRoute = .host(url)
    }

    private func createInvitation() async {
        _ = await requestInvitation()
    }

    private func refreshAvailability() async {
        availability = await sharingService.availability()
    }

    private func refreshInvitationLinks() async {
        do {
            invitationLinks = try await sharingService.invitationLinks(for: space.id)
        } catch {
            return
        }
    }

    private func revokeInvitation() async {
        defer { requestGate.finish() }
        do {
            try await sharingService.revoke(spaceID: space.id)
            invitationLinks = []
            model.setSharedMembershipState(.revoked, for: space.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func leaveSpace() async {
        defer { requestGate.finish() }
        do {
            try await sharingService.leave(space: space)
            model.setSharedMembershipState(.left, for: space.id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
