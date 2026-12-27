import AppKit

/// La taille d'une bulle : au-delà de `most`, elle se coupe et ne garde que `kept`. L'écart entre les deux évite de cacher trois lignes.
struct Crop: Hashable {
    var most: CGFloat, kept: CGFloat

    /// De quoi savoir de quoi parle un message qu'on ne fait que croiser.
    static let small = Crop(most: 330, kept: 250)
    /// Le dernier message, c'est lui qu'on vient lire : il prend ce que la discussion peut montrer d'un coup.
    static func roomy(_ space: CGFloat) -> Crop { Crop(most: min(560, max(small.most, space)), kept: min(480, max(small.kept, space - 34))) }

    private struct Key: Hashable { var id: String, crop: Crop, width, size: CGFloat }
    @MainActor private static var known: [Key: CGFloat?] = [:]

    /// Où couper ce texte : au bas de la dernière ligne qui tient. Rien s'il tient en entier.
    @MainActor func cut(_ id: String, _ text: NSAttributedString, width: CGFloat, size: CGFloat) -> CGFloat? {
        // La plupart des messages sont courts : inutile de les mesurer.
        let turns = text.string.utf8.reduce(1) { $1 == 10 ? $0 + 1 : $0 }
        guard width > 20, (CGFloat(turns) + CGFloat(text.length) * size * 0.65 / width) * size * 1.6 > most else { return nil }
        let key = Key(id: id, crop: self, width: width, size: size)
        if let found = Self.known[key] { return found }
        if Self.known.count > 400 { Self.known = [:] }
        let found = measure(text, width: width)
        Self.known[key] = .some(found)
        return found
    }
    @MainActor private func measure(_ text: NSAttributedString, width: CGFloat) -> CGFloat? {
        let storage = NSTextStorage(attributedString: text), layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        guard layout.usedRect(for: container).height > most else { return nil }
        var cut = kept
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { line, used, _, _, stop in
            if line.maxY > kept { stop.pointee = true } else if used.width > 1 { cut = line.maxY }
        }
        return ceil(cut)
    }
}
