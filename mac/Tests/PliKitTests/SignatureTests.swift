import Foundation
import Testing
@testable import PliKit

private let hugo = Address(name: "Hugo Lambert", email: "hugo.lambert@menuiserie.example")
private func mail(_ text: String = "", html: String = "", subject: String = "Volets", from: Address = hugo, bulk: Bool = false, files: [PliKit.Attachment] = []) -> Message {
    let meta = MessageMeta(id: UUID().uuidString, threadId: "t", labelIds: ["INBOX"], date: Date(timeIntervalSinceNow: -86_400), from: from, to: [], cc: [], subject: subject, snippet: "", bulk: bulk)
    var message = Message(meta: meta, text: text, html: html)
    message.attachments = files
    return message
}
private func shown(_ message: Message) -> String { if case .text(let body) = Reader.body(message) { body.plain } else { "(page)" } }
private func signed(_ message: Message) -> String { Reader.signature(message).map(\.text).joined() }

private let logo = #"<img width="90" height="40" src="https://menuiserie.example/logo.png">"#
private let card = """
    <table><tr><td>\(logo)</td><td><table><tr><td><b>Hugo Lambert</b></td></tr><tr><td>Chef d'atelier</td></tr>\
    <tr><td>Tél</td><td>01 99 00 12 34</td></tr><tr><td><a href="mailto:hugo.lambert@menuiserie.example">hugo.lambert@menuiserie.example</a></td></tr>\
    <tr><td>12 rue des Tilleuls, 69003 Lyon</td></tr></table></td></tr><tr><td>\(logo)\(logo)\(logo)\(logo)</td></tr></table>
    """

/// La signature se cache, jamais une phrase.
@Suite struct SignatureTests {
    @Test func companyCard() {
        let message = mail(html: "<div><p>Bonjour Camille,</p><p>Les volets sont prêts.</p><p>Cordialement,</p>\(card)</div>")
        #expect(shown(message) == "Bonjour Camille,\n\nLes volets sont prêts.\n\nCordialement,")
        let sign = signed(message)
        #expect(sign.contains("Hugo Lambert\nChef d'atelier\nTél 01 99 00 12 34") && sign.contains("69003 Lyon") && !sign.contains("\n\n"), "\(sign)")
        #expect(Reader.signature(message).contains { $0.href == "mailto:hugo.lambert@menuiserie.example" })
        // On la cherche encore, et on la lit en grand.
        #expect(Reader.searchable(message, fresh: true).contains("01 99 00 12 34"))
        #expect(Reader.letter(message)?.signature == Reader.signature(message))
    }

    @Test func answersKeepOnlyTheirWords() {
        let copy = #"<div style="border-top:solid #E1E1E1 1pt"><p><b>De :</b> Camille Roche<br><b>Envoyé :</b> lundi 08:40<br><b>À :</b> Hugo Lambert<br><b>Objet :</b> Volets</p></div><p>Quand passez-vous ?</p>"#
        let message = mail(html: "<p>Jeudi matin, si cela vous convient.</p>\(card)\(copy)", subject: "RE: Volets")
        #expect(shown(message) == "Jeudi matin, si cela vous convient.")
        #expect(signed(message).hasPrefix("Hugo Lambert") && !signed(message).contains("Quand passez-vous"))
        #expect(Reader.letter(message)?.history.count == 1)
    }

    @Test func linesInOneParagraph() {
        let message = mail(html: "<div>Bonjour,<br><br>C'est noté pour mardi.<br><br>Bien à vous,<br>Hugo Lambert<br>Menuiserie des Tilleuls<br>Mob. : 06 39 98 12 34<br>www.menuiserie.example</div>")
        // Le nom qui suit la formule finit la lettre : il reste.
        #expect(shown(message) == "Bonjour,\n\nC'est noté pour mardi.\n\nBien à vous,\nHugo Lambert")
        #expect(signed(message) == "Menuiserie des Tilleuls\nMob. : 06 39 98 12 34\nwww.menuiserie.example")
    }

