import SwiftUI

/// Dedicated AI Agent tab for conversational show and movie suggestions tailored to Us, Circle, or Solo.
struct ChatHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var audience: WatchingAudience
    @State private var conversation = DiscoveryConversation()
    @State private var prompt = ""
    @State private var voice = VoiceSearchTranscriber()
    @State private var path = NavigationPath()
    @State private var recommendTitle: MediaTitle?
    @State private var isPromptFocused = false

    init(audience: Binding<WatchingAudience> = .constant(.couple)) {
        _audience = audience
    }

    private let prompts = [
        "Something funny under 40 minutes for date night",
        "Mind-bending sci-fi like Severance",
        "A top-rated show we would both like"
    ]

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Color.black.ignoresSafeArea()

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            if conversation.turns.isEmpty {
                                emptyState
                            } else {
                                ForEach(conversation.turns) { turn in
                                    agentTurn(turn)
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 12)
                        .padding(.bottom, 20)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .accessibilityIdentifier("chat.scroll")
                    .onChange(of: conversation.turns.count) {
                        guard let turn = conversation.turns.last else { return }
                        // Start at the top of the answer; at accessibility sizes the prompt alone can fill the screen.
                        withAnimation {
                            if dynamicTypeSize.isAccessibilitySize {
                                proxy.scrollTo(Self.replyAnchor(turn), anchor: .top)
                            } else {
                                proxy.scrollTo(turn.id, anchor: .top)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Agent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AudienceMenuButton(audience: $audience)
                }
                .sharedBackgroundVisibility(.hidden)
                if !conversation.turns.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("New chat", systemImage: "square.and.pencil") {
                            conversation.reset()
                        }
                        .accessibilityIdentifier("chat.new")
                    }
                }
            }
            .navigationDestination(for: MediaTitle.self) { title in
                MediaDetailView(titleID: title.id)
            }
            .sheet(item: $recommendTitle) { title in
                RecommendToGroupSheet(title: title)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                AssistantComposer(
                    prompt: $prompt,
                    isPromptFocused: $isPromptFocused,
                    voice: voice,
                    onSubmit: submit,
                    onToggleVoice: { Task { await voice.toggleRecording() } }
                )
            }
            .onChange(of: voice.transcript) {
                prompt = voice.transcript
            }
            .onDisappear {
                voice.stopRecording()
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("What are we watching?")
                    .font(.title.weight(.bold))
                    .foregroundStyle(.white)
                Text(emptySubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 36)

            VStack(spacing: 10) {
                ForEach(prompts, id: \.self) { suggestion in
                    Button {
                        ask(suggestion)
                    } label: {
                        HStack {
                            Text(suggestion)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "arrow.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptySubtitle: String {
        switch audience {
        case .couple, .circle:
            return "Tell me the mood for \(model.activeWatchGroup.name). I’ll pick from your streaming services and shared taste."
        case .solo:
            return "Tell me a mood, genre, or runtime and I’ll curate from your subscriptions."
        }
    }

    private func agentTurn(_ turn: DiscoveryConversationTurn) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(turn.prompt)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.white, in: RoundedRectangle(cornerRadius: 18))
                .frame(maxWidth: .infinity, alignment: .trailing)

            Text(turn.response.summary)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
                .accessibilityIdentifier("chat.reply.\(turn.id)")
                .id(Self.replyAnchor(turn))

            if !turn.response.matches.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(turn.response.matches) { match in
                            agentPosterCard(match)
                        }
                    }
                }
            }
        }
    }

    private func agentPosterCard(_ match: DiscoveryAssistantMatch) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                path.append(match.title)
            } label: {
                ZStack(alignment: .bottomLeading) {
                    PosterArtwork(title: match.title, cornerRadius: 14, artworkOnly: true)
                        .frame(width: 132, height: 192)

                    LinearGradient(
                        colors: [.clear, .black.opacity(0.94)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .clipShape(.rect(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(match.title.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(posterMeta(for: match.title))
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    .padding(10)
                }
                .frame(width: 132, height: 192)
            }
            .buttonStyle(.plain)

            Button {
                recommendTitle = match.title
            } label: {
                Image(systemName: "paperplane.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Color.black.opacity(0.6), in: Circle())
                    .minimumTouchTarget()
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Recommend \(match.title.title) to a group")
        }
        .accessibilityIdentifier("suggestion.card.\(match.title.id)")
    }

    private func posterMeta(for title: MediaTitle) -> String {
        if let provider = title.providers.first {
            return "\(provider.name) · \(title.runtimeMinutes)m"
        }
        return "\(title.runtimeMinutes)m"
    }

    private static func replyAnchor(_ turn: DiscoveryConversationTurn) -> String { "chat.reply.\(turn.id)" }

    private func submit() {
        let request = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else { return }
        voice.stopRecording()
        ask(request)
    }

    private func ask(_ request: String) {
        var seenIDs: Set<MediaTitle.ID> = []
        let candidates = (model.discoverableTitles + model.catalogSearchResults)
            .filter { seenIDs.insert($0.id).inserted }
        conversation.ask(
            request,
            titles: candidates,
            selectedProviderIDs: model.selectedProviderIDs,
            tasteProfiles: audience.prefersSharedTastes ? (model.sharedSpace.tasteProfiles ?? []) : [],
            forGroup: audience.prefersSharedTastes
        )
        prompt = ""
        isPromptFocused = false
    }
}

#Preview {
    ChatHomeView()
        .environment(AppModel(store: MemoryLibraryStore(), seed: .sample))
        .environment(\.allowsRemoteArtwork, false)
}
