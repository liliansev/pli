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

    /// Vingt réponses l'une dans l'autre, puis une citation à part : seul le nouveau texte reste, tout l'historique est gardé.
    @Test func citationsEmboitees() {
        let nested = (1...20).reduce("Début") { inner, n in "<div>Réponse \(n)</div><div class=\"gmail_quote\"><blockquote class=\"gmail_quote\">\(inner)</blockquote></div>" }
        let body = text(message(html: "<div>Vu, merci.</div><div class=\"gmail_quote\">\(nested)</div><blockquote type=\"cite\">Autre passage</blockquote>"))
        #expect(body?.plain == "Vu, merci." && body?.hasMore == true && body?.forwarded == false)
        let kept = HTMLNode.parse("<div class=\"q\">un<div class=\"q\">deux</div></div><p><span class=\"q\">trois</span></p>").outermost { $0.attributes["class"] == "q" }
        #expect(kept.map(\.textContent) == ["undeux", "trois"])
    }

    @Test func citationEnTexteBrut() {
        let body = text(message("Bien reçu.\n\nLe lun. 1 déc. 2025 à 10:00, Léa <lea@x.fr>\na écrit :\n> Ancien\n> texte"))
        #expect(body?.plain == "Bien reçu." && body?.hasMore == true)
        #expect(text(message("Bonjour\n-- \nLéa Marchand"))?.plain == "Bonjour")
    }
    /// Répondre sous ce qu'on cite, ou entre ses lignes : la bulle n'est pas vide pour autant.
    @Test func reponseSousLaCitation() {
        let head = "Le lun. 1 déc. 2025 à 10:00, Léa <lea@x.fr>\na écrit :\n"
        let under = message(head + "> Tu viens ?\n>\n> Léa\n\nOui, à midi.\n\n-- \nPaul"), body = text(under)
        #expect(body?.plain == "Oui, à midi." && body?.hasMore == true && Reader.signature(under).map(\.text).joined() == "Paul")
        #expect(Reader.letter(under)?.history.flatMap(\.segments).map(\.text).joined().contains("midi") == false)
        #expect(Reader.told(under, before: []) == "Oui, à midi.")
        let mixed = message(head + "> Tu viens ?\nOui.\n> Avec qui ?\nAna.")
        #expect(text(mixed)?.plain == "Oui.\nAna." && Reader.told(mixed, before: []).components(separatedBy: "Ana.").count == 2)
        // Rien d'écrit, ou un transfert : rien n'est inventé.
        #expect(text(message(head + "> Tu viens ?"))?.plain.isEmpty != false)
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
        #expect(lettre?.history.first?.when == "lundi 1er décembre 2025 à 15:04")
        #expect(lettre?.history.first?.segments.first?.text == "Hello")
    }

    @Test func transfert() {
        let body = text(message("Pour info\n\n---------- Message transféré ----------\nDe : Léa\nTexte"))
        #expect(body?.plain == "Pour info" && body?.forwarded == true)
        // L'iPhone annonce lui-même ce qu'il transfère : le bouton le dit déjà.
        let head = "De: Léa <lea@x.fr>\nDate: 1 décembre 2025\nÀ: Camille\nObjet: Devis"
        let html = "<div>Regarde ça</div><div><br></div><div dir=\"ltr\">Envoyé de mon iPhone</div><div dir=\"ltr\"><br>Début du message transféré :<br><br></div><blockquote type=\"cite\"><div dir=\"ltr\"><b>De:</b> Léa<br><b>Date:</b> 1 décembre 2025<br><b>À:</b> Camille<br><b>Objet:</b> Devis<br><br></div></blockquote><div>\(head)</div>"
        for one in [message("Regarde ça\n\nEnvoyé de mon iPhone\n\nDébut du message transféré :\n\n> \(head.replacingOccurrences(of: "\n", with: "\n> "))", subject: "Tr: Devis"), message(html: html, subject: "Tr: Devis")] {
            #expect(text(one)?.plain.contains("Début du message") == false && text(one)?.plain.contains("iPhone") == false && text(one)?.plain.hasPrefix("Regarde ça") == true && text(one)?.forwarded == true)
        }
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

    /// Ma question, recopiée sous une réponse, n'est pas une demande qu'on me fait. Même si la signature est pleine de logos.
    @Test func maPropreQuestionNeRevientPas() {
        let mine = "Bonjour Paul, je passe commande ce soir au magasin. Il reste la peinture : dites-moi combien de pots il vous faut. Bien à vous, Camille"
        let logos = String(repeating: "<img src=\"https://x.fr/a.png\">", count: 5), new = "<p>Deux pots suffiront.</p><p>Paul</p>"
        let outlook = "<div><p><b>De :</b> Camille &lt;c@x.fr&gt;<br><b>Envoyé :</b> lundi 08:40<br><b>À :</b> Paul<br><b>Objet :</b> Re: Peinture</p></div><p>\(mine)</p>"
        let gmail = "<div class=\"gmail_quote\"><div>Le lun. 28 déc. 2026 à 08:40, Camille a écrit :</div><blockquote>\(mine)</blockquote></div>"
        for quote in [outlook, gmail] {
            for text in ["", "Deux pots suffiront.\n\nPaul\n\nDe : Camille\nEnvoyé : lundi 08:40\nObjet : Re: Peinture\n\n\(mine)"] {
                let answer = message(text, html: new + logos + quote, subject: "RE: Peinture")
                #expect(Reader.parse(answer) == .rich && Reader.plain(answer).lines.filter { !$0.isEmpty } == ["Deux pots suffiront.", "Paul"] && Ask.asked(in: answer) == "")
            }
        }
        // Sa question à elle reste.
        #expect(Ask.asked(in: message(html: "<p>Deux pots, ça vous va ?</p>" + logos + outlook, subject: "RE: Peinture")) == "Deux pots, ça vous va ?")
        // Une newsletter garde son texte entier, traits compris.
        let news = "Bonjour\n____________________________\nLa suite"
        #expect(Reader.plain(message(news, html: logos + "<p>Bonjour</p>", bulk: true)) == news)
    }

    /// La bulle d'une réponse mise en page ne redit pas mon message. En grand, l'e-mail est entier.
    @Test func laBulleNeMeRecopiePas() {
        let logos = String(repeating: "<img alt=\"A &amp; B\" src=\"https://x.fr/a.png?u=1&amp;v=2\">", count: 5)
        let head = "<html><head><style>p.a > b{color:red}</style><link rel=stylesheet href=\"https://x.fr/a.css\"></head><body bgcolor=\"#eeeeee\"><style>td{margin:0}</style>"
        let new = "<p class=\"a\">Deux pots, 2 &lt; 3 &amp; &eacute;t&eacute;.</p>" + logos
        let outlook = "<div><hr></div><p>&nbsp;</p><div id=\"x_divRplyFwdMsg\"><b>De :</b> Camille</div><div>Ma question ?</div></body></html>"
        let gmail = "<br><div class=\"gmail_quote\"><div>Le lun. 28 déc. 2026 à 08:40, Camille a écrit :</div><blockquote>Ma question ?</blockquote></div></body></html>"
        for quote in [outlook, gmail] {
            let answer = message(html: head + new + quote, subject: "RE: Peinture"), own = Reader.page(answer, images: true, own: true)
            #expect(Reader.parse(answer) == .rich && !own.html.contains("Ma question") && !own.html.contains("<hr") && own.hasRemote)
            for kept in ["p.a > b{color:red}", "td{margin:0}", "a.css", "bgcolor=\"#eeeeee\"", "class=\"a\"", "2 &lt; 3 &amp; été", "a.png?u=1&amp;v=2", "alt=\"A &amp; B\""] { #expect(own.html.components(separatedBy: kept).count == (kept.hasPrefix("a.png") || kept.hasPrefix("alt") ? 6 : 2), "\(kept)") }
            #expect(Reader.page(answer, images: true).html.contains("Ma question"))
        }
        // Rien de cité, un message transmis, une newsletter, rien d'autre que la copie, ou des réponses glissées dedans : tout reste.
        let sent = "<p>Pour info.</p>" + logos + "<div class=\"gmail_quote\">---------- Forwarded message ---------<br>Ma question ?</div>"
        let apple = "<p>Pour info.</p>" + logos + "<blockquote type=\"cite\">Début du message réexpédié :<br>Ma question ?</blockquote>"
        for (n, (html, subject, bulk)) in [(head + new, "RE: Peinture", false), (head + new + outlook, "TR: Peinture", false), (sent, "Fwd: Peinture", false), (apple, "Peinture", false), (head + new + gmail, "RE: Peinture", true),
                                           (head + gmail, "RE: Peinture", false), (head + "<p>Mes réponses en rouge ci-dessous.</p>" + new + gmail, "RE: Peinture", false)].enumerated() {
            let whole = message(html: "<!-- \(n) -->" + html, subject: subject, bulk: bulk)
            #expect(Reader.page(whole, images: true, own: true).html == Reader.page(whole, images: true).html, "\(n)")
            #expect([0, 5].contains(n) || Reader.plain(whole).contains("Ma question"), "\(n)")
        }
        // La copie est une page entière, ou l'en-tête parle à Outlook en commentaire : rien ne se dédouble, rien ne se perd.
        for html in ["<p>Deux pots suffiront.</p>" + logos + "<div class=\"gmail_quote\"><html><body><p>Ma question ?</p></body></html></div>",
                     "<html><head><!--[if mso]><style>p{color:lime}</style><body><![endif]--><style><!-- p{color:navy} --></style></head><body><p>Deux pots suffiront.</p>\(logos)\(gmail)"] {
            let page = Reader.page(message(html: html, subject: "RE: Peinture"), images: true, own: true).html
            #expect(page.components(separatedBy: "Deux pots suffiront").count == 2 && !page.contains("Ma question") && !page.contains("lime") && page.contains("navy") == html.contains("navy"))
        }
    }

    /// Recopié sans rien pour le dire : le début de mon message suffit à le reconnaître.
    @Test func copieSansMarque() {
        let mine = "Bonjour Paul, je passe commande ce soir au magasin. Il reste la peinture : dites-moi combien de pots il vous faut."
        for head in ["", "\n________________\nDe : Camille <c@x.fr>\nDate : lundi 08:40\nÀ : Paul\nObjet : Peinture\n\n", "\n\nLe lun. 28 déc. 2026 à 08:40,\nCamille <c@x.fr> a écrit :\n\n", "\n-----Message d'origine-----\n"] {
            let copied = mine.replacingOccurrences(of: "je passe", with: "je\n> passe")
            #expect(Reader.own("Deux pots suffiront.\nPaul\n\(head)\(copied)", before: ["Autre chose, bien plus tôt dans cet échange", mine]) == "Deux pots suffiront.\nPaul", "\(head)")
        }
        // Rien avant : ce n'est pas une copie. Un message trop court peut se redire.
        #expect(Reader.own(mine, before: [mine]) == mine)
        #expect(Reader.own("Oui. Merci beaucoup ! À jeudi ?", before: ["Merci beaucoup !"]) == "Oui. Merci beaucoup ! À jeudi ?")
    }

    @Test func liensEtEmojis() {
        let body = text(message("Voir https://x.fr/a?b=1, ou www.y.fr."))
        #expect(body?.segments.compactMap(\.href) == ["https://x.fr/a?b=1", "https://www.y.fr"])
        #expect(text(message("Vu (sur https://x.fr/Paris_(Texas)), et (https://y.fr)."))?.segments.compactMap(\.href) == ["https://x.fr/Paris_(Texas)", "https://y.fr"])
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
