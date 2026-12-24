import AppKit
import PliKit
import SwiftUI

/// Champ d'adresses du Mac : pastilles, suggestions au fil de la frappe, collage de listes.
struct RecipientField: NSViewRepresentable {
    @Binding var list: [Address]
    @Binding var typed: String
    var contacts: [Address]
    var label: String
    var startsFocused = false

    func makeNSView(context: Context) -> NSTokenField {
        let field = NSTokenField()
        (field.isBordered, field.drawsBackground, field.focusRingType) = (false, false, .none)
        field.font = Typeface.font(13)
        field.tokenizingCharacterSet = CharacterSet(charactersIn: ",;\n")
        field.completionDelay = 0.05
        field.delegate = context.coordinator
        field.setAccessibilityLabel(label)
        field.lineBreakMode = .byWordWrapping
        field.cell?.wraps = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.objectValue = list.map(Token.init)
        if startsFocused { Task { field.window?.makeFirstResponder(field) } }
        return field
    }
    func updateNSView(_ field: NSTokenField, context: Context) {
        context.coordinator.parent = self
        guard !context.coordinator.isReporting else { return }
        let shown = context.coordinator.read(field)
        if shown.list != list { field.objectValue = list.map(Token.init) }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTokenField, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 10, width < 10_000 else { return nil }
        let height = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)).height ?? 22
        return CGSize(width: width, height: min(max(height, 22), 110))
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Token: NSObject {
        let address: Address
        init(_ address: Address) { self.address = address }
    }

    @MainActor final class Coordinator: NSObject, NSTokenFieldDelegate {
        var parent: RecipientField
        var isReporting = false
        init(_ parent: RecipientField) { self.parent = parent }

        func read(_ field: NSTokenField) -> (list: [Address], typed: String) {
            var list: [Address] = []
            var typed: [String] = []
            for item in field.objectValue as? [Any] ?? [] {
                if let token = item as? Token { if !list.contains(where: { $0.email == token.address.email }) { list.append(token.address) } }
                else if let text = item as? String { typed.append(text) }
            }
            return (list, typed.joined(separator: ", "))
        }
        private func report(_ field: NSTokenField) {
            isReporting = true
            defer { isReporting = false }
            let now = read(field)
            if parent.list != now.list { parent.list = now.list }
            if parent.typed != now.typed { parent.typed = now.typed }
        }
        func controlTextDidChange(_ notification: Notification) { if let field = notification.object as? NSTokenField { report(field) } }
        func controlTextDidEndEditing(_ notification: Notification) { if let field = notification.object as? NSTokenField { report(field) } }

        func tokenField(_ field: NSTokenField, representedObjectForEditing text: String) -> Any? {
            if let known = parent.contacts.first(where: { text == formatAddress($0) || text == $0.email }) { return Token(known) }
            return readTypedAddresses(text).valid.first.map(Token.init) ?? text
        }
        func tokenField(_ field: NSTokenField, displayStringForRepresentedObject object: Any) -> String? { (object as? Token).map { displayName($0.address) } ?? object as? String }
        func tokenField(_ field: NSTokenField, editingStringForRepresentedObject object: Any) -> String? { (object as? Token).map { formatAddress($0.address) } ?? object as? String }
        func tokenField(_ field: NSTokenField, styleForRepresentedObject object: Any) -> NSTokenField.TokenStyle { object is Token ? .rounded : .none }
        /// Une liste collée devient autant de pastilles.
        func tokenField(_ field: NSTokenField, shouldAdd tokens: [Any], at index: Int) -> [Any] {
            let out = tokens.flatMap { token -> [Any] in
                guard let text = token as? String else { return [token] }
                let (valid, rest) = readTypedAddresses(text)
                return valid.map(Token.init) + (rest.isEmpty ? [] : [rest])
            }
            Task { self.report(field) }
            return out
        }
        func tokenField(_ field: NSTokenField, completionsForSubstring text: String, indexOfToken: Int, indexOfSelectedItem selected: UnsafeMutablePointer<Int>?) -> [Any]? {
            selected?.pointee = 0
            return Mailbox.suggest(parent.contacts, text, except: Set(parent.list.map(\.email))).map(formatAddress)
        }
        func tokenField(_ field: NSTokenField, hasMenuForRepresentedObject object: Any) -> Bool { object is Token }
        func tokenField(_ field: NSTokenField, menuForRepresentedObject object: Any) -> NSMenu? {
            guard let token = object as? Token else { return nil }
            let menu = NSMenu()
            menu.addItem(EntryItem(Entry("Copier \(token.address.email)", "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(token.address.email, forType: .string)
            }))
            return menu
        }
    }
}
