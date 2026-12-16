import SwiftUI

struct AudienceMenuButton: View {
    @Binding var audience: WatchingAudience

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
                Image(systemName: audience.symbol)
                    .font(.subheadline.weight(.semibold))

                Text(audience.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)

                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(.leading, 12)
            .padding(.trailing, 12)
            .frame(height: 40)
            .background(Color(white: 0.16), in: Capsule())
        }
        .accessibilityLabel("Watching audience: \(audience.label)")
        .accessibilityIdentifier("space-mode-toggle")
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
