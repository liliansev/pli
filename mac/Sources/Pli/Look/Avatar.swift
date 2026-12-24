import PliKit
import SwiftUI

/// Rond pour une personne, carré arrondi pour un canal, deux pastilles pour un groupe.
struct Avatar: View {
    var kind: ConversationKind
    var people: [Address]
    var size: CGFloat = 44
    /// Le fond sur lequel les deux pastilles d'un groupe se découpent.
    var ring = Theme.background

    var body: some View {
        Group {
            if kind == .me {
                Circle().fill(Theme.primary).overlay { Image(systemName: "bookmark.fill").font(.system(size: size * 0.38)).foregroundStyle(Theme.onPrimary) }
            } else if kind == .group, people.count > 1 {
                ZStack {
                    disc(people[0], size * 0.64, letters: 1).frame(width: size, height: size, alignment: .topLeading)
                    disc(people[1], size * 0.64, letters: 1).overlay { Circle().stroke(ring, lineWidth: 2).padding(-1) }
                        .frame(width: size, height: size, alignment: .bottomTrailing)
                }
            } else { disc(people.first ?? Address(email: "?"), size, letters: 2) }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }

    private func disc(_ person: Address, _ side: CGFloat, letters: Int) -> some View {
        let hue = Hue.of(person.email)
        return RoundedRectangle(cornerRadius: kind == .channel ? side * 0.28 : side / 2, style: kind == .channel ? .continuous : .circular)
            .fill(Theme.tint(hue)).frame(width: side, height: side)
            .overlay { Text(initials(person).prefix(letters)).font(.pli(side * (letters == 1 ? 0.42 : 0.35), 600)).foregroundStyle(Theme.onTint(hue)) }
    }
}

struct LabelDot: View {
    var label: MailLabel
    var size: CGFloat = 9
    var body: some View {
        Circle().fill(Color(nsColor: NSColor(hex: label.shownColor.backgroundColor) ?? .gray))
            .overlay { Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5) }
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Un texte avec les mots cherchés mis en évidence.
@MainActor func marked(_ text: String, _ words: [String]) -> AttributedString {
    guard !words.isEmpty else { return AttributedString(text) }
    var out = AttributedString()
    for part in Excerpt.mark(text, words) {
        var piece = AttributedString(part.text)
        if part.hit { piece.backgroundColor = Theme.signal.opacity(0.55); piece.foregroundColor = Theme.foreground }
        out += piece
    }
    return out
}
