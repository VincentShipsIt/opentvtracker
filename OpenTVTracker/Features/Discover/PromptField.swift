import SwiftUI

/// Growing prompt field where only a typed Return sends. SwiftUI's vertical `TextField` reports
/// Return as an ordinary newline edit, which can't be told apart from a paste.
struct PromptField: View {
    let placeholder: String
    @Binding var text: String
    @Binding var isFocused: Bool
    let onReturn: () -> Void

    var body: some View {
        PromptTextEditor(placeholder: placeholder, text: $text, isFocused: $isFocused, onReturn: onReturn)
            .background(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: AppAccessibility.minimumTouchTarget)
    }
}

final class PromptTextView: UITextView {
    private var pasteExpiry: Date?

    override func paste(_ sender: Any?) {
        expectPaste()
        super.paste(sender)
    }

    override func pasteAndMatchStyle(_ sender: Any?) {
        expectPaste()
        super.pasteAndMatchStyle(sender)
    }

    /// UIKit delivers pasted text after `paste(_:)` returns, so mark the next edit as the paste.
    /// The expiry covers a paste that inserts nothing.
    func expectPaste() { pasteExpiry = Date(timeIntervalSinceNow: 1) }

    func consumePaste() -> Bool {
        defer { pasteExpiry = nil }
        return pasteExpiry.map { $0 > Date() } ?? false
    }
}

struct PromptTextEditor: UIViewRepresentable {
    private static let maximumLines: CGFloat = 4

    let placeholder: String
    @Binding var text: String
    @Binding var isFocused: Bool
    let onReturn: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PromptTextView {
        let view = PromptTextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = .send
        view.enablesReturnKeyAutomatically = true
        view.accessibilityLabel = placeholder
        view.accessibilityIdentifier = "assistant.prompt"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: PromptTextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        if !isFocused, view.isFirstResponder { view.resignFirstResponder() }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PromptTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let lineHeight = uiView.font?.lineHeight ?? 0
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        // Give up lines, down to one, when a large text size leaves too little room; the rest scrolls.
        let available = max(proposal.height ?? .infinity, lineHeight)
        return CGSize(width: width, height: min(height, (lineHeight * Self.maximumLines).rounded(.up), available))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: PromptTextEditor

        init(_ parent: PromptTextEditor) { self.parent = parent }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            let isPaste = (textView as? PromptTextView)?.consumePaste() ?? false
            guard text == "\n", !isPaste else { return true }
            parent.onReturn()
            return false
        }

        func textViewDidChange(_ textView: UITextView) { parent.text = textView.text }
        func textViewDidBeginEditing(_ textView: UITextView) { parent.isFocused = true }
        func textViewDidEndEditing(_ textView: UITextView) { parent.isFocused = false }
    }
}
