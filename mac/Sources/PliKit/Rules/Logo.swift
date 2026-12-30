import Foundation

/// L'entreprise derrière une adresse : son site, et l'image qui la représente.
public enum Logo {
    /// Les messageries de tout le monde : leur logo ne dirait rien de qui écrit.
    private static let everybody = Pattern(#"^(gmail|googlemail|outlook|hotmail|live|msn|yahoo|ymail|rocketmail|icloud|aol|gmx|protonmail|tutanota|fastmail|yandex)\.[a-z.]+$"#)
    private static let providers: Set = [
        "me.com", "mac.com", "appleid.com", "proton.me", "pm.me", "tuta.com", "tuta.io", "hey.com", "mail.com", "email.com", "inbox.com", "zoho.com", "zohomail.eu", "duck.com",
        "orange.fr", "wanadoo.fr", "free.fr", "sfr.fr", "neuf.fr", "cegetel.net", "club-internet.fr", "laposte.net", "bbox.fr", "numericable.fr", "aliceadsl.fr", "9online.fr",
        "skynet.be", "telenet.be", "proximus.be", "bluewin.ch", "web.de", "t-online.de", "freenet.de", "libero.it", "virgilio.it", "tiscali.it", "qq.com", "163.com", "126.com", "naver.com", "mail.ru",
    ]
    /// Des noms qui ne mènent nulle part sur Internet, ou seulement chez soi.
    private static let indoor: Set = ["local", "localhost", "localdomain", "lan", "home", "internal", "intranet", "corp", "private", "arpa", "onion", "test", "example", "invalid", "alt"]
    #if DEBUG
    /// Les adresses de la démo, pour voir des logos pendant les essais.
    nonisolated(unsafe) public static var admitsExamples = false
    #endif

    private static func isOpen(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count > 1, host.count < 254, let end = parts.last, end.count > 1 else { return false }
        #if DEBUG
        if admitsExamples, end == "example" { return true }
        #endif
        return !indoor.contains(String(end)) && (end.hasPrefix("xn--") || end.allSatisfy { ("a"..."z").contains($0) })
            && parts.allSatisfy { !$0.isEmpty && $0.count < 64 && $0.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" } }
    }
    /// Une adresse web qu'on peut lire sans risque : chiffrée, sur Internet, jamais un appareil de la maison.
    static func isSafe(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.user() == nil && url.password() == nil && (url.port ?? 443) == 443 && isOpen(LinkCheck.host(url))
    }

    /// Le site d'une adresse, sans ses sous-domaines. Rien pour une messagerie grand public.
    static func site(_ email: String) -> String? {
        guard let host = email.split(separator: "@").last.map({ $0.lowercased() }), email.contains("@"), isOpen(host) else { return nil }
        let site = LinkCheck.company(host)
        return everybody.test(site) || providers.contains(site) ? nil : site
    }

    /// Le site d'une entreprise qui écrit en son nom. Quelqu'un qui y travaille reste une personne.
    static func firm(_ person: Address, isService: Bool) -> String? {
        guard let site = site(person.email) else { return nil }
        return isService || Contacts.isDesk(person.email) || isNamed(person, site) ? site : nil
    }
    /// « Zeltner Online GmbH » écrit depuis zeltner.com. Zoé, depuis zoe@zoe.fr, n'est pas une entreprise.
    private static func isNamed(_ person: Address, _ site: String) -> Bool {
        func plain(_ text: some StringProtocol) -> String { String(text).folded.filter { $0.isLetter || $0.isNumber } }
        let label = plain(site.prefix { $0 != "." })
        let written = person.name.split { $0.isWhitespace }
        let words = written.map(plain).filter { $0.count > 2 }
        guard let first = words.first, label.hasPrefix(first) else { return false }
        let box = plain(person.email.prefix { $0 != "@" })
        // Un prénom et un nom, chacun avec sa majuscule, dont l'un sert d'adresse.
        let looksHuman = words.contains(where: box.contains) && written.allSatisfy { $0.first?.isLowercase == false }
        return box == label ? words.count == 1 : !looksHuman && !(words.count > 1 && words.joined() == label)
    }

    /// Bornée : une page faite exprès, sans jamais fermer ses balises, prendrait sinon des minutes à lire.
    private static let link = Pattern(#"<link\b[^<>]{0,2000}>"#, .caseInsensitive)
    private static let attribute = Pattern(#"\b(rel|href|sizes|type)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#, .caseInsensitive)

    /// Les images qu'une page d'accueil donne pour la représenter, la meilleure d'abord : celle prévue pour l'écran d'un téléphone est nette et bien cadrée.
    static func icons(_ html: String, at page: URL) -> [URL] {
        var found: [(url: URL, rank: Int)] = []
        for tag in link.matches(html) {
            var fields: [String: String] = [:]
            for match in attribute.matches(String(html[tag.range])) { fields[match[1].lowercased()] = match[2] + match[3] + match[4] }
            let kinds = (fields["rel"] ?? "").lowercased().split(separator: " ")
            guard let href = fields["href"]?.replacingOccurrences(of: "&amp;", with: "&"), let url = URL(string: href, relativeTo: page)?.absoluteURL, isSafe(url) else { continue }
            guard fields["type"]?.lowercased().contains("svg") != true, url.pathExtension.lowercased() != "svg" else { continue }
            let side = (fields["sizes"] ?? "").lowercased().split(separator: " ").compactMap { Int($0.prefix { $0.isNumber }) }.max()
            if kinds.contains(where: { $0.hasPrefix("apple-touch-icon") }) { found.append((url, (side ?? 180) < 96 ? 200 + (side ?? 0) : 1000 + min(side ?? 180, 512))) }
            else if kinds.contains("icon"), side ?? 32 >= 32 { found.append((url, side.map { $0 < 96 ? $0 : 500 + min($0, 512) } ?? 100)) }
        }
        let best = found.enumerated().sorted { ($1.element.rank, $0.offset) < ($0.element.rank, $1.offset) }.map(\.element.url).unique.prefix(3)
        return (best + ["/apple-touch-icon.png", "/favicon.ico"].compactMap { URL(string: $0, relativeTo: page)?.absoluteURL }).unique
    }
}
