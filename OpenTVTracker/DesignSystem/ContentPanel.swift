import SwiftUI

struct ContentPanel<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    var cornerRadius: CGFloat = AppTheme.cardRadius
    @ViewBuilder let content: Content

    var body: some View {
        content
            .background(Color(white: 0.105), in: .rect(cornerRadius: cornerRadius))
            .overlay {
                if contrast == .increased {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(.white.opacity(0.45))
                        .allowsHitTesting(false)
                }
            }
    }
}

private struct ActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .multilineTextAlignment(.center)
            .foregroundStyle(prominent ? Color.black : .white)
            .tint(prominent ? Color.black : .white)
            .padding(.horizontal, controlSize == .small ? 4 : 14)
            .padding(.vertical, 9)
            .minimumTouchTarget()
            .background(prominent ? Color.white : Color(white: 0.18), in: .rect(cornerRadius: 12))
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
    }
}

extension View {
    func actionButton(prominent: Bool = false) -> some View {
        buttonStyle(ActionButtonStyle(prominent: prominent))
    }
}

struct OpenTVMark: View {
    var winking = false

    var body: some View {
        Image(winking ? "OpenTVWink" : "OpenTVMark")
            .resizable()
            .scaledToFit()
            .frame(width: 64, height: 64)
            .clipShape(.rect(cornerRadius: 15, style: .continuous))
            .accessibilityHidden(true)
    }
}
