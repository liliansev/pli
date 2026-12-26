import Foundation

/// Une demande qui se règle en moins de deux minutes : courte, simple, sans rien à lire à côté.
/// Dans le doute, Pli ne dit rien : une promesse de deux minutes doit être tenue.
public enum Quick {
    private static let words = 60
    /// Ce qui demande de s'asseoir : lire, écrire ou remplir autre chose que la réponse.
    private static let heavy = Pattern(#"\b(re)?(lis|lire|lisez|lecture|redige[rz]?|redaction|ecris|ecrire|prepare[rz]?|corrige[rz]?|corrections?|complete[rz]?|rempli[rs]?|remplissez|analyse[rz]?|(peux|peut|pourrais|pourrait|pouvez|pourriez|tu|vous|me|nous) faire|refonte|detaille[rz]?|en detail|chiffre[rz]?|chiffrage|devis|contrats?|maquettes?|rapports?|dossiers?|presentations?|cahier des charges|formulaires?|questionnaires?|comptes?[- ]rendus?|propositions?|documents?|budgets?|plannings?|brief|slides?|review|draft|report|proposal|contract|fill (in|out))\b"#)

    static func fits(_ message: Message) -> Bool {
        // Un fichier joint se lit d'abord. Une photo se regarde d'un coup d'œil.
        guard message.reaction == nil, !message.attachments.contains(where: { !$0.isPicture }) else { return false }
        return fits(Reader.plain(message))
    }
    public static func fits(_ text: String) -> Bool {
        text.split(whereSeparator: \.isWhitespace).count <= words && Ask.count(text) <= 2 && !heavy.test(text.folded.replacingOccurrences(of: "’", with: "'"))
    }
    /// Une minute et demie chacune, arrondi vers le haut : on finit plutôt en avance.
    public static func minutes(_ count: Int) -> Int { max(2, Int((Double(count) * 1.5).rounded(.up))) }
}
