import Foundation

/// Une couleur par sujet : dans une discussion, on voit d'un coup d'œil où l'un finit et où l'autre commence.
public enum Topics {
    /// Ni le jaune de mes messages, ni le rouge des erreurs.
    static let hues: [Double] = [150, 200, 250, 300, 345]

    /// `order` : le sujet de chaque message, dans l'ordre affiché. Un sujet garde sa couleur, sauf s'il devient voisin d'un autre qui a la même.
    static func paint(_ order: [String], _ known: [String: Double]) -> [String: Double] {
        var beside: [String: Set<String>] = [:]
        for (a, b) in zip(order, order.dropFirst()) where a != b {
            beside[a, default: []].insert(b)
            beside[b, default: []].insert(a)
        }
        let topics = order.unique
        var painted: [String: Double] = [:]
        // Ce qui a déjà une couleur passe d'abord, en commençant par le plus récent : charger des échanges plus anciens ne repeint pas ce qu'on lit.
        for topic in topics.reversed().filter({ known[$0] != nil }) + topics.filter({ known[$0] == nil }) {
            let taken = Set((beside[topic] ?? []).compactMap { painted[$0] })
            let free = hues.filter { !taken.contains($0) }
            var hue = known[topic]
            if hue.map(taken.contains) ?? true {
                // Celle que son identifiant désigne : un sujet a la même couleur dans la discussion, le volet et la recherche.
                // Trop proche de celle d'un voisin, la plus éloignée d'eux.
                let start = Int(stableHash(topic) % UInt32(hues.count)), own = hues[start]
                func rank(_ hue: Double) -> (Double, Int) { (-(taken.map { distance($0, hue) }.min() ?? 0), (hues.firstIndex(of: hue)! - start + hues.count) % hues.count) }
                hue = taken.contains { distance($0, own) < 90 } ? (free.isEmpty ? hues : free).min { rank($0) < rank($1) } : own
            }
            painted[topic] = hue
        }
        return known.merging(painted) { _, new in new }
    }
    /// Sur le cercle des couleurs.
    private static func distance(_ a: Double, _ b: Double) -> Double { let gap = abs(a - b); return min(gap, 360 - gap) }
}