    @Test func plainText() {
        let message = mail("Bonjour,\n\nLe devis est en route.\n\nHugo\n\nHugo Lambert\nChef d'atelier\n01 99 00 12 34\nhugo.lambert@menuiserie.example\n\nCe message est confidentiel. Si vous n'êtes pas le destinataire, merci de le détruire.")
        #expect(shown(message) == "Bonjour,\n\nLe devis est en route.\n\nHugo")
        #expect(signed(message).hasPrefix("Hugo Lambert\nChef d'atelier\n01 99 00 12 34"))
        // Celle que le logiciel a marquée se relit aussi.
        let marked = mail("Bonjour\n-- \nHugo Lambert")
        #expect(shown(marked) == "Bonjour" && signed(marked) == "Hugo Lambert")
    }

    @Test(arguments: ["Envoyé de mon iPhone", "Envoyé depuis mon mobile", "Sent from my iPhone", "Télécharger Outlook pour iOS"])
    func devices(_ line: String) {
        let message = mail(html: "<div>Ok pour moi</div><div><br></div><div>\(line)</div>")
        // Rien à relire : pas de bouton pour si peu.
        #expect(shown(message) == "Ok pour moi" && signed(message).isEmpty)
    }

    /// Chacun de ces messages se lit en entier.
    @Test(arguments: [
        "Bonjour,\n\nVoici mes coordonnées :\n\nHugo Lambert\n06 39 98 12 34",
        "Tu peux me joindre quand tu veux.\n\nHugo Lambert\n06 39 98 12 34",
        "Appelle plutôt Inès Garnier\n06 39 98 55 66",
        "Le magasin a changé d'adresse :\n12 rue des Tilleuls, 69003 Lyon",
        "Rendez-vous là-bas\n12 rue des Tilleuls, 69003 Lyon\n14 h 30",
        "Bonjour,\n\nIl reste deux volets.\n\nCordialement,\nHugo Lambert",
        "Hugo Lambert\n01 99 00 12 34",
        "Les mesures\nHauteur 2 m 10\nLargeur 0 m 90\nHugo",
        "Référence de la commande\n4500 1234 5678 9012\nMerci",
        "Merci\n\nHugo Lambert\n01 99 00 12 34\n\nPS : pense à la clé du portail",
        "Merci\n\nHugo Lambert\n01 99 00 12 34\n\nTu passes vers quelle heure ?",
        "Bonjour,\nJ'ai un virus, je ne viendrai pas demain.",
        "Bonjour,\nL'environnement de test ne répond plus",
        "Bonjour,\nMerci de garder cette offre confidentielle",
        "Hi,\nCan you check the proofs before printing?",
        "Hi,\nThe error is in the message we sent",
        "Salut,\nJ'ai vérifié, ton PC a bien un virus.",
        "Bonjour,\nJ'ai envoyé la pièce jointe au mauvais destinataire par erreur, peux-tu la supprimer sans l'ouvrir ?",
        "Hi,\nCan you check page three before printing this?",
        "Hi,\nI think the staging environment still does not print the logs.",
        "Ok.\nEnvoyé depuis le téléphone de maman. Papa va bien.",
    ])
    func nothingIsLost(_ text: String) { check(text) }

