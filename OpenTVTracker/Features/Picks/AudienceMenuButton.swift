import SwiftUI

/// Single top-left glass pill switching between Us, Circle, and Solo without clutter.
struct AudienceMenuButton: View {
    @Environment(AppModel.self) private var model
    @Binding var audience: WatchingAudience

    private var badgeInitials: String {
        switch audience {
        case .couple:
            if let partner = model.primaryPartner {
                return AppAccessibility.displayedInitials(partner.initials)
            }
            return "US"
        case .circle:
            let count = max(model.sharedSpace.members.count, 2)
            return "\(count)"
        case .solo:
            return AppAccessibility.displayedInitials(model.currentMember.initials)
        }
    }

    private var badgeTint: Color {
        switch audience {
        case .couple: .pink
        case .circle: .purple
        case .solo: .blue
        }
    }

    var body: some View {
        Menu {
            ForEach(WatchingAudience.allCases) { option in
                Button {
                    audience = option
                } label: {
                    Label {
                        Text("\(option.label) — \(option.menuSubtitle)")
                    } icon: {
                        Image(systemName: audience == option ? "checkmark" : option.symbol)
                    }
                }
            }
        } label: {
            HStack(spacing: 7) {
                Text(badgeInitials)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(badgeTint.gradient, in: Circle())

                Text(audience.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)

                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(.leading, 7)
            .padding(.trailing, 12)
            .frame(height: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(.white.opacity(0.14))
            }
        }
        .accessibilityLabel("Watching audience: \(audience.label)")
        .accessibilityIdentifier("space-mode-toggle")
    }
}

struct FloatingGlassIconButton: View {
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
                    .frame(width: 36, height: 36)
                    .background {
                        if isActive {
                            Circle().fill(.white)
                        } else {
                            Circle().fill(.ultraThinMaterial)
                        }
                    }
                    .overlay {
                        Circle()
                            .strokeBorder(.white.opacity(isActive ? 0 : 0.14))
                    }

                if showsDot {
                    Circle()
                        .fill(Color.pink)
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
