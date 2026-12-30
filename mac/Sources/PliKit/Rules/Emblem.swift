import Foundation

/// Le logo officiel d'une marque : celui qu'elle publie pour les messageries, et que Gmail montre à côté de ses e-mails (norme BIMI).
/// Il est annoncé dans le nom de domaine lui-même, à une place fixe.
enum Emblem {
    static func place(_ site: String) -> String { "default._bimi." + site }

    /// L'adresse du dessin. Comme Gmail, on ne retient que les marques qui publient aussi leur certificat : les autres n'ont rien prouvé.
    static func drawing(_ record: String) -> URL? {
        var fields: [String: String] = [:]
        for part in record.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map { String($0).trimmed }
            if pair.count == 2 { fields[pair[0].lowercased()] = pair[1] }
        }
        guard fields["v"]?.uppercased() == "BIMI1", let proof = fields["a"].flatMap(URL.init), Logo.isSafe(proof),
              let url = fields["l"].flatMap(URL.init), Logo.isSafe(url) else { return nil }
        return url
    }

    /// Un dessin fait pour bloquer l'app se cache dans des définitions qui s'appellent l'une l'autre.
    static func isPlain(_ svg: Data) -> Bool {
        let text = String(decoding: svg, as: UTF8.self)
        return text.contains("<svg") && !text.contains("<!ENTITY")
    }
}
