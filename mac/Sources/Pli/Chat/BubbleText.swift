import AppKit
import PliKit
import SwiftUI

/// Le texte d'un message : on le sélectionne à la souris, et le clic droit garde les actions du message.
struct BubbleText: NSViewRepresentable {
    @Environment(AppModel.self) private var app
    var text: NSAttributedString
    var entries: [[Entry]] = []
    var react: ((String) -> Void)?
    /// La hauteur à ne pas dépasser. Le reste du texte est là, mais ne se voit pas.
    var cut: CGFloat?

    final class Field: NSTextView {
        var entries: () -> [[Entry]] = { [] }
        var react: ((String) -> Void)?
        var follow: (URL, String) -> Void = { _, _ in }
        override func clicked(onLink link: Any, at index: Int) {
            guard let url = link as? URL, let storage = textStorage, index < storage.length else { return }
            var range = NSRange()
            _ = storage.attribute(.link, at: index, longestEffectiveRange: &range, in: NSRange(location: 0, length: storage.length))
            follow(url, (storage.string as NSString).substring(with: range))
        }
        /// Recouvert, le texte ne change plus le curseur et ne montre plus l'adresse de ses liens.
        var isBehind = false { didSet { if isBehind != oldValue { window?.invalidateCursorRects(for: self) } } }
        override func resetCursorRects() { if !isBehind { super.resetCursorRects() } }
        private var measured: [CGFloat: CGSize] = [:]