    /// Des lignes utiles, avec un nom et un numéro tout près.
    @Test(arguments: [
        "Nouveau message depuis le site\nNom : Hugo Lambert\nEmail : hugo.lambert@menuiserie.example\nTéléphone : 06 39 98 12 34\nMessage : Devis pour 3 fenêtres",
        "Nouveau message depuis le site\nNom\nHugo Lambert\nEmail\nhugo.lambert@menuiserie.example\nTéléphone\n06 39 98 12 34\nMessage\nUn devis pour trois fenêtres",
        "Rendez-vous chez moi\nHugo Lambert, 12 rue des Tilleuls, 69003 Lyon",
        "Le colis est parti\nEnvoyé avec Colissimo, suivi 6A12345678901",
        "Bonjour,\nOn se retrouve samedi.\nBonne journée\nSalle des fêtes, 3 place de la Mairie\nCode d'entrée 4521, tél. 06 39 98 12 34",
        "Bonjour,\nOn se retrouve samedi.\nBonne journée\nSalle des fêtes, 3 place de la Mairie\nTél. 06 39 98 12 34",
        "Voici la facture\nMontant 450 €\nIBAN FR76 3000 4000 0312 3456 7890 143\nRéférence 2026-0042\nQuestions : hugo.lambert@menuiserie.example",
        "Bonjour,\nPour demain\nContact sur place\nHugo Lambert\n06 39 98 12 34",
        "Les inscrits\nHugo Lambert\nInès Garnier\nPaul Vasseur\nMarc Petit\nLéa Roux\nZoé Blanc\nStandard 01 99 00 12 34",
        "Tout est là\nwww.menuiserie.example\nhugo.lambert@menuiserie.example",
        "Voici mes infos\nHugo Lambert\n06 39 98 12 34",
        "Here are my details\nHugo Lambert\n+33 6 39 98 12 34",
        "Merci\nHugo Lambert\n01 99 00 12 34\nN'oublie pas le pain",
        "Merci\nHugo Lambert\n01 99 00 12 34\nSamedi, 12 rue des Tilleuls, 69003 Lyon",
        "Merci\nHugo Lambert\n01 99 00 12 34\nCode du portail 4521",
        "Je passe jeudi.\nHugo Lambert\n06 39 98 12 34\nApporte les clés du garage",
        "Je passe jeudi.\nHugo Lambert\n06 39 98 12 34\nEntrée par la cour",
        "Je passe jeudi.\nHugo Lambert\n06 39 98 12 34\nD'accord pour moi",
        "Je passe jeudi.\nHugo Lambert\n06 39 98 12 34\nBravo à toute l'équipe !",
        "Je passe jeudi.\nHugo Lambert\n06 39 98 12 34\n12 rue des Tilleuls, code 4521",
        "Je passe jeudi.\nHugo Lambert\n06 39 98 12 34\nTotal 12500 TTC",
        "Je passe jeudi.\nHugo Lambert\n06 39 98 12 34\nSalle des fêtes, 3 place de la Mairie",
        "Les inscrits\nHugo Lambert 06 39 98 12 34\nInès Garnier 06 39 98 55 66\nPaul Vasseur 06 39 98 77 88",
        "Les inscrits\nHugo Lambert\n06 39 98 12 34\nInès Garnier\n06 39 98 55 66",
        "Les photos du stage sont en ligne.\nÀ bientôt\nhttps://www.menuiserie.example/photos/stage",
        "Les photos du stage sont en ligne.\nHugo Lambert\n06 39 98 12 34\nhttps://www.menuiserie.example/photos/stage",
    ])
    func usefulLinesStay(_ text: String) { check(text) }

    /// Et celles-ci sont bien des signatures.
    @Test(arguments: [
        ("Je passe jeudi.\n\nLAMBERT Hugo\nGérant\nTél. : 01 99 00 12 34", "Je passe jeudi."),
        ("Je passe jeudi.\n\nM. Hugo Lambert | Chef d'atelier | 01 99 00 12 34", "Je passe jeudi."),
        ("Je passe jeudi.\n\nCordialement\nHugo\n06 39 98 12 34", "Je passe jeudi.\n\nCordialement\nHugo"),
        ("Je passe jeudi.\n\nBonne journée,\nL'atelier\nMenuiserie des Tilleuls\n8 rue du 8 mai 1945, 69003 Lyon\nSIRET 123 456 789 00012\nhugo.lambert@menuiserie.example", "Je passe jeudi.\n\nBonne journée,\nL'atelier"),
        ("Thursday works.\n\nKind regards,\n\nHugo Lambert\nHead of Workshop\n+33 1 99 00 12 34\nPlease consider the environment before printing this email.", "Thursday works.\n\nKind regards,\n\nHugo Lambert"),
        ("Je passe jeudi.\n\nHugo Lambert\nLigne directe 01 99 00 12 34\nwww.linkedin.com/in/hugo-lambert\nMenuiserie des Tilleuls\nLinkedIn | Facebook", "Je passe jeudi."),
        ("Je passe jeudi.\n\nHugo Lambert\n01 99 00 12 34\nPrendre rendez-vous\nEnvoyé de mon iPhone", "Je passe jeudi."),
        ("Je passe jeudi.\n\nMaître Hugo Lambert\nConseiller, France & Benelux\nMob : +33 (0)6 39 98 12 34 / 01.99.00.12.34 poste 214\n12-14 rue des Tilleuls - 69003 LYON\nDu lundi au vendredi de 9h à 18h\nORIAS n° 12 345 678\nSuivez-nous sur LinkedIn | Facebook\nPensez à l'environnement avant d'imprimer ce mail.", "Je passe jeudi."),
        ("Je passe jeudi.\n\nHugo Lambert\nhugo.lambert@menuiserie.example<mailto:hugo.lambert@menuiserie.example>\n[cid:image001.png@01DB1234.5678ABCD]\nBook a meeting with me", "Je passe jeudi."),
        ("Je passe jeudi.\n\nCe message et ses pièces jointes sont confidentiels. Si vous n'êtes pas le destinataire, merci de le supprimer.", "Je passe jeudi."),
    ])
    func cards(_ text: String, _ left: String) {
        #expect(shown(mail(text)) == left)
        #expect(!signed(mail(text)).isEmpty)
        // Les miens sont tels que je les ai écrits.
        var own = mail(text)
        own.meta.labelIds = ["SENT"]
        #expect(shown(own) == text)
    }

