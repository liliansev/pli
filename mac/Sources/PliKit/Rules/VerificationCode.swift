import Foundation

/// Reconnaissance locale. Le contexte indique s'il s'agit d'une vérification,
/// le texte d'origine donne la valeur exacte à copier, casse comprise.
public enum VerificationCode {
    private static let hint = Pattern(#"\b(?:code|otp|passcode|password|verification|connexion|steam guard)\b"#, .caseInsensitive)
    private static let purpose = Pattern(
        #"\b(?:otp|steam guard|(?:steam|one[ -]time|verification|security|access|login|log[ -]in|sign[ -]in|authentication|confirmation|2fa|two[ -]factor|password reset) (?:code|passcode|password|pin)|code (?:de |d['’]|pour (?:vous |te )?)?(?:steam|verification|connexion|confirmation|validation|securite|acces|authentification|reinitialisation|a usage unique|connecter|verifier)|mot de passe a usage unique)\b"#
    )
    private static let generic = Pattern(#"\b(?:votre|ton|your|this|ce) (?:code|passcode)\b"#)
    private static let temporary = Pattern(#"\b(?:expire[rs]?|valid for|valable pendant|sign[ -]in|log[ -]in|vous connecter|te connecter)\b"#)
    private static let unrelated = Pattern(#"\b(?:code (?:promo(?:tionnel)?|postal|de reduction|de retrait|de suivi|de commande)|promo code|discount code|zip code|tracking number)\b"#)
    private static let link = Pattern(#"(?:https?://|www\.)\S+|(?<!\S)\S+@\S+"#, .caseInsensitive)
    private static let whitespace = Pattern(#"\s+"#)
    // Garder les limites des lignes : une valeur seule sous un titre est un indice.
    private static let spacing = Pattern(#"\h+"#)
    private static let candidates = Pattern(
        #"(?<![\p{L}\d_+/#-])(?<![\p{L}\d]\.)(?:[0-9]{3} [0-9]{3}|[0-9]{4} [0-9]{4}|[0-9]{2} [0-9]{2}|[A-Za-z0-9](?: [A-Za-z0-9]){3,}|[A-Za-z0-9][A-Za-z0-9_-]{3,})(?![\p{L}\d_/-]|\.[\p{L}\d])"#
    )
    private static let groupedNumber = Pattern(#"^(?:[0-9]{2}-[0-9]{2}|[0-9]{3}-[0-9]{3}|[0-9]{4}-[0-9]{4})$"#)
    private static let otherNumber = Pattern(#"\b(?:commande|colis|facture|reference|order|invoice|tracking|montant|ending in|finissant par|tel|telephone)\b.{0,12}$"#)
    private static let continuation = Pattern(#"\d[ .-]\z"#)
    private static let alternative = Pattern(#"(?:\b(?:or|ou|et|and)\b|[,;/]) *$"#)
    private static let introduction = Pattern(#"\b(?:code|otp|passcode|steam(?: guard)?|verification|connexion|confirmation|validation|securite|acces|authentification|usage unique)(?: (?:is|est(?: le suivant)?|suivant|ci-dessous|below))? *[:=]? *$"#)
    private static let explanation = Pattern(#"^ *(?:is (?:your|the)|est (?:votre|ton|le))\b"#)
    private static let labels: Set<String> = ["CODE", "STEAM", "GUARD", "STEAMGUARD", "LOGIN", "PASSWORD", "ACCESS", "SECURITY", "VERIFICATION", "CONFIRMATION", "CONNEXION", "VALIDATION", "IMPORTANT", "EMAIL", "YOUR", "VOTRE", "HERE", "BELOW", "EXPIRES"]

    /// Écarter les mots courants et les titres, y compris « STEAM GUARD ».
    private static func looksLikeCode(_ token: String) -> Bool {
        guard token.count <= 64, let last = token.last, last.isLetter || last.isNumber else { return false }
        if token.contains(where: \.isNumber) { return true }
        let letters = token.filter(\.isLetter)
        return letters.count >= 4 && !labels.contains(letters.uppercased())
            && letters.filter(\.isUppercase).count >= 2
    }

    public static func find(in message: Message) -> String? {
        guard !message.has("SENT"), !message.has("DRAFT"), !message.has("SPAM"), !message.has("TRASH"),
              message.subject.utf8.count <= 512 else { return nil }
        let source = message.html.isEmpty ? message.text : message.html
        guard source.utf8.count <= 256_000,
              hint.test(message.subject) || hint.test(String(source.prefix(8_000))),
              let visible = Reader.verificationText(message), visible.utf8.count <= 8_000 else { return nil }
        let body = visible.unixLines.lines.prefix { !$0.trimmedStart.hasPrefix(">") }.joined(separator: "\n")
        let text = spacing.replace(link.replace(message.subject + "\n" + body, " "), " ")
        let context = whitespace.replace(text.folded, " ")
        guard !unrelated.test(context) else { return nil }
        let strong = purpose.test(context)
        guard strong || generic.test(context) && temporary.test(context) else { return nil }
        var found: String?
        for match in candidates.matches(text) {
            let token = match[0].replacingOccurrences(of: " ", with: "")
            guard looksLikeCode(token) else { continue }
            let left = text[..<match.range.lowerBound].suffix(128)
            let right = text[match.range.upperBound...].prefix(80)
            let alone = left.reversed().prefix { $0 != "\n" }.allSatisfy(\.isWhitespace)
                && right.prefix { $0 != "\n" }.allSatisfy(\.isWhitespace)
            let before = whitespace.replace(String(left).folded, " ")
            let after = whitespace.replace(String(right).folded, " ")
            let around = before + " " + after
            guard purpose.test(around) || generic.test(around) || strong && (alone || before.hasSuffix("code: ")),
                  !otherNumber.test(before), !continuation.test(String(left)), !after.hasPrefix(" €"), !after.hasPrefix(" %") else { continue }
            let value: String
            if token.contains(where: \.isLetter) {
                // Ne pas retenir un mot du texte, un intitulé en capitales ou un identifiant de compte.
                guard alone || introduction.test(before) || explanation.test(after)
                    || (found != nil && alternative.test(before)) else { continue }
                value = token
            } else {
                guard token.allSatisfy(\.isNumber) || groupedNumber.test(token),
                      !(right.first == " " && right.dropFirst().first?.isNumber == true) else { continue }
                value = token.filter(\.isNumber)
                if value.count == 4, (1900...2099).contains(Int(value) ?? 0), !before.hasSuffix(": ") { continue }
            }
            if let found, found != value { return nil }
            found = value
        }
        return found
    }
}
