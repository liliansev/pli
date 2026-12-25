import AppKit
import PliKit
import SwiftUI

/// Le texte d'un message : on le sélectionne à la souris, et le clic droit garde les actions du message.
struct BubbleText: NSViewRepresentable {
    var text: NSAttributedString
    var entries: [[Entry]] = []
    var react: ((String) -> Void)?

    final class Field: NSTextView {
        var entries: () -> [[Entry]] = { [] }
        var react: ((String) -> Void)?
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
        // Le clavier appartient à la liste et au champ d'écriture, sauf pour copier.
        override var acceptsFirstResponder: Bool { true }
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
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Field, context: Context) -> CGSize? {
        nsView.set(text)
        let width = proposal.width ?? 10_000
        return width > 0 ? nsView.size(for: min(width, 10_000)) : CGSize(width: 1, height: 1)
    }

    private static let emptyLine = try! NSRegularExpression(pattern: "(?<=\\n)[ \\t\\u00A0]*\\n")

    static func render(_ segments: [Segment], size: CGFloat, color: NSColor, link: NSColor? = nil) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.12
        let out = NSMutableAttributedString()
        for segment in segments {
            var attributes: [NSAttributedString.Key: Any] = [.font: Typeface.font(size, segment.bold ? 700 : 400, italic: segment.italic), .foregroundColor: color, .paragraphStyle: paragraph]
            if segment.strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let href = segment.href, let url = URL(string: href) {
                attributes[.link] = url
                attributes[.foregroundColor] = link ?? color
            }
            out.append(NSAttributedString(string: segment.text, attributes: attributes))
        }
        // Une ligne sautée sépare deux idées : une demi-ligne suffit, et le texte copié garde la sienne.
        let gap = NSMutableParagraphStyle()
        (gap.minimumLineHeight, gap.maximumLineHeight) = ((size * 0.6).rounded(), (size * 0.6).rounded())
        for match in emptyLine.matches(in: out.string, range: NSRange(location: 0, length: out.length)) { out.addAttribute(.paragraphStyle, value: gap, range: match.range) }
        return out
    }
}