    private func check(_ text: String) {
        #expect(shown(mail(text)) == text && signed(mail(text)).isEmpty)
        let html = text.components(separatedBy: "\n").map { $0.isEmpty ? "<div><br></div>" : "<div>\($0)</div>" }.joined()
        #expect(shown(mail(html: html)) == text && signed(mail(html: html)).isEmpty)
    }

    @Test func picturesInTheEnd() {
        let photo = PliKit.Attachment(id: "p", messageId: "m", name: "IMG_2031.jpeg", mime: "image/jpeg", size: 900_000, cid: "p", inline: true)
        let mark = PliKit.Attachment(id: "l", messageId: "m", name: "logo.png", mime: "image/png", size: 9_000, cid: "logo", inline: true)
        // Une photo posée après la signature est le message : tout ce qui la précède reste.
        let last = mail(html: "<p>Voilà le portail</p><p>Hugo Lambert</p><p>01 99 00 12 34</p><img src=\"cid:p\">", files: [photo])
        #expect(shown(last).contains("01 99 00 12 34") && Reader.roles(last) == [.photo])
        // Avant elle, elle se montre, et le logo d'après s'en va.
        let first = mail(html: "<p>Voilà le portail</p><img src=\"cid:p\"><p>Hugo Lambert</p><p>01 99 00 12 34</p><img src=\"cid:logo\">", files: [photo, mark])
        #expect(shown(first) == "Voilà le portail" && Reader.roles(first) == [.photo, .decor])
    }

    @Test func otherSenders() {
        let html = "<p>Bonjour,</p><p>Votre dossier avance.</p>\(card)"
        // Le nom de quelqu'un d'autre, sans formule de fin : rien ne dit que c'est sa signature.
        #expect(signed(mail(html: html.replacingOccurrences(of: logo, with: ""), from: Address(name: "Inès Garnier", email: "ines@voisins.example"))).isEmpty)
        // Sans nom affiché, son adresse le dit.
        #expect(signed(mail(html: html, from: Address(name: "", email: "hugo.lambert@menuiserie.example"))).hasPrefix("Hugo Lambert"))
        // Un envoi en nombre garde son pied de page.
        #expect(signed(mail(html: html, bulk: true)).isEmpty)
    }

    @Test func pagesLoseTheirsToo() {
        let grid = String(repeating: "<table bgcolor=\"#eeeeee\"><tr><td>Lot</td><td>Prix</td></tr></table>", count: 5)
        let message = mail(html: "<html><head><style>td{color:red}</style></head><body><p>Le détail des lots, comme convenu.</p>\(grid)<p>Cordialement,</p>\(card)</body></html>")
        #expect(Reader.body(message) == .rich)
        let page = Reader.page(message, images: true, own: true).html
        #expect(page.contains("Prix") && page.contains("color:red") && !page.contains("01 99 00") && !page.contains("logo.png"))
        #expect(signed(message).hasPrefix("Hugo Lambert") && !Reader.plain(message).contains("01 99 00"))
        #expect(Reader.page(message, images: true).html.contains("01 99 00"))
    }

