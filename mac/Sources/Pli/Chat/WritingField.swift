import AppKit
import PliKit
import SwiftUI

/// Champ d'écriture du Mac : correcteur, dictée, annulation et collage de fichiers compris.
struct WritingField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var size: CGFloat = 14
    /// Grandit avec le texte jusqu'à cette hauteur ; `nil` : remplit la place.
    var maxHeight: CGFloat?
    var inset = NSSize(width: 0, height: 0)
    var enterSends = false
    var focus = 0
    var label: String
    var onFiles: ([LocalFile]) -> Void
    var onSend: () -> Void
    var onEscape: () -> Void = {}
    /// Donne accès au champ pour y glisser un emoji.
    var onReady: (NSTextView) -> Void = { _ in }

    final class Field: NSTextView {
        var placeholder = ""
        var onFiles: ([LocalFile]) -> Void = { _ in }
        var onSend: () -> Void = {}
        private let ownUndo = UndoManager()
        override var undoManager: UndoManager? { ownUndo }

        override func draw(_ rect: NSRect) {
            super.draw(rect)
            guard string.isEmpty, !hasMarkedText() else { return }
            (placeholder as NSString).draw(at: NSPoint(x: textContainerInset.width, y: textContainerInset.height), withAttributes: [.font: font ?? .systemFont(ofSize: 14), .foregroundColor: Theme.Ink.muted])
        }
        override func paste(_ sender: Any?) {
            if let files = LocalFile.pasted(.general) { onFiles(files) } else { pasteAsPlainText(sender) }
        }
        // Un fichier déposé devient une pièce jointe, pas son chemin écrit dans le texte.
        override func performDragOperation(_ info: any NSDraggingInfo) -> Bool {
            guard let files = LocalFile.pasted(info.draggingPasteboard) else { return super.performDragOperation(info) }
            onFiles(files)
            return true
        }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if event.keyCode == 36, event.modifierFlags.contains(.command), window?.firstResponder === self { onSend(); return true }
            return super.performKeyEquivalent(with: event)
        }
        func clearUndo() { ownUndo.removeAllActions() }
    }

    func makeNSView(context: Context) -> NSScrollView {
        let field = Field()
        (field.isRichText, field.allowsUndo, field.drawsBackground) = (false, true, false)
        (field.isAutomaticQuoteSubstitutionEnabled, field.isAutomaticDashSubstitutionEnabled) = (false, false)
        field.isContinuousSpellCheckingEnabled = true
        field.isAutomaticSpellingCorrectionEnabled = NSSpellChecker.isAutomaticSpellingCorrectionEnabled
        field.textContainerInset = inset
        field.textContainer?.lineFragmentPadding = 0
        field.isVerticallyResizable = true
        field.autoresizingMask = .width
        field.font = Typeface.font(size)
        field.textColor = Theme.Ink.bubble
        field.insertionPointColor = Theme.Ink.bubble
        field.delegate = context.coordinator
        field.string = text
        field.setAccessibilityLabel(label)
        field.setAccessibilityPlaceholderValue(placeholder)
        let scroller = NSScrollView()
        (scroller.drawsBackground, scroller.hasVerticalScroller, scroller.autohidesScrollers) = (false, true, true)
        scroller.scrollerStyle = .overlay
        scroller.documentView = field
        context.coordinator.focus = focus
        onReady(field)
        return scroller
    }
    func updateNSView(_ scroller: NSScrollView, context: Context) {
        guard let field = scroller.documentView as? Field else { return }
        context.coordinator.parent = self
        (field.placeholder, field.onFiles, field.onSend) = (placeholder, onFiles, onSend)
        let ink = Theme.Ink.bubble
        if field.insertionPointColor !== ink { (field.textColor, field.insertionPointColor) = (ink, ink) }
        if field.font?.pointSize != size { field.font = Typeface.font(size) }
        // Pendant une frappe composée (accents), on ne touche à rien.
        if field.string != text, !field.hasMarkedText() {
            field.string = text
            field.clearUndo()
            field.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            field.needsDisplay = true
        }
        if context.coordinator.focus != focus {
            context.coordinator.focus = focus
            Task { field.window?.makeFirstResponder(field); field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0)) }
        }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let maxHeight, let width = proposal.width, width > 10, width < 10_000 else { return nil }
        let font = Typeface.font(size)
        let used = ((text.isEmpty || text.hasSuffix("\n") ? text + " " : text) as NSString)
            .boundingRect(with: NSSize(width: width - inset.width * 2, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]).height
        return CGSize(width: width, height: min(ceil(used) + inset.height * 2, maxHeight))
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: WritingField
        var focus = 0
        init(_ parent: WritingField) { self.parent = parent }
        func textDidChange(_ notification: Notification) { if let field = notification.object as? NSTextView { parent.text = field.string } }
        func textView(_ field: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline):
                guard parent.enterSends, NSApp.currentEvent?.modifierFlags.contains(.shift) != true else { return false }
                parent.onSend()
                return true
            case #selector(NSResponder.cancelOperation):
                parent.onEscape()
                return true
            case #selector(NSResponder.insertTab):
                field.window?.selectNextKeyView(nil)
                return true
            case #selector(NSResponder.insertBacktab):
                field.window?.selectPreviousKeyView(nil)
                return true
            default: return false
            }
        }
    }
}

/// Ouvre le sélecteur d'emojis du Mac sur le champ d'écriture.
struct EmojiButton: View {
    var field: () -> NSTextView?
    var body: some View {
        IconButton(title: "Emojis et symboles", symbol: "face.smiling") {
            if let field = field() { field.window?.makeFirstResponder(field) }
            NSApp.orderFrontCharacterPalette(nil)
        }
    }
}

struct SendButton: View {
    var enabled: Bool
    var action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: "paperplane.fill").font(.system(size: 14)).frame(width: 34, height: 34)
                .foregroundStyle(enabled ? Theme.onSignal : Theme.muted).background(enabled ? Theme.signal : Theme.fill, in: .circle)
                .brightness(over && enabled ? -0.04 : 0).contentShape(.circle)
        }.buttonStyle(.plain).disabled(!enabled).onHover { over = $0 }.help("Envoyer").accessibilityLabel("Envoyer")
    }
}
