import AppKit
import SwiftUI

/// Le champ de recherche du Mac, relié à la liste : flèche bas y descend, Échap efface puis rend la main.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    /// Change de valeur pour demander le focus.
    var focus: Int
    var onFocus: (Bool) -> Void
    var onDown: () -> Void
    var onEscape: () -> Void

    func makeNSView(context: Context) -> NSSearchField {
        let field = Field()
        field.placeholderString = "Rechercher"
        field.font = Typeface.font(13)
        field.controlSize = .large
        field.delegate = context.coordinator
        // C'est la cellule que VoiceOver lit.
        field.cell?.setAccessibilityLabel("Rechercher dans tous les messages")
        field.onFocus = { context.coordinator.parent.onFocus(true) }
        context.coordinator.focus = focus
        return field
    }
    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        if context.coordinator.focus != focus {
            context.coordinator.focus = focus
            Task { field.window?.makeFirstResponder(field) }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Field: NSSearchField {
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