    /// La dernière phrase finit dans la balise qui porte aussi la signature.
    @Test(arguments: ["span", "b", "font", "a"])
    func tagsAcrossLines(_ tag: String) {
        let message = mail(html: "<div>Merci pour tout.</div><div>Le code est <\(tag)>4521<br><br>Hugo Lambert<br>06 39 98 12 34</\(tag)></div>")
        #expect(shown(message) == "Merci pour tout.\nLe code est 4521" && signed(message).hasPrefix("Hugo Lambert"))
    }

    @Test func tablesKeepTheirLines() {
        let rows = [("Acompte", "450 €"), ("Solde", "900 €"), ("Hugo Lambert", "06 39 98 12 34")].map { "<tr><td>\($0.0)</td><td>\($0.1)</td></tr>" }.joined()
        let message = mail(html: "<p>Bonjour,</p><table>\(rows)</table>")
        #expect(shown(message).contains("Solde 900 €") && signed(message).contains("06 39 98 12 34"))
        let words = mail(html: "<p>Bonjour,</p><table><tr><td>Salon</td><td>Blanc</td></tr><tr><td>Cuisine</td><td>Gris</td></tr><tr><td>Hugo Lambert</td><td>06 39 98 12 34</td></tr></table>")
        #expect(shown(words).contains("Cuisine Gris"))
    }

    @Test func pastedPhotosStay() {
        let photo = PliKit.Attachment(id: "p", messageId: "m", name: "image0.jpeg", mime: "image/jpeg", size: 90_000, cid: "p", inline: true)
        let plain = PliKit.Attachment(id: "p", messageId: "m", name: "fuite.png", mime: "image/png", size: 90_000, cid: "p", inline: true)
        for file in [photo, plain] {
            let message = mail(html: "<p>Voilà la fuite</p><img src=\"cid:p\"><p>Hugo Lambert</p><p>01 99 00 12 34</p>", files: [file])
            #expect(shown(message) == "Voilà la fuite" && Reader.roles(message) == [.photo], "\(file.name)")
        }
    }

    @Test func rightToLeftPages() {
        let grid = String(repeating: "<table><tr><td>Lot</td></tr></table>", count: 5)
        let message = mail(html: "<html dir=\"rtl\"><body bgcolor=\"#eeeeee\"><p>Les lots.</p>\(grid)<p>Cordialement,</p>\(card)</body></html>")
        let page = Reader.page(message, images: true, own: true).html
        #expect(page.contains("dir=\"rtl\"") && page.contains("#eeeeee") && !page.contains("01 99 00"), "\(page.prefix(200))")
    }

    @Test func draftsKeepEverything() {
        let html = "<div>Bonjour,</div><div>Voici la date.</div><div>Hugo Lambert</div><div>01 99 00 12 34</div>"
        #expect(Reader.unfinished(mail("Bonjour,\nVoici la date.\nHugo Lambert\n01 99 00 12 34", html: html)).typed.contains("01 99 00 12 34"))
        #expect(Reader.unfinished(mail("Bonjour,\nVoici la date.\nHugo Lambert\n01 99 00 12 34")).typed.contains("01 99 00 12 34"))
    }

    @Test func staysQuick() {
        let deep = String(repeating: "<div>", count: 4000) + card + String(repeating: "</div>", count: 4000)
        let long = String(repeating: "<p>Bonjour 01 99 00 12 34, rue des Tilleuls. </p>", count: 6000)
        let wide = "<p>" + String(repeating: "a.b-c.d@ 0 1 2 3 4 ", count: 20_000) + "</p>"
        let marks = "<p>Bonjour " + String(repeating: "\(logo)a", count: 6000) + "</p>"
        let start = Date()
        for html in [deep, long + card, wide + card, marks + card, String(repeating: card, count: 300)] { _ = Reader.signature(mail(html: html)) }
        #expect(Date().timeIntervalSince(start) < 8)
    }
}
