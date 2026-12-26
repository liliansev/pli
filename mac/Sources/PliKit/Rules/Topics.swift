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
        var uses: [Double: Int] = [:]
        // Ce qui a déjà une couleur passe d'abord, en commençant par le plus récent : charger des échanges plus anciens ne repeint pas ce qu'on lit.
        for topic in topics.reversed().filter({ known[$0] != nil }) + topics.filter({ known[$0] == nil }) {
            let taken = Set((beside[topic] ?? []).compactMap { painted[$0] })
            let free = hues.filter { !taken.contains($0) }
            var hue = known[topic]
            if hue.map(taken.contains) ?? true {
                // La moins employée, puis la plus éloignée de ses voisines. À égalité, celle que son identifiant désigne : la même d'une fois sur l'autre.
                let start = Int(stableHash(topic) % UInt32(hues.count))
                let choices = (free.isEmpty ? hues : free).sorted { a, b in
                    func rank(_ hue: Double) -> (Int, Double, Int) {
                        (uses[hue] ?? 0, -(taken.map { distance($0, hue) }.min() ?? 0), (hues.firstIndex(of: hue)! - start + hues.count) % hues.count)
                    }
                    return rank(a) < rank(b)
                }
                hue = choices[0]
            }
            painted[topic] = hue
            uses[hue!, default: 0] += 1
        }
        return known.merging(painted) { _, new in new }
    }
    /// Sur le cercle des couleurs.
    private static func distance(_ a: Double, _ b: Double) -> Double { let gap = abs(a - b); return min(gap, 360 - gap) }
}
