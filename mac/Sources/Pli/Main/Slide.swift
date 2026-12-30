import AppKit
import SwiftUI

/// Le mouvement de Pli : il part vite et se pose doucement.
@MainActor enum Glide {
    static let curve = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
    static let length = 0.32
    static var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

/// Fait passer un écran par-dessus le précédent, ou fond l'un dans l'autre. macOS garde lui-même l'image de l'ancien et anime les deux à côté de l'app :
/// la touche suivante n'attend jamais la fin du mouvement, et un nouveau mouvement remplace celui en cours.
private struct Slide: NSViewRepresentable {
    var at: String
    /// Rien : un simple fondu.
    var place: Int?

    final class Mark: NSView {
        var now: (at: String, place: Int?)?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func move(_ way: CATransitionSubtype?) {
            // La couche qui réunit tout l'écran, juste au-dessus de l'enveloppe que SwiftUI pose autour de cette vue. Sans elle, on change sans glisser.
            guard !Glide.isStill, let group = superview?.superview, group !== window?.contentView, let layer = group.layer else { return }
            let move = CATransition()
            (move.type, move.subtype) = (way == nil ? .fade : .moveIn, way)
            (move.duration, move.timingFunction) = (way == nil ? 0.2 : Glide.length, Glide.curve)
            layer.add(move, forKey: kCATransition)
        }
    }
    func makeNSView(context: Context) -> Mark { Mark() }
    func updateNSView(_ mark: Mark, context: Context) {
        let old = mark.now
        mark.now = (at, place)
        guard let old, old.at != at else { return }
        mark.move(place.map { $0 >= old.place ?? 0 ? .fromRight : .fromLeft })
    }
}

extension View {
    /// Glisse quand `at` change : depuis la droite si sa place est plus loin, depuis la gauche si on revient.
    func slides(at: String, place: Int) -> some View {
        background { Slide(at: at, place: place) }.compositingGroup().clipShape(UnderTitle())
            // L'ancien s'efface en fin de course : il laisse voir le fond de Pli, pas celui de la fenêtre.
            .background { Theme.background.ignoresSafeArea() }
    }
    /// Se fond dans sa nouvelle forme quand `at` change.
    func melts(at: String) -> some View {
        background { Slide(at: at) }.compositingGroup().clipShape(UnderTitle())
    }
}

/// Tout l'écran, bande du titre comprise.
private struct UnderTitle: Shape {
    func path(in rect: CGRect) -> Path { Path(CGRect(x: rect.minX, y: rect.minY - 80, width: rect.width, height: rect.height + 80)) }
}
