import AppKit
import SwiftUI

/// Une action de menu, écrite une fois pour le clic droit, les boutons « … » et le menu des bulles.
struct Entry: Identifiable {
    var title: String
    var symbol: String
    var destructive = false
    var shortcut: String?
    var choices: [Entry] = []
    var run: @MainActor () -> Void
    var id: String { title }
    init(_ title: String, _ symbol: String, destructive: Bool = false, shortcut: String? = nil, _ run: @escaping @MainActor () -> Void) {
        (self.title, self.symbol, self.destructive, self.run) = (title, symbol, destructive, run)
        self.shortcut = shortcut
    }
    init(_ title: String, _ symbol: String, choices: [Entry]) {
        self.init(title, symbol) {}
        self.choices = choices
    }
}

struct EntryList: View {
    var groups: [[Entry]]
    var body: some View {
        let shown = groups.filter { !$0.isEmpty }
        ForEach(shown.indices, id: \.self) { i in
            if i > 0 { Divider() }
            ForEach(shown[i]) { entry in
                if entry.choices.isEmpty {
                    Button(role: entry.destructive ? .destructive : nil, action: entry.run) { Label(entry.title, systemImage: entry.symbol) }
                } else {
                    Menu(entry.title, systemImage: entry.symbol) { EntryList(groups: [entry.choices]) }
                }
            }
        }
    }
}

/// La même liste pour un menu AppKit.
@MainActor final class EntryItem: NSMenuItem {
    private let entry: Entry
    init(_ entry: Entry) {
        self.entry = entry
        super.init(title: entry.title, action: #selector(run), keyEquivalent: "")
        target = self
        image = NSImage(systemSymbolName: entry.symbol, accessibilityDescription: nil)
        if !entry.choices.isEmpty {
            let menu = NSMenu(title: entry.title)
            for choice in entry.choices { menu.addItem(EntryItem(choice)) }
            submenu = menu
        }
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { entry.run() }

    static func items(_ groups: [[Entry]]) -> [NSMenuItem] {
        // Un séparateur neuf à chaque fois : le même ne peut pas figurer deux fois dans un menu.
        groups.filter { !$0.isEmpty }.enumerated().flatMap { i, group in (i > 0 ? [.separator()] : []) + group.map(EntryItem.init) }
    }
}

let reactionEmojis = ["👍", "❤️", "😂", "😮", "🙏", "🎉"]

extension NSMenuItem {
    /// « Réagir », et sa petite palette d'emojis.
    @MainActor static func reactions(_ react: @escaping (String) -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: "Réagir", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "face.smiling", accessibilityDescription: nil)
        let menu = NSMenu()
        menu.presentationStyle = .palette
        for emoji in reactionEmojis {
            let choice = EntryItem(Entry(emoji, "") { react(emoji) })
            choice.image = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { area in
                let text = NSAttributedString(string: emoji, attributes: [.font: NSFont.systemFont(ofSize: 15)])
                let size = text.size()
                text.draw(at: NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2))
                return true
            }
            choice.setAccessibilityLabel("Réagir avec \(emoji)")
            menu.addItem(choice)
        }
        item.submenu = menu
        return item
    }
}

/// Bouton rond et discret, avec sa bulle d'aide.
struct IconButton: View {
    var title: String
    var symbol: String
    var size: CGFloat = 28
    var isOn = false
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.5, weight: isOn ? .bold : .regular)).frame(width: size, height: size)
                .background { Circle().fill(isOn ? Theme.accent : .clear).overlay { Circle().fill(.primary).opacity(over && enabled ? 0.13 : 0) } }.contentShape(.circle)
        }
        .buttonStyle(.plain).foregroundStyle(isOn ? Theme.foreground : Theme.muted).onHover { over = $0 }.help(title).accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
