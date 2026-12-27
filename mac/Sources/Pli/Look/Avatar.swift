import PliKit
import SwiftUI

extension EnvironmentValues {
    /// Faux dans le spam et dans un historique cité, où n'importe qui peut écrire n'importe quel nom :
    /// la photo d'un proche ou le logo d'une banque y aiderait surtout un imposteur.
    @Entry var trustsSenders = true
}

/// Rond pour une personne, carré arrondi pour un service, deux pastilles pour un groupe.
struct Avatar: View {
    var kind: ConversationKind
    var people: [Address]
    var isService = false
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
        Disc(person: person, isService: isService, side: side, letters: letters)
    }
}

/// La photo de quelqu'un ou le logo d'une entreprise ; ses initiales tant qu'il n'y en a pas.
private struct Disc: View {
    let person: Address
    let isService: Bool
    let side: CGFloat
    let letters: Int
    @Environment(\.trustsSenders) private var trustsSenders

    var body: some View {
        let isFirm = isService || Faces.shared.firm(person, isService: isService) != nil
        let shape = RoundedRectangle(cornerRadius: isFirm ? side * 0.28 : side / 2, style: isFirm ? .continuous : .circular)
        let image = trustsSenders ? Faces.shared.image(person, isService: isService) : nil
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).clipShape(shape)
                    .overlay { shape.strokeBorder(Theme.foreground.opacity(0.1), lineWidth: 0.5) }.transition(.opacity)
            } else {
                let hue = Hue.of(person.email)
                shape.fill(Theme.tint(hue))
                    .overlay { Text(initials(person).prefix(letters)).font(.pli(letters == 1 ? max(side * 0.42, 10.5) : side * 0.35, 600)).foregroundStyle(Theme.onTint(hue)) }
            }
        }
        .frame(width: side, height: side)
        .animation(.easeOut(duration: 0.2), value: image == nil)
    }
}

/// Le carré de couleur d'un libellé. Un rond, lui, est toujours une personne ou un message non lu.
struct LabelDot: View {
    var label: MailLabel
    var size: CGFloat = 9
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        shape.fill(Color(nsColor: NSColor(hex: label.shownColor.backgroundColor) ?? .gray))
            .overlay { shape.strokeBorder(.black.opacity(0.12), lineWidth: 0.5) }
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Un texte avec les mots cherchés mis en évidence.
@MainActor func marked(_ text: String, _ words: [String]) -> AttributedString {
    guard !words.isEmpty else { return AttributedString(text) }
    var out = AttributedString()
    for part in Excerpt.mark(text, words) {
        var piece = AttributedString(part.text)
        if part.hit { piece.backgroundColor = Theme.signal; piece.foregroundColor = Theme.onSignal }
        out += piece
    }
    return out
}
