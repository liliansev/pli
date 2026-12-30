import AppKit
import PliKit
import SwiftUI

/// La mise en forme telle qu'on la voit : dans le champ où l'on écrit et dans les bulles.
@MainActor enum Markup {
    static func titleSize(_ size: CGFloat, _ level: Int) -> CGFloat { (size * [1.35, 1.18, 1.06][min(max(level, 1), 3) - 1]).rounded() }
    static func font(_ size: CGFloat, bold: Bool = false, italic: Bool = false, code: Bool = false, title: Int = 0) -> NSFont {
        let size = title > 0 ? titleSize(size, title) : size
        if code { return .monospacedSystemFont(ofSize: (size * 0.93).rounded(.down), weight: bold ? .bold : .regular) }
        return Typeface.font(size, bold || title > 0 ? 750 : 400, italic: italic)
    }

    private static func paragraph(indent: CGFloat = 0) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        (style.lineSpacing, style.headIndent) = (2, indent)
        return style
    }
    static func base(_ size: CGFloat) -> [NSAttributedString.Key: Any] { [.font: Typeface.font(size), .foregroundColor: Theme.Ink.bubble, .paragraphStyle: paragraph()] }

    /// Le texte en train de s'écrire : déjà mis en forme, ses signes encore là, en retrait.
    static func styled(_ text: String, _ size: CGFloat) -> NSAttributedString {
        let out = NSMutableAttributedString(string: text, attributes: base(size))
        let whole = text as NSString
        for line in Markdown.lines(text) {
            var title = 0
            if case .title(let level) = line.kind { title = level }
            if line.prefix.length > 0 {
                out.addAttributes([.foregroundColor: Theme.Ink.muted, .font: font(size, title: title)], range: line.prefix)
                if title == 0 {
                    // La suite d'un élément de liste s'aligne sur son texte, pas sur sa puce.
                    let width = whole.substring(with: line.prefix).size(withAttributes: [.font: Typeface.font(size)]).width
                    out.addAttribute(.paragraphStyle, value: paragraph(indent: width), range: line.range)
                }
            }
            for run in line.runs where !run.style.isEmpty || run.href != nil || title > 0 || line.quote > 0 {
                let style = run.style
                let isAddress = run.href != nil && (whole.substring(with: run.range).contains("://"))
                if isAddress || !style.isDisjoint(with: [.mark, .code]) { out.addAttribute(.verbatim, value: true, range: run.range) }
                out.addAttribute(.font, value: font(size, bold: style.contains(.bold), italic: style.contains(.italic), code: style.contains(.code), title: title), range: run.range)
                if style.contains(.mark) { out.addAttribute(.foregroundColor, value: Theme.Ink.muted, range: run.range); continue }
                if style.contains(.strike) { out.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: run.range) }
                if style.contains(.code) { out.addAttribute(.backgroundColor, value: Theme.Ink.bubble.withAlphaComponent(0.08), range: run.range) }
                if run.href != nil { out.addAttributes([.foregroundColor: Theme.Ink.link, .underlineStyle: NSUnderlineStyle.single.rawValue], range: run.range) }
            }
        }
        return out
    }
    static func height(_ text: String, _ size: CGFloat, _ width: CGFloat) -> CGFloat {
        // Une dernière ligne vide compte aussi : c'est là qu'est le curseur.
        let shown = NSMutableAttributedString(attributedString: styled(text, size))
        if text.isEmpty || text.hasSuffix("\n") { shown.append(NSAttributedString(string: " ", attributes: base(size))) }
        return ceil(shown.boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
    }
}

extension NSAttributedString.Key {
    /// Ni orthographe ni correction : une adresse, du code, un signe de mise en forme.
    static let verbatim = NSAttributedString.Key("pli.verbatim")
}

