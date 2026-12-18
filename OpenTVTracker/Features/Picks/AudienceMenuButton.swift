import SwiftUI

struct AudienceMenuButton: View {
    @Environment(AppModel.self) private var model
    @Binding var audience: WatchingAudience
    @State private var showsNewGroupSheet = false

    private var activeLabel: String {
        if audience == .solo {
            return WatchingAudience.solo.label
        }
        return model.activeWatchGroup.name
    }

    private var activeSymbol: String {
        if audience == .solo {
            return WatchingAudience.solo.symbol
        }
        return model.activeWatchGroup.members.count > 2 ? "person.3.fill" : "person.2.fill"
    }

    var body: some View {
        Menu {
            Section("Watch Groups") {
                ForEach(model.watchGroups) { group in
                    let isSelected = audience != .solo && model.activeSharedSpaceID == group.id
                    Button {
                        model.selectWatchGroup(group.id)
                        if audience == .solo {
                            audience = group.members.count > 2 ? .circle : .couple
                        }
                    } label: {
                        Label {
                            Text(group.name)
                        } icon: {
                            Image(systemName: isSelected ? "checkmark" : "person.2.fill")
                        }
                    }
                }
            }

            Section {
                Button {
                    audience = .solo
                } label: {
                    Label {
                        Text("Solo — Just you")
                    } icon: {
                        Image(systemName: audience == .solo ? "checkmark" : "person.fill")
                    }
                }

                Button {
                    showsNewGroupSheet = true
                } label: {
                    Label("New Watch Group…", systemImage: "plus.circle")
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: activeSymbol)
                    .font(.subheadline.weight(.semibold))

                Text(activeLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.leading, 12)
            .padding(.trailing, 12)
            .frame(height: 40)
            .background(Color(white: 0.16), in: Capsule())
        }
        .accessibilityLabel("Watching audience: \(activeLabel)")
        .accessibilityIdentifier("space-mode-toggle")
        .sheet(isPresented: $showsNewGroupSheet) {
            CreateWatchGroupSheet { newGroup in
                if audience == .solo {
                    audience = .circle
                }
                model.selectWatchGroup(newGroup.id)
            }
        }
    }
}

struct CreateWatchGroupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    let onCreate: (SharedSpace) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Group name (e.g. Date Night, Friday Crew)", text: $name)
                        .accessibilityIdentifier("groups.name-field")
                } header: {
                    Text("New Watch Group")
                } footer: {
                    Text("Each group has its own discovery matches, recommendations, and iCloud invite link.")
                }
            }
            .navigationTitle("New Group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let created = model.createWatchGroup(named: name)
                        onCreate(created)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("groups.create-confirm")
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct RecommendToGroupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: MediaTitle

    @State private var selectedGroupIDs: Set<SharedSpace.ID> = []
    @State private var note = ""
    @State private var didShare = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        PosterArtwork(title: title, cornerRadius: 10, artworkOnly: true)
                            .frame(width: 48, height: 70)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title.title)
                                .font(.headline)
                            Text(title.genres.prefix(2).joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(Color.clear)
                }

                Section("Send to Groups") {
                    ForEach(model.watchGroups) { group in
                        let isSelected = selectedGroupIDs.contains(group.id)
                        Button {
                            if isSelected {
                                selectedGroupIDs.remove(group.id)
                            } else {
                                selectedGroupIDs.insert(group.id)
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(group.members.count == 1
                                        ? "Just you · invite in Circle"
                                        : "\(group.members.count) members · notifies via iCloud")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                            }
                        }
                    }
                }

                Section("Add a note (optional)") {
                    TextField("Watch this tonight?", text: $note)
                        .accessibilityIdentifier("recommend.note-field")
                }
            }
            .navigationTitle("Recommend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        for groupID in selectedGroupIDs {
                            model.dropToGroup(title, groupID: groupID, note: note)
                        }
                        didShare = true
                    }
                    .fontWeight(.semibold)
                    .disabled(selectedGroupIDs.isEmpty)
                    .accessibilityIdentifier("recommend.send-button")
                }
            }
            .onAppear {
                if selectedGroupIDs.isEmpty {
                    selectedGroupIDs = [model.activeSharedSpaceID]
                }
            }
        }
        .disabled(didShare)
        .interactiveDismissDisabled(didShare)
        .overlay {
            if didShare {
                VStack(spacing: 12) {
                    OpenTVMark(winking: !reduceMotion)
                        .transition(.scale(scale: 0.75).combined(with: .opacity))
                    Text("Recommendation saved").font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.regularMaterial)
                .task {
                    try? await Task.sleep(for: .milliseconds(1000))
                    if !Task.isCancelled { dismiss() }
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.35), value: didShare)
        .presentationDetents([.medium, .large])
    }
}

struct OverlayIconButton: View {
    let systemImage: String
    let accessibilityLabel: String
    var isActive = false
    var showsDot = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isActive ? .black : .white)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: 36, height: 36)
                    .background {
                        if isActive {
                            Circle().fill(.white)
                        } else {
                            Circle().fill(Color(white: 0.16))
                        }
                    }

                if showsDot {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 7, height: 7)
                        .offset(x: -5, y: 5)
                }
            }
        }
        .buttonStyle(.plain)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel(accessibilityLabel)
    }
}
