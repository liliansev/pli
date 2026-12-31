import AppKit
import SwiftUI

/// Le champ de recherche du Mac, relié à la liste : flèche bas y descend, Échap efface puis rend la main.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    var prompt: String
    /// Change de valeur pour demander le focus.
    var focus: Int
    var onFocus: (Bool) -> Void
    var onDown: () -> Void
    var onEscape: () -> Void

    func makeNSView(context: Context) -> NSSearchField {
        let field = Field()
        field.font = Typeface.font(13)
        field.controlSize = .large
        // Le cadre est dessiné autour : celui du système a des coins et un gris à lui.
        (field.isBordered, field.isBezeled, field.drawsBackground, field.focusRingType) = (false, false, false, .none)
        // La croix du système reste noire ou blanche : la liste pose la sienne, dans le gris du champ.
        (field.cell as? NSSearchFieldCell)?.cancelButtonCell = nil
        field.delegate = context.coordinator
        field.onFocus = { context.coordinator.parent.onFocus(true) }
        context.coordinator.focus = focus
        return field
    }
    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.parent = self
        (field as? Field)?.isBehind = context.environment.cover?.isBehind == true
        field.placeholderAttributedString = NSAttributedString(string: prompt, attributes: [.font: Typeface.font(13), .foregroundColor: Theme.Ink.muted])
        // C'est la cellule que VoiceOver lit.
        field.cell?.setAccessibilityLabel(prompt)
        if field.stringValue != text { field.stringValue = text }
        if context.coordinator.focus != focus {
            context.coordinator.focus = focus
            Task { field.window?.makeFirstResponder(field) }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    /// Sans cadre, la cellule oublie de laisser la loupe hors du texte qu'on tape.
    final class Cell: NSSearchFieldCell {
        override func edit(withFrame rect: NSRect, in view: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
            super.edit(withFrame: searchTextRect(forBounds: rect), in: view, editor: editor, delegate: delegate, event: event)
        }
        override func select(withFrame rect: NSRect, in view: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) {
            super.select(withFrame: searchTextRect(forBounds: rect), in: view, editor: editor, delegate: delegate, start: start, length: length)
        }
    }

    final class Field: NSSearchField {
        override class var cellClass: AnyClass? { get { Cell.self } set {} }
        /// Recouvert, le texte ne change plus le curseur.
        var isBehind = false { didSet { if isBehind != oldValue { window?.invalidateCursorRects(for: self) } } }
        override func resetCursorRects() { if !isBehind { super.resetCursorRects() } }
        var onFocus: () -> Void = {}
        override func becomeFirstResponder() -> Bool {
            let done = super.becomeFirstResponder()
            if done { Task { onFocus() } }
            return done
        }
    }

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: SearchField
        var focus = 0
        init(_ parent: SearchField) { self.parent = parent }
        func controlTextDidChange(_ notification: Notification) { if let field = notification.object as? NSTextField { parent.text = field.stringValue } }
        func controlTextDidEndEditing(_ notification: Notification) { parent.onFocus(false) }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown), #selector(NSResponder.insertNewline):
                parent.onDown()
                return true
            case #selector(NSResponder.cancelOperation):
                if control.stringValue.isEmpty {
                    control.window?.makeFirstResponder(nil)
                    parent.onEscape()
                } else { control.stringValue = ""; parent.text = "" }
                return true
            default: return false
            }
        }
    }
}

/// Le champ de recherche dans son cadre, avec sa croix.
struct SearchBar: View {
    @Binding var text: String
    var prompt: String
    var focus = 0
    var onFocus: (Bool) -> Void = { _ in }
    var onDown: () -> Void = {}
    var onEscape: () -> Void = {}
    @State private var focused = false

    var body: some View {
        HStack(spacing: 2) {
            SearchField(text: $text, prompt: prompt, focus: focus, onFocus: { focused = $0; onFocus($0) }, onDown: onDown, onEscape: onEscape)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(Theme.muted).frame(width: 24, height: 24).contentShape(.rect) }
                    .buttonStyle(.pliTouch(12)).tip("Effacer la recherche").accessibilityLabel("Effacer la recherche")
            }
        }
        .padding(.horizontal, 6).frame(height: 30).background(Theme.fill, in: .rect(cornerRadius: 7))
        .overlay { if focused { RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.primary.opacity(0.6), lineWidth: 1.5) } }
    }
}