extension Format {
    var title: String {
        switch self {
        case .bold: "Gras"
        case .italic: "Italique"
        case .strike: "Barré"
        case .title: "Titre"
        case .bullets: "Liste à puces"
        case .numbers: "Liste numérotée"
        case .quote: "Citation"
        case .link: "Lien"
        case .code: "Code"
        }
    }
    var symbol: String {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .strike: "strikethrough"
        case .title: "textformat.size"
        case .bullets: "list.bullet"
        case .numbers: "list.number"
        case .quote: "text.quote"
        case .link: "link"
        case .code: "chevron.left.forwardslash.chevron.right"
        }
    }
    /// Une lettre, ou une touche de la rangée des chiffres : celle-ci se repère à sa place, qui ne change pas d'un clavier à l'autre.
    fileprivate var shortcut: (flags: NSEvent.ModifierFlags, key: String, code: UInt16?) {
        switch self {
        case .bold: (.command, "b", nil)
        case .italic: (.command, "i", nil)
        case .strike: ([.command, .shift], "x", nil)
        case .title: ([.command, .option], "1", 18)
        case .numbers: ([.command, .shift], "7", 26)
        case .bullets: ([.command, .shift], "8", 28)
        case .quote: ([.command, .shift], "9", 25)
        case .link: ([.command, .shift], "k", nil)
        case .code: (.command, "e", nil)
        }
    }
    var keys: String {
        let (flags, key, _) = shortcut
        return (flags.contains(.option) ? "⌥" : "") + (flags.contains(.shift) ? "⇧" : "") + "⌘" + key.uppercased()
    }
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let typed = event.charactersIgnoringModifiers?.lowercased()
        guard let found = Self.allCases.first(where: { format in
            let (wanted, key, code) = format.shortcut
            return flags == wanted && (code.map { $0 == event.keyCode } ?? (key == typed))
        }) else { return nil }
        self = found
    }
    @MainActor func item(_ run: @escaping @MainActor () -> Void) -> NSMenuItem {
        let item = EntryItem(Entry(title, symbol, run))
        (item.keyEquivalent, item.keyEquivalentModifierMask) = (shortcut.key, shortcut.flags)
        return item
    }
    static let groups: [[Format]] = [[.bold, .italic, .strike], [.title, .bullets, .numbers, .quote], [.link, .code]]
}

/// Les boutons de mise en forme. Trop à l'étroit, ils se rangent dans un seul menu.
struct FormatBar: View {
    var active: Set<Format>
    var run: (Format) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 1) {
                ForEach(Format.groups, id: \.self) { group in
                    if group != Format.groups[0] { Theme.border.frame(width: 1, height: 16).padding(.horizontal, 6) }
                    ForEach(group, id: \.self) { format in
                        IconButton(title: "\(format.title) (\(format.keys))", symbol: format.symbol, size: 30, isOn: active.contains(format)) { run(format) }
                    }
                }
            }.fixedSize()
            Menu {
                ForEach(Format.groups, id: \.self) { group in
                    if group != Format.groups[0] { Divider() }
                    ForEach(group, id: \.self) { format in
                        Toggle(isOn: Binding { active.contains(format) } set: { _ in run(format) }) { Label(format.title, systemImage: format.symbol) }
                    }
                }
            } label: { Image(systemName: "textformat").font(.system(size: 15)).frame(width: 32, height: 32).contentShape(.circle) }
                .menuStyle(.button).buttonStyle(.pliTouch(16)).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.muted).tip("Mise en forme").accessibilityLabel("Mise en forme")
        }
    }
}

/// Le petit formulaire d'un lien, posé sous le texte choisi.
struct LinkCard: View {
    @State var label: String
    @State var address: String
    var exists: Bool
    /// Une adresse vide retire le lien.
    var done: (_ label: String, _ address: String) -> Void
    @FocusState private var onAddress: Bool

    private var isValid: Bool { Markdown.address(address) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("", text: $label).textFieldStyle(.plain).prompt("Texte à afficher", when: label.isEmpty).fieldFrame(focused: false).accessibilityLabel("Texte à afficher")
            TextField("", text: $address).textFieldStyle(.plain).focused($onAddress).prompt("https://…", when: address.isEmpty).fieldFrame(focused: onAddress).accessibilityLabel("Adresse du lien")
            HStack(spacing: 8) {
                if exists { Button("Retirer le lien") { done(label, "") }.buttonStyle(PliButton(kind: .quiet)) }
                Spacer(minLength: 0)
                Button(exists ? "Modifier" : "Ajouter le lien") { done(label, address) }.buttonStyle(PliButton(kind: .primary)).disabled(!isValid).keyboardShortcut(.defaultAction)
            }
        }
        .padding(14).frame(width: 320).font(.pli(13)).foregroundStyle(Theme.foreground)
        .onSubmit { if isValid { done(label, address) } }
        // Une fois la fenêtre posée : à l'ouverture, elle choisit elle-même son premier champ.
        .task { if !label.isEmpty { onAddress = true } }
    }
}
