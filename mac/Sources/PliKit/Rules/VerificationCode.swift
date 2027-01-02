import Foundation

/// Reconnaissance locale, limitée aux codes numériques explicitement annoncés.
/// Un doute sur la nature du nombre ou deux codes différents : laisser le mail tel quel.
public enum VerificationCode {
    private static let hint = Pattern(#"\b(?:code|otp|passcode|password|verification|connexion)\b"#, .caseInsensitive)
    private static let purpose = Pattern(
        #"\b(?:otp|(?:one[ -]time|verification|security|access|login|log[ -]in|sign[ -]in|authentication|confirmation|2fa|two[ -]factor|password reset) (?:code|passcode|password|pin)|code (?:de |d['’]|pour (?:vous |te )?)?(?:verification|connexion|confirmation|validation|securite|acces|authentification|reinitialisation|a usage unique|connecter|verifier)|mot de passe a usage unique)\b"#
    )
    private static let generic = Pattern(#"\b(?:votre|ton|your|this|ce) (?:code|passcode)\b"#)
    private static let temporary = Pattern(#"\b(?:expire[rs]?|valid for|valable pendant|sign[ -]in|log[ -]in|vous connecter|te connecter)\b"#)
    private static let unrelated = Pattern(#"\b(?:code (?:promo(?:tionnel)?|postal|de reduction|de retrait|de suivi|de commande)|promo code|discount code|zip code|tracking number)\b"#)
    private static let link = Pattern(#"(?:https?://|www\.)\S+|(?<!\S)\S+@\S+"#)
    private static let whitespace = Pattern(#"\s+"#)
    // Chiffres contigus, deux groupes ou une cellule HTML par chiffre.
    private static let numbers = Pattern(#"(?<![\p{L}\d_+/#-])(?:[0-9]{3}[ -][0-9]{3}|[0-9]{4}[ -][0-9]{4}|[0-9]{2}[ -][0-9]{2}|[0-9](?: [0-9]){3,7}|[0-9]{4,8})(?![\p{L}\d_/-])"#)
    private static let otherNumber = Pattern(#"(?:\b(?:commande|colis|facture|reference|order|invoice|tracking|montant|ending in|finissant par|tel|telephone)\b.{0,12}|\d[ .-])$"#)

    public static func find(in message: Message) -> String? {
        guard !message.has("SENT"), !message.has("DRAFT"), !message.has("SPAM"), !message.has("TRASH"),
              message.subject.utf8.count <= 512 else { return nil }
        let source = message.html.isEmpty ? message.text : message.html
        guard source.utf8.count <= 256_000,
              hint.test(message.subject) || hint.test(String(source.prefix(8_000))),
              let visible = Reader.verificationText(message), visible.utf8.count <= 8_000 else { return nil }
        let body = visible.unixLines.lines.prefix { !$0.trimmedStart.hasPrefix(">") }.joined(separator: "\n")
        // Ne pas fusionner deux nombres quand le code est répété au début du mail.
        let text = whitespace.replace(link.replace((message.subject + " | " + body).folded, " "), " ")
        guard !unrelated.test(text) else { return nil }
        let strong = purpose.test(text)
        guard strong || generic.test(text) && temporary.test(text) else { return nil }
        var found: String?
        for match in numbers.matches(text) {
            let before = String(text[..<match.range.lowerBound].suffix(84))
            let after = String(text[match.range.upperBound...].prefix(72))
            guard !otherNumber.test(before), !after.hasPrefix(" €"), !after.hasPrefix(" %"),
                  !(after.first == " " && after.dropFirst().first?.isNumber == true) else { continue }
            let digits = match[0].filter(\.isNumber)
            if digits.count == 4, (1900...2099).contains(Int(digits) ?? 0), !before.hasSuffix(": ") { continue }
            let around = before + " " + after
            guard purpose.test(around) || generic.test(around) || strong && before.hasSuffix("code: ") else { continue }
            if let found, found != digits { return nil }
            found = digits
        }
        return found
    }
}
