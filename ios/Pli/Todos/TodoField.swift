import SwiftUI
import UIKit

/// La phrase d'une tâche. Les mots qui disent quand s'y éclairent pendant qu'on écrit.
struct TodoField: UIViewRepresentable {
    @Binding var text: String
    var marks: [Range<String.Index>] = []
    @Binding var isWriting: Bool
    var onReturn: () -> Void

    final class Field: UITextView {
        var wantsFocus = false
        /// Dans une feuille qui monte, le clavier n'est pris qu'une fois à l'écran.
        override func didMoveToWindow() { super.didMoveToWindow(); if window != nil, wantsFocus { becomeFirstResponder() } }
    }
    func makeUIView(context: Context) -> Field {
        let field = Field()
        (field.backgroundColor, field.isScrollEnabled, field.textContainerInset, field.textContainer.lineFragmentPadding) = (.clear, false, .zero, 0)
        (field.returnKeyType, field.adjustsFontForContentSizeCategory, field.delegate, field.wantsFocus) = (.done, true, context.coordinator, isWriting)
        field.accessibilityLabel = "Ce qu’il y a à faire"
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
    func updateUIView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        field.tintColor = UIColor(Theme.primary)
        if field.text != text { field.text = text; context.coordinator.dressed = nil }
        context.coordinator.dress(field)
        guard field.window != nil, isWriting != field.isFirstResponder else { return field.wantsFocus = isWriting }
        // Hors de la mise à jour en cours : prendre le clavier réécrit `isWriting`.
        let wanted = isWriting
        Task { @MainActor in if wanted { field.becomeFirstResponder() } else { field.resignFirstResponder() } }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView field: Field, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: ceil(field.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var parent: TodoField
        var dressed: (text: String, marks: [NSRange], size: UIContentSizeCategory, look: UIUserInterfaceStyle)?
        init(_ parent: TodoField) { self.parent = parent }

        func dress(_ field: Field) {
            // Un accent en cours de frappe n'est pas encore du texte : le toucher l'effacerait.
            guard field.markedTextRange == nil else { return }
            let text = field.text ?? "", marks = text == parent.text ? joined(parent.marks, in: text).map { NSRange($0, in: text) } : []
            let now = (text: text, marks: marks, size: field.traitCollection.preferredContentSizeCategory, look: field.traitCollection.userInterfaceStyle)
            if let dressed, dressed == now { return }
            dressed = now
            let base: [NSAttributedString.Key: Any] = [.font: UIFont.pliText(20), .foregroundColor: UIColor(Theme.foreground)]
            field.textStorage.beginEditing()
            field.textStorage.setAttributes(base, range: NSRange(location: 0, length: field.textStorage.length))
            for mark in marks where NSMaxRange(mark) <= field.textStorage.length { field.textStorage.addAttributes([.backgroundColor: UIColor(Theme.selection), .foregroundColor: UIColor(Theme.primary)], range: mark) }
            field.textStorage.endEditing()
            field.typingAttributes = base
        }
        /// « demain » et « à 14h » côte à côte ne font qu'un moment.
        private func joined(_ marks: [Range<String.Index>], in text: String) -> [Range<String.Index>] {
            marks.reduce(into: []) { out, next in
                if let last = out.last, last.upperBound <= next.lowerBound, text[last.upperBound..<next.lowerBound].allSatisfy(\.isWhitespace) { out[out.count - 1] = last.lowerBound..<next.upperBound } else { out.append(next) }
            }
        }
        func textViewDidChange(_ field: UITextView) {
            parent.text = field.text
            field.invalidateIntrinsicContentSize()
        }
        func textView(_ field: UITextView, shouldChangeTextIn range: NSRange, replacementText new: String) -> Bool {
            // `isNewline`, et pas « \n » : un texte venu de Windows en porte d'autres.
            guard new.contains(where: \.isNewline) else { return true }
            if new == "\n" { parent.onReturn(); return false }
            // Collée sur plusieurs lignes, une tâche tient quand même en une phrase.
            if let start = field.position(from: field.beginningOfDocument, offset: range.location), let end = field.position(from: start, offset: range.length), let place = field.textRange(from: start, to: end) {
                field.replace(place, withText: new.split(whereSeparator: \.isNewline).joined(separator: " "))
            }
            return false
        }
        func textViewDidBeginEditing(_ field: UITextView) { if !parent.isWriting { parent.isWriting = true } }
        func textViewDidEndEditing(_ field: UITextView) { if parent.isWriting { parent.isWriting = false } }
    }
}

private extension UIFont {
    static func pliText(_ size: CGFloat) -> UIFont {
        let bold = UIFontDescriptor(fontAttributes: [.family: "Wix Madefor Text", .traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.semibold]])
        return UIFontMetrics(forTextStyle: .title3).scaledFont(for: UIFont(descriptor: bold, size: size))
    }
}
