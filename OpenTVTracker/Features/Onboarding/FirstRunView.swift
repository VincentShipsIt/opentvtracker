import SwiftUI

enum FirstRunStep: Int, CaseIterable {
    case services
    case titles
    case partner

    var title: String {
        switch self {
        case .services: "Choose your services"
        case .titles: "Choose a few shows"
        case .partner: "Watch together, privately"
        }
    }

    var subtitle: String {
        switch self {
        case .services: "Recommendations use subscriptions you already have."
        case .titles: "Add two or three favorites to get started."
        case .partner: "Invite one partner now, or keep everything personal and add them later."
        }
    }
}

struct FirstRunView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var step: FirstRunStep = .services
    @State private var searchText = ""
    @State private var showsPartnerInvitation = false
    let partnerSharingService: any PartnerSharingProviding

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackdrop()

                VStack(spacing: 0) {
                    FirstRunHeader(step: step)

                    ScrollView {
                        stepContent
                            .padding(.horizontal, AppTheme.horizontalPadding)
                            .padding(.vertical, 20)
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        FirstRunFooter(
                            step: step,
                            selectedTitleCount: selectedTitles.count,
                            onBack: moveBack,
                            onContinue: moveForward
                        )
                    }
                }
            }
            .navigationTitle("Welcome to OpenTV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip setup") { finish() }
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .task(id: searchText) {
                guard step == .titles else { return }
                await model.searchCatalog(text: searchText)
            }
            .sheet(isPresented: $showsPartnerInvitation) {
                PartnerInvitationView(
                    space: model.sharedSpace,
                    sharingService: partnerSharingService
                )
            }
        }
        .tint(.white)
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .services:
            servicesStep
        case .titles:
            titlesStep
        case .partner:
            partnerStep
        }
    }

    private var servicesStep: some View {
        VStack(spacing: 16) {
            ContentPanel(cornerRadius: AppTheme.compactRadius) {
                LazyVStack(spacing: 0) {
                    ForEach(StreamingProvider.supportedSubscriptions) { provider in
                        FirstRunProviderRow(
                            provider: provider,
                            isSelected: model.isProviderSelected(provider.id)
                        ) {
                            model.toggleProvider(provider.id)
                        }

                        if provider.id != StreamingProvider.supportedSubscriptions.last?.id {
                            Divider().padding(.leading, 58)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            Text("Your library stays on this iPhone. No OpenTV account required.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var titlesStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            FirstRunSearchField(searchText: $searchText)

            if !selectedTitles.isEmpty {
                Label(
                    "\(CountLabel.titles(selectedTitles.count)) added",
                    systemImage: "checkmark.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.green)
                .accessibilityIdentifier("first-run.selected-count")
            }

            if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                FirstRunSearchPrompt()
            } else if model.isSearchingCatalog, model.catalogSearchResults.isEmpty {
                ProgressView("Searching the catalog…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
            } else if let error = model.catalogSearchError, model.catalogSearchResults.isEmpty {
                FirstRunCatalogError(message: error) {
                    Task { await model.searchCatalog(text: searchText) }
                }
            } else if model.catalogSearchResults.isEmpty {
                ContentUnavailableView.search(text: searchText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(model.catalogSearchResults.prefix(12)) { result in
                        FirstRunTitleRow(
                            title: model.mediaTitle(withID: result.id) ?? result,
                            isSelected: model.mediaTitle(withID: result.id)?.personalWatchlist == true
                        ) {
                            model.toggleFirstRunTitle(result.id)
                        }
                    }
                }
            }
        }
    }

    private var partnerStep: some View {
        VStack(spacing: 18) {
            OpenTVMark()
            Text("Share picks and see which shows you both like. Your personal library stays private.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            Button("Invite a partner", systemImage: "person.badge.plus") {
                showsPartnerInvitation = true
            }
            .frame(maxWidth: .infinity)
            .actionButton(prominent: true)
            .accessibilityIdentifier("first-run.invite-partner")

            spaceSwitchHint

            Text("You can finish setup without inviting anyone.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var spaceSwitchHint: some View {
        ContentPanel(cornerRadius: AppTheme.compactRadius) {
            VStack(alignment: .leading, spacing: 12) {
                Label("Switch who you’re watching with", systemImage: "arrow.left.arrow.right")
                    .font(.headline)

                Text("Tap Us, Circle, or Solo at the top left of any tab to tailor picks for your partner, your close circle, or yourself.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("first-run.space-switch-hint")
    }

    private var selectedTitles: [MediaTitle] {
        model.titles.filter { $0.personalWatchlist == true }
    }

    private func moveBack() {
        guard let previous = FirstRunStep(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    private func moveForward() {
        guard let next = FirstRunStep(rawValue: step.rawValue + 1) else {
            finish()
            return
        }
        step = next
    }

    private func finish() {
        model.completeFirstRun()
        dismiss()
    }
}

#Preview {
    FirstRunView(partnerSharingService: PreviewPartnerSharingService())
        .environment(AppModel(store: MemoryLibraryStore(), seed: .sample))
        .environment(\.allowsRemoteArtwork, false)
}