        convenience init() {
            let storage = NSTextStorage()
            let layout = NSLayoutManager()
            let container = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
            container.lineFragmentPadding = 0
            container.widthTracksTextView = true
            storage.addLayoutManager(layout)
            layout.addTextContainer(container)
            self.init(frame: .zero, textContainer: container)
            (isEditable, drawsBackground, textContainerInset) = (false, false, .zero)
            isVerticallyResizable = false
            clipsToBounds = true
            linkTextAttributes = [.underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
        }
        func set(_ text: NSAttributedString) {
            guard textStorage?.isEqual(to: text) != true else { return }
            textStorage?.setAttributedString(text)
            measured = [:]
        }
        func size(for width: CGFloat) -> CGSize {
            if let known = measured[width] { return known }
            // Mesuré à part : changer la largeur de la vue pendant la mise en page la relancerait.
            let storage = NSTextStorage(attributedString: attributedString())
            let layout = NSLayoutManager()
            let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
            container.lineFragmentPadding = 0
            storage.addLayoutManager(layout)
            layout.addTextContainer(container)
            layout.ensureLayout(for: container)
            let used = layout.usedRect(for: container)
            let size = CGSize(width: min(ceil(used.width) + 1, width), height: ceil(used.height))
            measured[width] = size
            return size
        }
        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            if selectedRange().length > 0 {
                menu.addItem(withTitle: "Copier la sélection", action: #selector(copy(_:)), keyEquivalent: "").target = self
                menu.addItem(.separator())
            }
            if let react { menu.addItem(.reactions(react)); menu.addItem(.separator()) }
            EntryItem.items(entries()).forEach(menu.addItem)
            return menu.items.isEmpty ? super.menu(for: event) : menu
        }
        /// Le trait à gauche d'une citation.
        override func draw(_ rect: NSRect) {
            super.draw(rect)
            guard let storage = textStorage, let layoutManager, let textContainer else { return }
            storage.enumerateAttribute(.quoteBar, in: NSRange(location: 0, length: storage.length)) { ink, range, _ in
                guard let ink = ink as? NSColor else { return }
                let area = layoutManager.boundingRect(forGlyphRange: layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: textContainer)
                ink.setFill()
                NSBezierPath(roundedRect: NSRect(x: 0, y: area.minY + 1, width: 3, height: area.height - 2), xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
        // Le clavier appartient à la liste et au champ d'écriture, sauf pour copier.
        override var acceptsFirstResponder: Bool { true }
        override func keyDown(with event: NSEvent) { if !KeyReturn.give(event) { super.keyDown(with: event) } }
        /// On sélectionne le texte à la souris. La touche Tab, elle, va droit au champ de réponse.
        override var canBecomeKeyView: Bool { false }
        override func resignFirstResponder() -> Bool {
            setSelectedRange(NSRange(location: 0, length: 0))
            return super.resignFirstResponder()
        }
    }

    func makeNSView(context: Context) -> Field { Field() }
    func updateNSView(_ field: Field, context: Context) {
        field.set(text)
        field.entries = { entries }
        field.react = react
        field.follow = app.follow
        field.isBehind = context.environment.cover?.isBehind == true
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Field, context: Context) -> CGSize? {
        nsView.set(text)
        let width = proposal.width ?? 10_000
        guard width > 0 else { return CGSize(width: 1, height: 1) }
        let whole = nsView.size(for: min(width, 10_000))
        return CGSize(width: whole.width, height: min(whole.height, cut ?? whole.height))
    }

    private static let emptyLine = try! NSRegularExpression(pattern: "(?<=\\n)[ \\t\\u00A0]*\\n")

    private static let item = try! NSRegularExpression(pattern: "^ *(?:•|\\d{1,3}\\.) ", options: .anchorsMatchLines)

    static func render(_ segments: [Segment], size: CGFloat, color: NSColor, link: NSColor? = nil) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.12
        let out = NSMutableAttributedString()
        for segment in segments {
            var attributes: [NSAttributedString.Key: Any] = [.font: Markup.font(size, bold: segment.bold, italic: segment.italic, code: segment.code, title: segment.title), .foregroundColor: color, .paragraphStyle: paragraph]
            if segment.code { attributes[.backgroundColor] = color.withAlphaComponent(0.09) }
            if segment.quote { attributes[.quoteBar] = color.withAlphaComponent(0.3) }
            if segment.strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let href = segment.href, let url = URL(string: href) {
                attributes[.link] = url
                attributes[.toolTip] = LinkCheck.shown(url)
                attributes[.foregroundColor] = link ?? color
            }
            out.append(NSAttributedString(string: segment.text, attributes: attributes))
        }
        let whole = out.string as NSString
        // Le retour entre deux lignes citées en fait partie : le trait reste d'un seul tenant.
        for at in 1..<max(whole.length - 1, 1) where whole.character(at: at) == 10 {
            if let ink = out.attribute(.quoteBar, at: at - 1, effectiveRange: nil), out.attribute(.quoteBar, at: at + 1, effectiveRange: nil) != nil { out.addAttribute(.quoteBar, value: ink, range: NSRange(location: at, length: 1)) }
        }
        // La suite d'un élément de liste s'aligne sur son texte ; une citation s'écarte de son trait.
        out.string.enumerateSubstrings(in: out.string.startIndex..., options: [.byParagraphs, .substringNotRequired]) { _, line, _, _ in
            let range = NSRange(line, in: out.string)
            guard range.length > 0 else { return }
            let quote: CGFloat = out.attribute(.quoteBar, at: range.location, effectiveRange: nil) == nil ? 0 : 13
            let bullet = item.firstMatch(in: out.string, range: range)?.range
            guard quote > 0 || bullet != nil, let own = paragraph.mutableCopy() as? NSMutableParagraphStyle else { return }
            own.firstLineHeadIndent = quote
            own.headIndent = quote + (bullet.map { whole.substring(with: $0).size(withAttributes: [.font: Typeface.font(size)]).width } ?? 0)
            out.addAttribute(.paragraphStyle, value: own, range: range)
        }
        // Une ligne sautée sépare deux idées : une demi-ligne suffit, et le texte copié garde la sienne.
        let gap = NSMutableParagraphStyle()
        (gap.minimumLineHeight, gap.maximumLineHeight) = ((size * 0.6).rounded(), (size * 0.6).rounded())
        for match in emptyLine.matches(in: out.string, range: NSRange(location: 0, length: out.length)) { out.addAttribute(.paragraphStyle, value: gap, range: match.range) }
        return out
    }
}

extension NSAttributedString.Key { static let quoteBar = NSAttributedString.Key("pli.quoteBar") }

/// Un clic dans un message lui donne le clavier, pour copier. La première touche de tri le rend à la liste, qui la reçoit aussitôt.
@MainActor enum KeyReturn {
    /// Faux : une carte est posée devant, la liste n'a rien à recevoir.
    static var toList: () -> Bool = { false }
    private static var given: TimeInterval = 0
    static func give(_ event: NSEvent) -> Bool {
        // Maj + flèche étend la sélection du texte ; une touche déjà rendue ne tourne pas en rond. Tab continue d'ici, sans repartir de la liste.
        guard event.keyCode != 48, event.modifierFlags.isDisjoint(with: [.command, .control, .option]), !(event.modifierFlags.contains(.shift) && (123...126).contains(event.keyCode)), event.timestamp > given, toList() else { return false }
        given = event.timestamp
        Task {
            try? await Task.sleep(for: .milliseconds(40))
            NSApp.postEvent(event, atStart: false)
        }
        return true
    }
}
