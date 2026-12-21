import SwiftUI

enum PicksLayoutMode: String, Hashable, Sendable {
    case swipe
    case grid
}

enum PicksRuntimeFilter: String, CaseIterable, Hashable, Identifiable, Sendable {
    case any
    case short
    case standard
    case feature

    var id: Self { self }

    var label: String {
        switch self {
        case .any: "Any length"
        case .short: "Up to 40 min"
        case .standard: "41–65 min"
        case .feature: "66+ min"
        }
    }

    func matches(_ runtimeMinutes: Int) -> Bool {
        switch self {
        case .any: true
        case .short: runtimeMinutes > 0 && runtimeMinutes <= 40
        case .standard: runtimeMinutes > 40 && runtimeMinutes <= 65
        case .feature: runtimeMinutes > 65
        }
    }
}

struct PicksFilterState: Equatable, Sendable {
    var runtime: PicksRuntimeFilter = .any
    var mood: Mood = .any
    var kind: MediaKind?

    var isActive: Bool {
        runtime != .any || mood != .any || kind != nil
    }

    mutating func reset() {
        runtime = .any
        mood = .any
        kind = nil
    }
}

struct PicksFilterSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: PicksFilterState

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    filterSection("Format") {
                        PicksPillRow {
                            FilterPillButton(title: "All", isSelected: filter.kind == nil) {
                                filter.kind = nil
                            }
                            FilterPillButton(title: "TV Shows", isSelected: filter.kind == .series) {
                                filter.kind = .series
                            }
                            FilterPillButton(title: "Movies", isSelected: filter.kind == .movie) {
                                filter.kind = .movie
                            }
                        }
                    }

                    filterSection("Length") {
                        PicksPillRow {
                            ForEach(PicksRuntimeFilter.allCases) { option in
                                FilterPillButton(title: option.label, isSelected: filter.runtime == option) {
                                    filter.runtime = option
                                }
                            }
                        }
                    }

                    filterSection("Mood") {
                        PicksPillRow {
                            ForEach(Mood.allCases) { mood in
                                FilterPillButton(title: mood.label, isSelected: filter.mood == mood) {
                                    filter.mood = mood
                                }
                            }
                        }
                    }

                    filterSection("Streaming services") {
                        PicksPillRow {
                            ForEach(StreamingProvider.supportedSubscriptions) { provider in
                                FilterPillButton(
                                    title: provider.name,
                                    isSelected: model.isProviderSelected(provider.id)
                                ) {
                                    model.toggleProvider(provider.id)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        filter.reset()
                    }
                    .disabled(!filter.isActive)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func filterSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
            content()
        }
    }
}

private struct PicksPillRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        PillFlowLayout(spacing: 8) {
            content
        }
    }
}

/// Wraps pills onto new lines instead of scrolling sideways, so no chip is clipped.
struct PillFlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = arrange(maxWidth: maxWidth, subviews: subviews)
        let height = rows.last.map { $0.top + $0.height } ?? 0
        let width = proposal.width ?? rows.map(\.width).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(maxWidth: bounds.width, subviews: subviews) {
            var originX = bounds.minX
            for index in row.indices {
                let size = pillSize(subviews[index], maxWidth: bounds.width)
                subviews[index].place(
                    at: CGPoint(x: originX, y: bounds.minY + row.top),
                    proposal: ProposedViewSize(size)
                )
                originX += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var top: CGFloat = 0
    }

    /// A pill wider than the whole row (accessibility text sizes) wraps its label instead of overflowing.
    private func pillSize(_ pill: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = pill.sizeThatFits(.unspecified)
        guard ideal.width > maxWidth else { return ideal }
        return pill.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }

    private func arrange(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        var offsetY: CGFloat = 0
        for index in subviews.indices {
            let size = pillSize(subviews[index], maxWidth: maxWidth)
            let added = current.indices.isEmpty ? size.width : size.width + spacing
            if !current.indices.isEmpty, current.width + added > maxWidth {
                current.top = offsetY
                rows.append(current)
                offsetY += current.height + spacing
                current = Row()
            }
            current.width += current.indices.isEmpty ? size.width : size.width + spacing
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty {
            current.top = offsetY
            rows.append(current)
        }
        return rows
    }
}

private struct FilterPillButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? .black : .white)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    isSelected ? Color.white : Color.white.opacity(0.1),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }
}
