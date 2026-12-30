import PliKit
import SwiftUI

/// Une colonne posée sur le fond choisi dans Apparence, comme la barre latérale : la liste, un brouillon ouvert, le volet.
/// Sinon elle prend toute la place, d'un bord à l'autre.
private struct Afloat: ViewModifier {
    var floats: Bool
    /// Le motif autour d'elle. Rien quand la discussion le montre déjà dessous.
    var ground: String?
    /// La marge à gauche. Rien quand la colonne d'à côté a déjà fait la sienne.
    var leading: CGFloat
    var trailing: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let edges = floats ? EdgeInsets(top: 8, leading: leading, bottom: 8, trailing: trailing) : EdgeInsets()
        content.padding(.leading, edges.leading).padding(.trailing, edges.trailing).padding(.bottom, edges.bottom)
            .mask { Group { if floats { shape.padding(edges) } else { Rectangle() } }.ignoresSafeArea() }
            .background {
                Group {
                    if floats { shape.fill(Theme.background).padding(edges).background { if let ground { Backdrop.Shared(seed: ground) } } } else { Theme.background }
                }.ignoresSafeArea()
            }
            // Au-dessus : la barre de défilement couvrirait le contour.
            .overlay { if floats { shape.strokeBorder(Theme.border).padding(edges).ignoresSafeArea().allowsHitTesting(false) } }
    }
}

extension View {
    func afloat(_ floats: Bool = true, on ground: String? = nil, leading: CGFloat = 0, trailing: CGFloat = 0) -> some View { modifier(Afloat(floats: floats, ground: ground, leading: leading, trailing: trailing)) }
}

extension Mailbox {
    /// Le motif derrière toute la fenêtre : celui de la discussion ouverte.
    var ground: String { openKey ?? "pli" }
}
