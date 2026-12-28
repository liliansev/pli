import Foundation
import Testing
@testable import PliKit

private func text(_ message: Message) -> MessageBody.Plain? {
    if case .text(let body) = Reader.parse(message) { return body }
    return nil
}

@Suite struct Lecture {
    @Test func citationGmailRetiree() {
        let body = text(message(html: """
            <div dir="ltr">Oui, <b>parfait</b> !<br>À demain</div><div class="gmail_quote"><div class="gmail_attr">Le lun. 1 déc. 2025 à 10:00, Léa a écrit :</div><blockquote class="gmail_quote">Ancien</blockquote></div>
            """))
        #expect(body?.plain == "Oui, parfait !\nÀ demain")
        #expect(body?.hasMore == true && body?.forwarded == false)
        #expect(body?.segments.contains { $0.bold && $0.text == "parfait" } == true)
    }

    @Test func citationEnTexteBrut() {
        let body = text(message("Bien reçu.\n\nLe lun. 1 déc. 2025 à 10:00, Léa <lea@x.fr>\na écrit :\n> Ancien\n> texte"))
        #expect(body?.plain == "Bien reçu." && body?.hasMore == true)
        #expect(text(message("Bonjour\n-- \nLéa Marchand"))?.plain == "Bonjour")
    }

    @Test func historiqueOutlook() {
        let html = """
            <html><head><style>p{color:red}</style></head><body><div class="WordSection1"><p class="MsoNormal">Bonjour,</p><p class="MsoNormal">&nbsp;</p><p class="MsoNormal">Bien reçu.</p>\
            <div style="border:none"><p class="MsoNormal"><b>De :</b> Camille Roche &lt;moi@x.fr&gt;<br><b>Envoyé :</b> lundi 09:12<br><b>À :</b> Cabinet<br><b>Objet :</b> Re: TVA</p></div><p class="MsoNormal">Les voici.</p>\
            <div><p class="MsoNormal"><b>De :</b> Tom Ferrand<br><b>Envoyé :</b> jeudi 11:05<br><b>À :</b> Cabinet<br><b>Objet :</b> TVA</p></div><p class="MsoNormal">Premier message.</p></div></body></html>
            """
        let reponse = message(html: html, subject: "RE: TVA")
        #expect(text(reponse)?.plain == "Bonjour,\n\nBien reçu.")
        let lettre = Reader.letter(reponse)
        #expect(lettre?.history.map(\.who) == ["Camille Roche", "Tom Ferrand"])
        #expect(lettre?.history.first?.email == "moi@x.fr" && lettre?.history.first?.when == "lundi 09:12")
        #expect(lettre?.history.last?.segments.first?.text == "Premier message.")
        // Un formulaire de contact n'est pas une réponse : on n'y coupe rien.
        #expect(text(message(html: html, subject: "Nouveau contact"))?.plain.contains("Premier message.") == true)
    }

    /// Certains logiciels citent la page d'origine entière, avec ses propres <html> et <body>.
    @Test func reponseQuiCiteUnePageEntiere() {
        let page = "<html><head><title>Vieux</title><style>p{color:red}</style></head><body><div class=\"WordSection1\"><p class=\"MsoNormal\">Votre déclaration sera prête mardi.</p></div></body></html>"
        let cited = "<div dir=\"ltr\">Merci. Et la date du prélèvement ?</div><br><div class=\"gmail_quote\"><div class=\"gmail_attr\">Le lun. 1 déc. 2025 à 10:00, Cabinet a écrit :</div><blockquote class=\"gmail_quote\">\(page)</blockquote></div>"
        for html in [cited, "<!doctype html><html><head><title>Neuf</title></head><body>\(cited)</body></html>"] {
            let answer = message(html: html, subject: "Re: TVA")
            #expect(text(answer)?.plain == "Merci. Et la date du prélèvement ?" && text(answer)?.hasMore == true)
            #expect(Reader.letter(answer)?.history.first?.segments.first?.text == "Votre déclaration sera prête mardi.")
        }
    }

    @Test func auteurRetrouveParSonNom() {
        let known = [Address(name: "Léa Marchand", email: "lea@x.fr")]
        #expect(Reader.author(Quoted(who: "MARCHAND, Lea"), known: known).email == "lea@x.fr")
        #expect(Reader.author(Quoted(who: "Inconnu"), known: known).email == "Inconnu")
    }

