import Foundation
import Testing
@testable import PliKit

private func letter(_ html: String, from: Address = Address(name: "Paul", email: "paul@client.example"), labels: [String] = ["INBOX"], replyTo: [Address] = []) -> Message {
    let meta = MessageMeta(id: UUID().uuidString, threadId: "t", labelIds: labels, date: Date(), from: from, to: [Address(email: "camille@atelier-roche.example")], cc: [], subject: "Re: Test", snippet: "", bulk: false)
    return Message(meta: meta, replyTo: replyTo, html: html)
}

/// L'un après l'autre : ensemble, ils se ralentissent et la mesure ne dit plus rien.
@Suite(.serialized) struct SpeedTests {
    /// Écrits pour figer l'app : chacun prenait de deux à vingt secondes.
    private static let heavy = [
        "pixels": String(repeating: #"<img src="https://a.example/x" width="1" height="1"><td style="width:1px">"#, count: 8000), "ouvertes": String(repeating: "<img ", count: 20_000),
        "guillemets": String(repeating: #"<img src=""#, count: 20_000), "liste": "<ol>" + String(repeating: "<li>a", count: 20_000), "citations": String(repeating: "<blockquote type=cite>a</blockquote>", count: 20_000),
        "voisines": String(repeating: "<blockquote>a</blockquote>", count: 20_000), "annonce": "<p>Bonjour</p><div class=gmail_quote>&gt; On " + String(repeating: "1:11 ", count: 4000) + "</div>",
        "paragraphes": String(repeating: "<p>De: a</p>", count: 8000), "fonds": String(repeating: "url( ", count: 30_000), "pages": String(repeating: "<html><body>a</body></html>", count: 4000),
        "office": String(repeating: "<o:p", count: 40_000), "outlook": "<p id=divRplyFwdMsg>a</p>" + String(repeating: "<p>a</p>", count: 20_000), "claviers": "autofocus" + String(repeating: "<a '\"", count: 20_000), "parenthèses": "https://x.fr/" + String(repeating: "(", count: 40_000) + ")",
        "tailles": String(repeating: #"<div style="font-size:0">"#, count: 8000) + #"<b style="font-size:9px">a</b>"#,
    ]
    @Test(arguments: heavy) func staysQuick(_ name: String, _ html: String) {
        let message = letter(html)
        let start = ContinuousClock.now
        _ = Reader.page(message, images: false)
        _ = Reader.page(message, images: false, own: true)
        _ = Reader.plain(message) // Lit aussi le corps, comme la bulle.
        _ = Reader.letter(message)
        #expect(ContinuousClock.now - start < .seconds(2), "\(name)")
    }
    /// Copié pour une IA, le même e-mail ne fait pas attendre davantage.
    @Test(arguments: heavy) func tellsQuickly(_ name: String, _ html: String) {
        let message = letter(html), start = ContinuousClock.now
        _ = Reader.told(message, before: ["Bonjour Camille, il faut deux pots de peinture blanche pour jeudi matin"])
        #expect(ContinuousClock.now - start < .seconds(2), "\(name)")
    }
    @Test func copiesStayQuick() {
        let quote = "<div class=gmail_quote>b</div>", styled = String(repeating: "<style>a</style><br>", count: 20_000), open = String(repeating: "<!-- <style", count: 20_000)
        staysQuick("feuilles", "<p>a</p>" + styled + quote)
        staysQuick("commentaires", "<p>a</p>" + quote + open)
    }
    /// Une ligne sans fin, juste avant une copie.
    @Test func longLinesStayQuick() {
        let mine = "Je vous propose mardi matin, dites-moi", start = ContinuousClock.now
        for line in [String(repeating: "-", count: 20_000) + "x", String(repeating: " ", count: 20_000) + "x", String(repeating: "-- ", count: 8000) + "x"] {
            #expect(Reader.own("Oui.\n\(line)\n\(mine)", before: [mine]).hasSuffix("x"))
        }
        #expect(ContinuousClock.now - start < .seconds(1))
    }
}

/// Un e-mail piégé ne trompe pas, et ne prévient personne.
@Suite struct SafetyTests {
    @Test(arguments: [
        ("facture\u{202E}fdp.sh", "facturefdp.sh"), ("relevé\u{2066}\u{200F}.pdf", "relevé.pdf"), ("../../../evasion.sh", "-..-..-evasion.sh"), ("..", ""), (".bashrc", "bashrc"),
        ("a:b/c.txt", "a-b-c.txt"), ("facture.pdf" + String(repeating: " ", count: 90) + ".command", "facture.pdf .command"), ("ligne\nsuivante.txt", "lignesuivante.txt"),
        ("Été 👨‍👩‍👧 2026.jpg", "Été 👨‍👩‍👧 2026.jpg"), ("Devis n°12 (v2).pdf", "Devis n°12 (v2).pdf"),
    ]) func honestNames(_ name: String, _ expected: String) { #expect(Attachment.safe(name) == expected) }

    @Test func shortNames() {
        let long = Attachment.safe(String(repeating: "é", count: 400) + ".pdf")
        #expect(long.utf8.count <= 200 && long.hasSuffix("é.pdf"))
        #expect(Attachment.safe("a." + String(repeating: "x", count: 400)).utf8.count <= 200)
        #expect(Attachment(id: "1", messageId: "m", name: "..", mime: "application/pdf", size: 1, cid: nil, inline: false).title == "piece-jointe")
    }

    @Test(arguments: [
        #"<img src="https://t.example/o.gif" width="1" height="1">"#, #"<IMG WIDTH=1 HEIGHT=1 SRC=https://t.example/o.gif>"#,
        #"<img alt="" src='//t.example/o' style="height:1px !important;width:1px !important;border-width:0">"#, #"<img src="https://t.example/o" width="0" height="0"/>"#,
        #"<img style="width:1px;height:1px" width="600" height="400" srcset="https://t.example/o 1x" src="https://t.example/o">"#,
    ]) func silencesTrackers(_ tag: String) {
        let html = Reader.withoutTrackers("<p>avant</p>\(tag)<p>après</p>")
        #expect(!html.contains("t.example") && html.hasPrefix("<p>avant</p><") && html.hasSuffix("><p>après</p>"))
    }

    @Test(arguments: [
        #"<img src="https://a.example/logo.png" width="120" height="40">"#, #"<img src="https://a.example/filet.gif" width="1" height="20">"#, #"<img src="https://a.example/photo.jpg">"#,
        #"<img src="https://a.example/photo.jpg" style="max-width:1px;line-height:1px" width="600" height="300">"#, #"<img class="mobile" src="https://a.example/m.jpg" width="0" height="0">"#,
        #"<img src="cid:logo" width="1" height="1">"#, #"<p>width="1" height="1"</p>"#,
    ]) func keepsPictures(_ html: String) { #expect(Reader.withoutTrackers(html) == html) }

    /// Images bloquées, même une simple prise de contact avec un serveur est retirée ; et le bandeau se montre quelle que soit la façon d'appeler l'image.
    @Test func blockedMeansSilent() {
        let page = Reader.page(letter(#"<LINK rel=preconnect href="https://t.example"><p>Bonjour</p>"#), images: false)
        #expect(!page.html.lowercased().contains("<link") && !page.hasRemote)
        #expect(Reader.page(letter(#"<link rel=stylesheet href="https://t.example/a.css">"#), images: true).html.contains("<link"))
        for html in [#"<img src="https://t.example/a">"#, #"<img srcset='https://t.example/a 2x'>"#, #"<td background=https://t.example/a>"#, #"<div style="background:url(&quot;https://t.example/a&quot;)">"#, #"<video poster="//t.example/a">"#, #"<svg><image href="https://t.example/a"/></svg>"#] {
            #expect(Reader.page(letter(html), images: false).hasRemote, "\(html)")
        }
        #expect(!Reader.page(letter(#"<a href="https://t.example">lien</a><img src="cid:logo">"#), images: false).hasRemote)
        #expect(!Reader.page(letter(#"<input name=a autofocus><input/autofocus/><p>autofocus</p>"#), images: true).html.replacingOccurrences(of: "<p>autofocus</p>", with: "").contains("autofocus"))
    }

    /// Une apostrophe courbe ici, et tous les e-mails perdent leur mise en forme.
    @Test(arguments: [true, false]) func policyIsPlain(_ images: Bool) {
        let policy = Reader.policy(images: images)
        #expect(policy.utf8.allSatisfy { $0 < 128 } && policy.contains("style-src 'unsafe-inline'") && policy.hasPrefix("default-src 'none'; "))
        #expect(policy.contains("img-src data: https:") == images)
    }

    /// Le texte dit une adresse, le lien en ouvre une autre.
    @Test(arguments: [
        ("https://mabanque.fr", "https://pirate.example/x", "pirate.example"), ("www.mabanque.fr/connexion", "https://mabanque.fr.pirate.example", "mabanque.fr.pirate.example"),
        ("mabanque.fr", "https://xn--mabnque-fra.fr/", "xn--mabnque-fra.fr"), ("https://impots.gouv.fr", "https://faux.gouv.fr", "faux.gouv.fr"),
    ]) func linksThatLie(_ text: String, _ href: String, _ real: String) throws { #expect(LinkCheck.lie(text, try #require(URL(string: href)))?.real == real) }
    @Test(arguments: [
        ("https://mabanque.fr", "https://www.mabanque.fr/espace"), ("Voir ma facture", "https://pirate.example"), ("facture.pdf", "https://stockage.example/1"), ("suivi.mabanque.fr", "https://clients.mabanque.fr"),
        ("paul@client.example", "mailto:paul@client.example"), ("www.site.co.uk", "https://boutique.site.co.uk"),
    ]) func honestLinks(_ text: String, _ href: String) throws { #expect(LinkCheck.lie(text, try #require(URL(string: href))) == nil) }

    /// « Répondre à » désigne quelqu'un d'autre : on le montre. Une adresse que n'importe qui peut écrire ne fait pas de moi l'auteur.
    @Test func whoGetsTheAnswer() {
        let mine: Set = ["camille@atelier-roche.example"], me = Address(email: "camille@atelier-roche.example")
        let trap = letter("", replyTo: [Address(email: "paul@client-example.test")])
        #expect(Replying.detour(trap, mine: mine).map(\.email) == ["paul@client-example.test"])
        #expect(Replying.detour(letter(""), mine: mine).isEmpty && Replying.detour(letter("", replyTo: [Address(email: "paul@client.example")]), mine: mine).isEmpty)
        let forged = letter("", from: me, labels: ["INBOX", "UNREAD"], replyTo: [Address(email: "visiteur@client.example")])
        #expect(mine.usurped(forged.meta) && !mine.wrote(forged.meta))
        #expect(Replying.recipients(forged, mine: mine).to.map(\.email) == ["visiteur@client.example"])
        for labels in [["SENT"], ["SENT", "INBOX"], ["DRAFT"], []] { #expect(mine.wrote(letter("", from: me, labels: labels).meta), "\(labels)") }
    }

    /// Aucun champ ne prend le clavier, et le mot reste dans une phrase ou une adresse.
    @Test func keysStayWithPli() {
        let html = #"<p>Le mot autofocus ici</p><a href="https://x.fr/?a= autofocus =1">a</a><input title="1 > 0" AutoFocus ><input autofocus=""><input class='b'autofocus/>"#
        let page = Reader.page(letter(html), images: true).html
        #expect(page == #"<p>Le mot autofocus ici</p><a href="https://x.fr/?a= autofocus =1">a</a><input title="1 > 0" data-calme ><input data-calme=""><input class='b'data-calme/>"#, "\(page)")
    }
    @Test func programsDoNotOpen() {
        func file(_ name: String) -> PliKit.Attachment { PliKit.Attachment(id: "1", messageId: "m", name: name, mime: "", size: 1, cid: nil, inline: false) }
        #expect(file("a.command").isRisky && file("facture\u{202E}fdp.sh").isRisky && file("Lien.WEBLOC").isRisky && !file("facture.pdf").isRisky && !file("photo").isRisky)
    }

    /// Texte, pièce jointe, texte : Apple Mail envoie deux pages entières.
    @Test func mailAroundAFile() {
        let two = "<html><head><style>p{color:red}</style></head><body dir=auto><p>Début</p></body></html>\n<html><head></head><body><p>Fin</p></body></html>"
        guard case .text(let body) = Reader.parse(letter(two)) else { Issue.record("lu comme une mise en page"); return }
        #expect(body.plain == "Début\nFin" || body.plain == "Début\n\nFin")
        #expect(Reader.page(letter(two), images: true).html.contains("Début") && Reader.page(letter(two), images: true).html.contains("color:red"))
        var forward = Outgoing()
        (forward.to, forward.text) = ([Address(email: "a@b.fr")], "Regarde")
        let sent = Compose.build(forward, files: [], sender: nil, fallbackName: "", origin: nil, forward: letter(two), carried: [])
        let raw = String(decoding: sent.raw, as: UTF8.self)
        let html = raw.components(separatedBy: "text/html").last?.components(separatedBy: "\r\n\r\n").dropFirst().first.flatMap { Data(base64Encoded: $0.components(separatedBy: "\r\n--")[0], options: .ignoreUnknownCharacters) }.map { String(decoding: $0, as: UTF8.self) } ?? ""
        #expect(html.contains("Début") && html.contains("Fin") && !html.contains("</html>"))
        #expect(Reader.oneBody("<html><body>Seul</body></html>\n") == "<html><body>Seul</body></html>\n")
    }
}
