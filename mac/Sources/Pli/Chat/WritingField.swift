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
    /// La place prise même vide : de quoi voir ce qu'on écrit.
    var minLines = 1
    var inset = NSSize(width: 0, height: 0)
    /// Au-delà, une ligne est trop longue pour se relire : dans une grande fenêtre, le texte s'arrête avant le bord.
    var maxLine = CGFloat.infinity
    var enterSends = false
    var focus = 0
    var label: String
    /// Le message qui s'écrit ici : ses pièces jointes n'attendent que lui.
    var owner: String
    /// Ce qui suivra le texte dans l'e-mail : montré à sa suite, sans pouvoir s'y écrire.
    var tail: AnyView?
    var onFiles: @MainActor (LocalFile.Read) -> Void
    /// Vrai pour l'autre touche : ⌘↩ quand ↩ envoie déjà, ⇧⌘↩ quand ↩ passe à la ligne.
    var onSend: (_ other: Bool) -> Void
    var onEscape: () -> Void = {}
    /// Donne accès au champ pour y glisser un emoji.
    var onReady: (Field) -> Void = { _ in }
    /// Vrai quand il prend le clavier, faux quand il le rend.
    var onKeys: ((Bool) -> Void)?
    /// Les mises en forme sous le curseur.
    var onFormats: ((Set<Format>) -> Void)?
    /// Vrai dès que le début du texte est passé au-dessus du champ.
    var onScrolled: ((Bool) -> Void)?

    final class Field: CoverableText {
        var placeholder = "" { didSet { if placeholder != oldValue { needsDisplay = true; setAccessibilityPlaceholderValue(placeholder) } } }
        var size: CGFloat = 14
        var inset = NSSize.zero
        var maxLine = CGFloat.infinity { didSet { if maxLine != oldValue { fitLine() } } }
        var owner = ""
        var onFiles: @MainActor (LocalFile.Read) -> Void = { _ in }
        /// ⌘↩, avec ou sans Maj.
        var onSend: (_ shift: Bool) -> Void = { _ in }
        var onKeys: ((Bool) -> Void)?
        // Au tour suivant : le clavier peut changer de main pendant une mise en page.
        override func becomeFirstResponder() -> Bool { let did = super.becomeFirstResponder(); if did, let onKeys { Task { onKeys(true) } }; return did }
        override func resignFirstResponder() -> Bool { let did = super.resignFirstResponder(); if did, let onKeys { Task { onKeys(false) } }; return did }
        override var isBehind: Bool { didSet { if isBehind != oldValue { enclosingScrollView?.documentCursor = isBehind ? .arrow : .iBeam } } }
        private let ownUndo = UndoManager()
        override var undoManager: UndoManager? { ownUndo }

        override func draw(_ rect: NSRect) {
            super.draw(rect)
            guard string.isEmpty, !hasMarkedText() else { return }
            (placeholder as NSString).draw(at: textContainerOrigin, withAttributes: [.font: Typeface.font(size), .foregroundColor: Theme.Ink.muted])
        }
        override func paste(_ sender: Any?) {
            if LocalFile.take(.general, for: owner, onFiles) { return }
            // Une adresse collée sur un mot en fait un lien.
            let (range, picked) = (selectedRange(), (string as NSString).substring(with: selectedRange()))
            if let address = Self.copiedAddress, range.length > 0, !picked.contains("\n"), Markdown.address(picked) == nil {
                return apply(Markdown.setLink(in: string, range, label: picked, address: address))
            }
            pasteAsPlainText(sender)
        }
        private static var copiedAddress: String? {
            NSPasteboard.general.string(forType: .string).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.contains("://") && Markdown.address($0) != nil ? $0 : nil }
        }

        /* --- Mise en forme --- */

        /// Seul ce qui change est redessiné : le reste garde ses soulignés d'orthographe.
        func restyle() {
            guard let storage = textStorage, !hasMarkedText() else { return }
            let wanted = Markup.styled(string, size)
            storage.beginEditing()
            wanted.enumerateAttributes(in: NSRange(location: 0, length: wanted.length)) { attributes, range, _ in
                var at = range.location
                while at < range.upperBound {
                    var run = NSRange()
                    let now = storage.attributes(at: at, longestEffectiveRange: &run, in: range)
                    if !(now as NSDictionary).isEqual(to: attributes) { storage.setAttributes(attributes, range: run) }
                    at = run.upperBound
                }
            }
            storage.endEditing()
            settle()
            placeTail()
        }
        /// Une ligne neuve repart en texte courant, même sous un titre.
        func settle() {
            guard let storage = textStorage, !hasMarkedText() else { return }
            let at = selectedRange().location
            typingAttributes = at == 0 || at > storage.length || (string as NSString).character(at: at - 1) == 10 ? Markup.base(size) : storage.attributes(at: at - 1, effectiveRange: nil)
        }
        func perform(_ format: Format) {
            if window?.firstResponder !== self { window?.makeFirstResponder(self) }
            if format == .link { askLink() } else { apply(Markdown.toggle(format, in: string, selectedRange())) }
        }
        func apply(_ edit: Markdown.Edit) {
            breakUndoCoalescing()
            if edit.range.length > 0 || !edit.text.isEmpty { insertText(edit.text, replacementRange: edit.range) }
            setSelectedRange(edit.selection)
            scrollRangeToVisible(edit.selection)
            breakUndoCoalescing()
        }
        private func askLink() {
            let selection = selectedRange()
            let picked = (string as NSString).substring(with: selection)
            let found = Markdown.link(in: string, selection)
            let isAddress = Markdown.address(picked) != nil
            let range = found?.range ?? selection
            let popover = NSPopover()
            popover.behavior = .transient
            popover.contentViewController = NSHostingController(rootView: LinkCard(
                label: found?.label ?? (isAddress ? "" : picked), address: found?.address ?? (isAddress ? picked : Self.copiedAddress ?? ""), exists: found != nil
            ) { [weak self, weak popover] label, address in
                popover?.close()
                guard let self, range.upperBound <= (string as NSString).length else { return }
                window?.makeFirstResponder(self)
                apply(Markdown.setLink(in: string, range, label: label, address: address))
            })
            guard let window else { return }
            var spot = convert(window.convertFromScreen(firstRect(forCharacterRange: range, actualRange: nil)), from: nil)
            spot.size.width = max(spot.width, 2)
            popover.show(relativeTo: spot, of: self, preferredEdge: .maxY)
        }
        override func menu(for event: NSEvent) -> NSMenu? {
            guard let menu = super.menu(for: event) else { return nil }
            let formats = NSMenu(title: "Mise en forme")
            for (i, group) in Format.groups.enumerated() {
                if i > 0 { formats.addItem(.separator()) }
                for format in group { formats.addItem(format.item { [weak self] in self?.perform(format) }) }
            }
            let item = NSMenuItem(title: formats.title, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "textformat", accessibilityDescription: nil)
            item.submenu = formats
            menu.insertItem(item, at: 0)
            menu.insertItem(.separator(), at: 1)
            return menu
        }

        /* --- La suite de l'e-mail --- */

        /// Une image de ce qui suit : le clic la traverse et place le curseur à la fin du texte.
        private final class Shelf: NSView {
            override var isFlipped: Bool { true }
            override func hitTest(_ point: NSPoint) -> NSView? { nil }
        }
        private var tail: NSHostingController<AnyView>?
        private let shelf = Shelf()

        func setTail(_ view: AnyView?) {
            guard let view else {
                if tail != nil { shelf.removeFromSuperview(); tail = nil; placeTail() }
                return
            }
            if let tail { tail.rootView = view } else {
                let made = NSHostingController(rootView: view)
                shelf.addSubview(made.view)
                addSubview(shelf)
                tail = made
            }
            placeTail()
        }
        // Le texte commence en haut ; toute la place gagnée en bas sert à la suite.
        override var textContainerOrigin: NSPoint { NSPoint(x: inset.width, y: inset.height) }
        private func placeTail() {
            var room = inset.height
            if let tail {
                let width = line
                guard width > 10 else { return }
                let height = ceil(tail.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height)
                shelf.frame = NSRect(x: inset.width, y: inset.height + Markup.height(string, size, width) + 22, width: width, height: height)
                tail.view.frame = shelf.bounds
                room = (inset.height * 2 + 22 + height) / 2
            }
            if textContainerInset.height != room { textContainerInset = NSSize(width: inset.width, height: room) }
        }
        override func setFrameSize(_ size: NSSize) {
            let before = frame.width
            super.setFrameSize(size)
            if size.width != before { fitLine() }
        }
        private var line: CGFloat { min(bounds.width - inset.width * 2, maxLine) }
        private func fitLine() {
            if maxLine < .infinity, line > 10 {
                textContainer?.widthTracksTextView = false
                textContainer?.size = NSSize(width: line, height: .greatestFiniteMagnitude)
            }
            placeTail()
        }

        // Un fichier déposé devient une pièce jointe, pas son chemin écrit dans le texte.
        override func performDragOperation(_ info: any NSDraggingInfo) -> Bool {
            LocalFile.take(info.draggingPasteboard, for: owner, onFiles) || super.performDragOperation(info)
        }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if event.keyCode == 36, event.modifierFlags.contains(.command), window?.firstResponder === self { if !event.isARepeat { onSend(event.modifierFlags.contains(.shift)) }; return true }
            if window?.firstResponder === self, let format = Format(event) { perform(format); return true }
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
        (field.size, field.inset, field.textContainerInset) = (size, inset, inset)
        field.textContainer?.lineFragmentPadding = 0
        field.isVerticallyResizable = true
        field.autoresizingMask = .width
        field.typingAttributes = Markup.base(size)
        field.insertionPointColor = Theme.Ink.bubble
        field.delegate = context.coordinator
        field.string = text
        field.restyle()
        field.setTail(tail)
        field.setAccessibilityLabel(label)
        field.setAccessibilityPlaceholderValue(placeholder)
        let scroller = NSScrollView()
        (scroller.drawsBackground, scroller.hasVerticalScroller, scroller.autohidesScrollers) = (false, true, true)
        scroller.scrollerStyle = .overlay
        scroller.documentView = field
        context.coordinator.focus = focus
        if onScrolled != nil { context.coordinator.watch(scroller.contentView) }
        onReady(field)
        return scroller
    }
    func updateNSView(_ scroller: NSScrollView, context: Context) {
        guard let field = scroller.documentView as? Field else { return }
        context.coordinator.parent = self
        (field.placeholder, field.owner, field.onFiles, field.onSend, field.maxLine, field.onKeys) = (placeholder, owner, onFiles, { [enterSends, onSend] in onSend(enterSends || $0) }, maxLine, onKeys)
        field.isBehind = context.environment.cover?.isBehind == true
        if field.isEditable != context.environment.isEnabled { field.isEditable = context.environment.isEnabled }
        let ink = Theme.Ink.bubble
        if field.insertionPointColor !== ink || field.size != size {
            (field.insertionPointColor, field.size) = (ink, size)
            field.restyle()
        }
        // Pendant une frappe composée (accents), on ne touche à rien.
        if field.string != text, !field.hasMarkedText() {
            field.string = text
            field.restyle()
            field.clearUndo()
            field.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            field.needsDisplay = true
        }
        field.setTail(tail)
        if context.coordinator.focus != focus {
            context.coordinator.focus = focus
            Task { field.window?.makeFirstResponder(field); field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0)) }
        }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let maxHeight, let width = proposal.width, width > 10, width < 10_000 else { return nil }
        let line = width - inset.width * 2, least = minLines > 1 ? Markup.height(String(repeating: "\n", count: minLines - 1), size, line) : 0
        return CGSize(width: width, height: min(max(least, Markup.height(text, size, line)) + inset.height * 2, maxHeight))
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: WritingField
        var focus = 0
        init(_ parent: WritingField) { self.parent = parent }
        private var formats: Set<Format> = []
        private var scrolled = false
        func watch(_ clip: NSClipView) {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(clipMoved), name: NSView.boundsDidChangeNotification, object: clip)
        }
        @objc private func clipMoved(_ notification: Notification) {
            guard let clip = notification.object as? NSClipView, scrolled != (clip.bounds.minY > 1) else { return }
            scrolled.toggle()
            // Au tour suivant : le défilement peut venir d'une mise en page en cours.
            Task { parent.onScrolled?(scrolled) }
        }
        func textDidChange(_ notification: Notification) {
            guard let field = notification.object as? Field else { return }
            field.restyle()
            parent.text = field.string
            tellFormats(field)
        }
        /// Le correcteur laisse les adresses et le code tranquilles.
        func textView(_ view: NSTextView, didCheckTextIn range: NSRange, types: NSTextCheckingTypes, options: [NSSpellChecker.OptionKey: Any], results: [NSTextCheckingResult], orthography: NSOrthography, wordCount: Int) -> [NSTextCheckingResult] {
            results.filter { !isVerbatim(view, $0.range) }
        }
        func textView(_ view: NSTextView, shouldSetSpellingState value: Int, range: NSRange) -> Int { isVerbatim(view, range) ? 0 : value }
        private func isVerbatim(_ view: NSTextView, _ range: NSRange) -> Bool {
            guard let storage = view.textStorage, range.length > 0, range.upperBound <= storage.length else { return false }
            var found = false
            storage.enumerateAttribute(.verbatim, in: range) { value, _, stop in if value != nil { (found, stop.pointee) = (true, true) } }
            return found
        }
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let field = notification.object as? Field else { return }
            field.settle()
            tellFormats(field)
        }
        private func tellFormats(_ field: Field) {
            guard let tell = parent.onFormats else { return }
            let now = Markdown.active(in: field.string, field.selectedRange())
            if now != formats { formats = now; tell(now) }
        }
        func textView(_ field: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline):
                if parent.enterSends, NSApp.currentEvent?.modifierFlags.contains(.shift) != true {
                    // Restée enfoncée, la touche se répète : elle enverrait ce qui attend dans la discussion suivante.
                    if NSApp.currentEvent.map({ $0.type == .keyDown && $0.isARepeat }) != true { parent.onSend(false) }
                    return true
                }
                guard let field = field as? Field, let edit = Markdown.newline(in: field.string, field.selectedRange()) else { return false }
                field.apply(edit)
                return true
            case #selector(NSResponder.cancelOperation):
                parent.onEscape()
                return true
            case #selector(NSResponder.insertTab):
                if shift(field, 1) { return true }
                field.window?.selectNextKeyView(nil)
                return true
            case #selector(NSResponder.insertBacktab):
                if shift(field, -1) { return true }
                field.window?.selectPreviousKeyView(nil)
                return true
            default: return false
            }
        }
        /// Dans une liste, Tab décale l'élément. Ailleurs, il passe au champ suivant.
        private func shift(_ field: NSTextView, _ step: Int) -> Bool {
            guard let field = field as? Field, let edit = Markdown.indent(in: field.string, field.selectedRange(), by: step) else { return false }
            field.apply(edit)
            return true
        }
    }
}