    @Test func dateAnglaiseRediteEnFrancais() {
        let lettre = Reader.letter(message("Ok\n\nOn Mon, Dec 1, 2025 at 3:04 PM Lea <lea@x.fr> wrote:\n> Hello"))
        #expect(lettre?.history.first?.when == "lundi 1 décembre 2025 à 15:04")
        #expect(lettre?.history.first?.segments.first?.text == "Hello")
    }

    @Test func transfert() {
        let body = text(message("Pour info\n\n---------- Message transféré ----------\nDe : Léa\nTexte"))
        #expect(body?.plain == "Pour info" && body?.forwarded == true)
    }

    @Test func miseEnPageOuMessage() {
        let table = "<table><tr><td>x</td></tr></table>"
        #expect(Reader.parse(message(html: table, bulk: true)) == .rich)
        #expect(text(message(html: "Bonjour" + table)) != nil)
        #expect(Reader.parse(message(html: String(repeating: table, count: 4))) == .rich)
    }

    /// Une publicité pose des questions sans attendre de réponse. Une personne, même avec une signature chargée, en attend une.
    @Test func uneAfficheNeDemandeRien() {
        let table = "<table><tr><td>x</td></tr></table>", many = String(repeating: table, count: 4), ask = "<p>Would you like to see it on your shop?</p>"
        for title in ["<h1>Your new checkout</h1>", "<div style=\"margin:0; font-size:30px;color:#111\">Your new checkout</div>", "<td style=\"font:700 22pt/1.2 Arial\">Your new checkout</td>"] {
            #expect(Ask.asked(in: message(html: many + title + ask)) == "", "\(title)")
        }
        #expect(Ask.asked(in: message(html: many + ask + "<p>Not for you? <a href=\"https://x.fr\">Unsubscribe</a></p>")) == "")
        #expect(Ask.asked(in: message(html: many + "<p>Tu veux essayer ?</p><p>Pour vous désabonner, cliquez ici.</p>")) == "")
        // Une signature à étages, un nom en gras : quelqu'un a bien écrit.
        #expect(Ask.asked(in: message(html: "<p>Peux-tu relire le devis ?</p>" + many + "<div style=\"font-size:18px\"><b>Camille Roche</b></div>")) == "Peux-tu relire le devis ?")
        // Un titre dans un message ordinaire, écrit en Markdown par exemple.
        #expect(Ask.asked(in: message(html: "<h1>Réunion de jeudi</h1><p>Tu viens ?</p>")).contains("Tu viens ?"))
        // Un groupe de discussion porte aussi un lien de désinscription.
        #expect(Ask.asked(in: message(html: "<p>Qui apporte les chaises ?</p>" + table + "<p>To unsubscribe from this group, send an email.</p>", bulk: true)) == "Qui apporte les chaises ?")
        // Une personne transmet la publicité : c'est sa question qui compte.
        let sent = "<div dir=\"ltr\">T’en penses quoi ?</div><div class=\"gmail_quote\"><div>---------- Forwarded message ---------</div>" + many + "<h1>Your new checkout</h1></div>"
        #expect(Ask.asked(in: message(html: sent, subject: "Fwd: checkout")) == "T’en penses quoi ?")
    }

    @Test func liensEtEmojis() {
        let body = text(message("Voir https://x.fr/a?b=1, ou www.y.fr."))
        #expect(body?.segments.compactMap(\.href) == ["https://x.fr/a?b=1", "https://www.y.fr"])
        #expect(text(message(html: "<a href=\"javascript:alert(1)\">clic</a>"))?.segments.first?.href == nil)
        #expect(text(message("🙌 ❤️"))?.emojiOnly == true)
        #expect(text(message("12"))?.emojiOnly == false)
        #expect(text(message("Super 🙌"))?.emojiOnly == false)
    }

    @Test func htmlBancalOuPiege() {
        #expect(text(message(html: "<p>Bonjour<p>salut &eacute; <o:p>x</o:p><script>alert(1)</script><b>gras"))?.plain == "Bonjour\n\nsalut é xgras")
        #expect(text(message(html: String(repeating: "<div>", count: 5000) + "fond")) != nil)
        #expect(text(message(html: "<ul><li>un<li>deux</ul>"))?.plain == "• un\n• deux")
    }
}
