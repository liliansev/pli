import SwiftUI

/// Le cachet : l'icône de Pli, en rond comme les avatars, là où l'app dit son nom. Les petites scènes (rien à faire, fin du tri) gardent l'enveloppe jaune.
/// Image tirée de `AppIcon.icon` avec `ictool`, puis découpée en rond. `CachetLancement` est la même, à la taille de l'écran de lancement : posée hors du
/// catalogue d'images, où iOS ne la trouvait pas et ouvrait sur un écran vide.
struct Seal: View {
    var width: CGFloat = 84
    var body: some View { Image(.cachet).resizable().interpolation(.high).frame(width: width, height: width).accessibilityHidden(true) }
}