/// Ouvre le sélecteur d'emojis du Mac sur le champ d'écriture.
struct EmojiButton: View {
    var size: CGFloat = 28
    var field: () -> NSTextView?
    var body: some View {
        IconButton(title: "Emojis et symboles", symbol: "face.smiling", size: size) {
            if let field = field() { field.window?.makeFirstResponder(field) }
            NSApp.orderFrontCharacterPalette(nil)
        }
    }
}

/// Le bouton jaune. Il dit s'il range aussi la discussion ; sans la place de l'écrire, une icône le montre.
struct SendButton: View {
    enum Room { case full, title, icon }
    var enabled: Bool
    var archives = false
    /// Sans réponse, il reviendra.
    var follows = false
    var room = Room.icon
    var recipient: String?
    var key = ""
    /// Ce qu'il fait, quand son nom ne le dit pas tout entier.
    var help: String?
    /// L'autre envoi, quand il n'a pas de bouton à lui.
    var other: String?
    /// D'où ça part, quand ce n'est pas de mon adresse principale.
    var from: String?
    var action: () -> Void
    @State private var over = false
    private var name: String {
        if follows && archives { return "Envoyer, archiver et suivre" }
        if let recipient, !archives && !follows { return "Envoyer à \(recipient)" }
        return follows ? "Envoyer et suivre" : archives ? "Envoyer et archiver" : "Envoyer"
    }
    private var isPlain: Bool { room == .icon && !archives && !follows }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if room != .icon { Text(name).font(.pli(13, 650)) } else if archives || follows { Image(systemName: follows ? "bell" : "archivebox").font(.system(size: 13, weight: .semibold)) }
                if room == .full { Text(key).font(.pli(12, 650)).opacity(0.7).accessibilityHidden(true) }
                Image(systemName: isPlain ? "arrow.up" : "paperplane.fill").font(.system(size: 14, weight: .medium))
            }
            .lineLimit(1).fixedSize().padding(.leading, isPlain ? 0 : room == .icon ? 11 : 14).padding(.trailing, isPlain ? 0 : 11).frame(minWidth: 34).frame(height: 34)
            .foregroundStyle(enabled ? Theme.onSignal : Theme.muted).background(enabled ? Theme.signal : .clear, in: .rect(cornerRadius: 7))
            .brightness(over && enabled ? -0.04 : 0).contentShape(.rect).contentShape(.focusEffect, .rect(cornerRadius: 7))
        }.buttonStyle(.plain).disabled(!enabled).pointed { over = $0 }.tip((help ?? name) + (key.isEmpty ? "" : " (\(key))") + [other, from.map { "Depuis \($0)" }].compactMap { $0.map { "\n" + $0 } }.joined()).accessibilityLabel(help ?? name)
    }
}
