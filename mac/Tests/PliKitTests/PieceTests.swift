import Foundation
import Testing
@testable import PliKit

private func file(_ name: String, _ size: Int, cid: String? = nil, inline: Bool? = nil, mime: String = "image/png", message: String = "m") -> PliKit.Attachment {
    PliKit.Attachment(id: name, messageId: message, name: name, mime: mime, size: size, cid: cid, inline: inline ?? (cid != nil))
}
private func letter(id: String = UUID().uuidString, _ html: String, _ files: [PliKit.Attachment], thread: String = "t", from: String = zoe, subject: String = "Re: Bonjour", days: Double = 1, bulk: Bool = false) -> Message {
    let meta = MessageMeta(id: id, threadId: thread, labelIds: ["INBOX"], date: Date(timeIntervalSinceNow: -days * 86_400), from: Address(email: from), to: [], cc: [], subject: subject, snippet: "", bulk: bulk)
    var message = Message(meta: meta, bcc: [], replyTo: [], rfcId: "", inReplyTo: "", references: "", text: "", html: html, attachments: files)
    for i in message.attachments.indices { message.attachments[i].messageId = id }
    return message
}
private func roles(_ html: String, _ files: [PliKit.Attachment], subject: String = "Re: Bonjour", bulk: Bool = false) -> [Piece.Role] { Reader.roles(letter(html, files, subject: subject, bulk: bulk)) }

@Suite struct PlacingTests {
    @Test func sameNameAndSizeInOneMessage() throws {
        func message(_ prefix: String) -> Message {
            let parts = ["1", "2"].map {
                RawPart(mimeType: "application/pdf", filename: "plan.pdf", body: RawBody(size: 120, attachmentId: prefix + $0))
            }
            return Parse.message(RawMessage(id: "double", threadId: "t", payload: RawPart(parts: parts)))
        }
        let first = message("a")
        let keys = first.attachments.map(\.stableKey)
        #expect(Set(keys).count == 2)
        #expect(message("b").attachments.map(\.stableKey) == keys)
        #expect(OpenedFiles.standard.url(first.attachments[0]) != OpenedFiles.standard.url(first.attachments[1]))
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(first)) as? [String: Any])
        var files = try #require(json["attachments"] as? [[String: Any]])
        for i in files.indices { files[i]["occurrence"] = nil }
        json["attachments"] = files
        let restored = try JSONDecoder().decode(Message.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(restored.attachments.map(\.stableKey) == keys)
    }

    /// L'e-mail écrit l'identifiant à sa façon, et « image1 » n'est pas « image10 ».
    @Test func everySpelling() {
        let html = #"<img src="cid:logo%40x.fr"><img src='CID:Logo@X.fr'><img src="cid:image10"><img src="cid:image1"><td background=cid:image1><div style="background:url(cid:image1)">cid:autre</div>"#
        let out = Reader.placing([("logo@x.fr", "L"), ("image1", "un"), ("image10", "dix")], in: html)
        #expect(out == #"<img src="L"><img src='L'><img src="dix"><img src="un"><td background=un><div style="background:url(un)">cid:autre</div>"#)
        #expect(Reader.placing([("logo@x.fr", "L")], in: "<p>é 🙂</p>") == "<p>é 🙂</p>")
    }
}

/// Un logo de signature n'est ni une photo ni une pièce jointe ; tout le reste se montre.
@Suite struct PieceRoleTests {
    private let logo = file("logo.png", 48_000, cid: "logo")

    @Test func quotedAndDeclaredSignatures() {
        // Le cas qui a tout déclenché : ma réponse recopie la signature de l'autre.
        #expect(roles("<div>Oui, sans souci</div><div class=\"gmail_quote\"><div>Le lun. 3 mars, Zoé a écrit :</div><blockquote>Bonjour<br><img src=\"cid:logo\"></blockquote></div>", [logo]) == [.quoted])
        #expect(roles("<div>Bonjour</div><div class=\"gmail_signature\">Zoé<br><img src=\"cid:logo\" width=\"900\"></div>", [logo]) == [.decor])
        // L'identifiant change de casse ou s'écrit avec des codes d'un logiciel à l'autre.
        #expect(roles("<p>Vu</p><p>Cordialement,</p><p><img width=140 height=140 src=\"CID:Image001.png%4001DB\"></p>", [file("image001.png", 30_000, cid: "image001.png@01DB", inline: false)]) == [.decor])
        // Outlook ne balise pas l'historique.
        #expect(roles("<div><p>Bien reçu</p></div><div id=\"divRplyFwdMsg\"><b>De :</b> Zoé</div><div><img src=\"cid:logo\"></div>", [logo]) == [.quoted])
    }

    @Test func afterGoodbye() {
        for end in ["Cordialement,", "Bien cordialement", "Cdlt", "Belle journée !", "Bonne journée à vous,", "Best regards,", "Bien à toi", "--"] {
            #expect(roles("<p>Voici le point.</p><p>\(end)</p><p>Zoé</p><img src=\"cid:logo\">", [logo]) == [.decor], "\(end)")
        }
        // Une vraie photo posée après la formule reste une photo.
        #expect(roles("<p>Bonne journée</p><img src=\"cid:p\">", [file("IMG_2031.jpeg", 900_000, cid: "p", mime: "image/jpeg")]) == [.photo])
        #expect(roles("<p>Cordialement</p><img src=\"cid:p\" width=\"640\">", [file("plan.png", 90_000, cid: "p")]) == [.photo])
        #expect(roles("<p>Cordialement</p><img src=\"cid:p\">", [file("plan.png", 400_000, cid: "p")]) == [.photo])
        // « Bonne journée » au milieu d'une phrase n'annonce rien.
        #expect(roles("<p>Quelle bonne journée au lac, regarde ce que ça donne vu d'en haut</p><img src=\"cid:p\">", [file("lac.png", 90_000, cid: "p")]) == [.photo])
    }

    @Test func picturesInTheText() {
        #expect(roles("<p>Le bouton est ici :</p><img src=\"cid:p\" width=120 height=40><p>Cordialement</p>", [file("image001.png", 9_000, cid: "p")]) == [.photo])
        #expect(roles("<div>Regarde</div><img src=\"cid:ii_abc\" width=\"160\" height=\"90\">", [file("image.png", 8_000, cid: "ii_abc")]) == [.photo])
        #expect(roles("<div>Et la terrasse :</div><img src=\"cid:p\"><div>Envoyé de mon iPhone</div>", [file("image0.jpeg", 700_000, cid: "p", mime: "image/jpeg")]) == [.photo])
        // « 100% » n'est pas une largeur de 100 points : la photo serait rangée avec les logos.
        #expect(roles("<p>Le club :</p><img src=\"cid:p\" width=\"560\" style=\"display:block;width:100%\">", [file("club.jpg", 90_000, cid: "p")]) == [.photo])
        #expect(roles("<p>Le club :</p><img src=\"cid:p\" style=\"width: 99.5 %;height:auto\">", [file("club.jpg", 90_000, cid: "p")]) == [.photo])
        // Sans formule de fin, un petit carré ou un lien vers un site trahit le logo.
        #expect(roles("<p>Vu</p><p>Zoé</p><img src=\"cid:logo\" width=96 height=96>", [logo]) == [.decor])
        #expect(roles("<p>Vu</p><p>Zoé</p><a href=\"https://exemple.example\"><img src=\"cid:logo\"></a>", [logo]) == [.decor])
        #expect(roles("<p>Vu</p><img style=\"width:1.4in;height:1.4in\" src=\"cid:logo\">", [logo]) == [.decor])
        #expect(roles("<p>Vu</p><img src=\"cid:p\">", [file("trait.png", 900, cid: "p")]) == [.decor])
    }

    @Test func forwardedMessagesKeepTheirPictures() {
        let html = "<div>Pour info</div><div class=\"gmail_quote\">---------- Forwarded message ---------<br>De : Zoé<br><br>Voici la façade :<br><img src=\"cid:p\"><br>Cordialement,<br>Zoé<br><img src=\"cid:logo\"></div>"
        #expect(roles(html, [file("facade.jpg", 300_000, cid: "p", mime: "image/jpeg"), logo], subject: "Fwd: Travaux") == [.photo, .decor])
        // Dans une suite de messages transmis, la fin de l'un n'est pas celle du suivant.
        let chain = "<div class=\"gmail_quote\">---------- Forwarded message ---------<br>De : Zoé<br>Cordialement<br><img src=\"cid:logo\"><div>De : Jean</div><div>Voici</div><img src=\"cid:p\"></div>"
        #expect(roles(chain, [logo, file("vue.png", 60_000, cid: "p")], subject: "Fwd: Travaux") == [.decor, .photo])
    }

    @Test func attachedOnPurpose() {
        // Au moindre doute, on montre.
        #expect(roles("<p>Vu</p>", [file("RIB.png", 1_200), file("logo.png", 80_000), file("facture.pdf", 900, mime: "application/pdf"), file("plan.svg", 2_000, mime: "image/svg+xml")]) == [.joined, .joined, .joined, .joined])
        #expect(roles("<p>Vu</p>", [file("image001.png", 20_000), file("Outlook-abc12.png", 9_000), file("facebook.png", 2_000), file("ATT00001.htm", 200, mime: "text/html"), file("smime.p7s", 4_000, mime: "application/pkcs7-signature")]) == [.decor, .decor, .decor, .decor, .decor])
        // Un document glissé dans le texte n'est affiché nulle part ailleurs.
        #expect(roles("<p>Vu</p><img src=\"cid:d\">", [file("devis.pdf", 90_000, cid: "d", mime: "application/pdf"), file("p.png", 90_000, cid: "x", inline: false)]) == [.joined, .joined])
        #expect(roles("<table><tr><td><img src=\"cid:p\"></td></tr></table>", [file("banniere.png", 90_000, cid: "p"), file("billet.pdf", 90_000, mime: "application/pdf")], bulk: true) == [.layout, .joined])
    }

    @Test func aTrappedEmailDoesNotFreeze() {
        let clock = ContinuousClock()
        let html = String(repeating: "<div><p>bonne journée ", count: 20_000) + "<img src=\"cid:p\">"
        let spent = clock.measure { _ = roles(html, [file("p.png", 90_000, cid: "p")]) }
        #expect(spent < .seconds(4))
        _ = roles(String(repeating: "très ", count: 60_000) + "<img src=\"cid:p\">", [file("p.png", 90_000, cid: "p")])
    }
}

/// Ce que toute la discussion apprend sur une image.
@Suite struct PieceSortTests {
    private func pieces(_ messages: [Message]) -> [Piece] { messages.flatMap { Reader.pieces($0) } }
    private func names(_ list: [Piece]) -> [String] { list.map { "\($0.thread):\($0.file.name)" } }
    private let plain = "<p>Voici</p><img src=\"cid:p\">"

    @Test func theSamePictureInTwoTopicsIsASignature() {
        let banner = file("image.png", 90_000, cid: "p")
        let all = pieces([letter(plain, [banner], thread: "a"), letter(plain, [banner], thread: "b"), letter(plain, [file("vue.png", 80_000, cid: "p")], thread: "b")])
        let (shown, aside) = Pieces.sort(all, marks: [:])
        #expect(names(shown) == ["b:vue.png"] && names(aside) == ["a:image.png", "b:image.png"])
        // Une photo d'appareil envoyée deux fois reste une photo, et une pièce jointe aussi.
        let shot = pieces([letter(plain, [file("IMG_12.jpeg", 90_000, cid: "p")], thread: "a"), letter(plain, [file("IMG_12.jpeg", 90_000, cid: "p")], thread: "b"),
                           letter("<p>Voici</p>", [file("affiche.png", 90_001)], thread: "a"), letter("<p>Voici</p>", [file("affiche.png", 90_001)], thread: "b")])
        #expect(Pieces.sort(shot, marks: [:]).shown.count == 4)
    }

    @Test func aPictureCopiedInTheSameTopicShowsOnce() {
        let picture = file("vue.png", 90_000, cid: "p")
        let all = pieces([letter(id: "2", plain, [picture], days: 1), letter(id: "1", plain, [picture], days: 3)])
        let (shown, aside) = Pieces.sort(all, marks: [:])
        #expect(shown.map(\.file.messageId) == ["1"] && aside.isEmpty)
        // Citée ensuite, l'originale reste à sa place.
        let cited = pieces([letter(id: "1", plain, [picture], days: 3), letter(id: "3", "<p>Super</p><div class=\"gmail_quote\"><img src=\"cid:p\"></div>", [picture], from: "moi@exemple.example")])
        #expect(Pieces.sort(cited, marks: [:]).shown.map(\.file.messageId) == ["1"])
    }

    @Test func theLogoIsKnownElsewhere() {
        let logo = file("image.png", 90_000, cid: "p")
        let all = pieces([letter("<p>Vu</p><p>Cordialement</p><img src=\"cid:p\">", [logo], thread: "a"), letter(plain, [logo], thread: "b")])
        #expect(Pieces.sort(all, marks: [:]).shown.isEmpty)
    }

    @Test func thePersonDecides() {
        let all = pieces([letter(plain, [file("vue.png", 90_000, cid: "p")], thread: "a"), letter("<p>Vu</p><p>Cordialement</p><img src=\"cid:p\">", [file("sceau.png", 70_000, cid: "p")], thread: "b"),
                          letter("<p>Vu</p>", [file("tarifs.pdf", 90_000, mime: "application/pdf")], thread: "c")])
        let (shown, aside) = Pieces.sort(all, marks: ["image/png/90000": true, "image/png/70000": false, "application/pdf/90000": true])
        #expect(names(shown) == ["b:sceau.png", "c:tarifs.pdf"] && names(aside) == ["a:vue.png"])
    }
}

private extension Library {
    func sortedMessages() -> [String] { rows("SELECT message FROM pieces") { Self.name($0) } }
}
private extension DemoServer {
    /// Un message mis en page, avec ses fichiers.
    func post(_ id: String, _ thread: String, from: String, to: String, days: Double, _ html: String, _ files: [PliKit.Attachment], _ labels: [String] = ["INBOX"]) {
        let head = [("From", from), ("To", to), ("Subject", "S-\(thread)"), ("Message-ID", "<\(id)@t>")].map { RawHeader(name: $0.0, value: $0.1) }
        let parts = [RawPart(mimeType: "text/html", body: RawBody(size: html.utf8.count, data: Data(html.utf8).base64url))] + files.map { file in
            RawPart(mimeType: file.mime, filename: file.name, headers: file.cid.map { [RawHeader(name: "Content-ID", value: "<\($0)>"), RawHeader(name: "Content-Disposition", value: "inline")] } ?? [], body: RawBody(size: file.size, attachmentId: "x"))
        }
        messages.append(RawMessage(id: id, threadId: thread, labelIds: labels, snippet: "", internalDate: String(Int((Date().timeIntervalSince1970 - days * 86_400) * 1000)), payload: RawPart(mimeType: "multipart/mixed", headers: head, parts: parts)))
        touch(thread)
    }
}

/// Les pièces jointes d'une discussion, de Gmail jusqu'au volet.
@Suite(.serialized) @MainActor struct PieceBoxTests {
    private let logo = file("image.png", 48_000, cid: "logo"), pdf = file("devis.pdf", 90_000, mime: "application/pdf")
    private let signed = "<p>Voici</p><p>Cordialement,</p><p>Zoé</p><img src=\"cid:logo\">"
    private func names(_ list: [Piece]) -> [String] { list.map { "\($0.thread):\($0.file.name)" } }
    private func opened(_ box: Mailbox) async throws {
        try await quiet(box)
        box.open(Z)
        try await wait("ouverte") { !box.timeline.isEmpty && box.timeline.allSatisfy { $0.message != nil } && !box.isLoadingConversation }
        await box.settle()
    }

    @Test func theLogoLeavesTheBubble() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.post("a1", "un", from: "Zoé <\(zoe)>", to: me, days: 2, signed, [logo, pdf])
            // Ma réponse recopie sa signature.
            await server.post("a2", "un", from: me, to: zoe, days: 1, "<p>Merci</p><blockquote class=\"gmail_quote\">\(signed)</blockquote>", [logo], ["SENT"])
        }
        try await opened(box)
        let bubbles = box.timeline.compactMap(\.message).map { box.pieces(of: $0, inPlace: false) }
        #expect(bubbles.map { $0.all.map(\.name) } == [["devis.pdf"], []])
        #expect(names(box.pieces.shown) == ["un:devis.pdf"] && Set(names(box.pieces.aside)) == ["un:image.png"])
    }

    @Test func thePersonCorrectsAndUndoes() async throws {
        let (box, _) = try await mailbox { server, me in await server.post("a1", "un", from: "Zoé <\(zoe)>", to: me, days: 2, signed, [logo, pdf]) }
        try await opened(box)
        let message = try #require(box.timeline.first?.message), image = try #require(box.pieces.aside.first?.file)
        box.mark(image, asLogo: false)
        #expect(names(box.pieces.shown).sorted() == ["un:devis.pdf", "un:image.png"] && box.pieces.aside.isEmpty)
        #expect(box.pieces(of: message, inPlace: false).photos.map(\.name) == ["image.png"])
        box.undoLast()
        #expect(names(box.pieces.shown) == ["un:devis.pdf"] && box.pieces(of: message, inPlace: false).photos.isEmpty && box.preferences.pieceMarks.isEmpty)
    }

    /// Une invitation n'est pas une pièce jointe, sauf si on le demande.
    @Test func invitationsAreNotFiles() async throws {
        let invitation = file("invite.ics", 2_000, mime: "application/ics")
        let (box, _) = try await mailbox { server, me in
            await server.post("a1", "un", from: "Zoé <\(zoe)>", to: me, days: 3, "<p>Le dossier</p>", [pdf, invitation])
            await server.post("a2", "deux", from: "Zoé <\(zoe)>", to: me, days: 2, "", [file("rdv", 2_000, mime: "text/calendar; method=REQUEST")])
        }
        try await opened(box)
        #expect(names(box.pieces.shown) == ["un:devis.pdf"] && names(box.pieces.aside) == ["deux:rdv", "un:invite.ics"])
        let bubbles = box.timeline.compactMap(\.message)
        #expect(bubbles.map { box.pieces(of: $0, inPlace: false).all.map(\.name) } == [["devis.pdf"], []])
        #expect(bubbles.map(box.blank) == ["Invitation d’agenda", "Invitation d’agenda"])
        box.ignoreInvitations(false)
        #expect(names(box.pieces.shown).sorted() == ["deux:rdv", "un:devis.pdf", "un:invite.ics"] && box.pieces.aside.isEmpty)
        #expect(bubbles.map { box.pieces(of: $0, inPlace: false).count } == [2, 1] && box.blank(bubbles[1]) == "Message sans texte")
        box.ignoreInvitations(true)
        #expect(names(box.pieces.shown) == ["un:devis.pdf"])
        #expect(Preferences(MemoryDefaults()).ignoresInvitations)
    }

    /// Le filtre « Pièce jointe » suit le même réglage, sur ce Mac comme chez Gmail.
    @Test func theFilterSkipsInvitations() async throws {
        let invitation = file("invite.ics", 2_000, mime: "application/ics")
        let (box, _) = try await mailbox { server, me in
            await server.post("a1", "seule", from: "Zoé <\(zoe)>", to: me, days: 0.1, "<p>Rendez-vous</p>", [invitation])
            await server.post("b1", "deux", from: "Tom <tom@exemple.example>", to: me, days: 0.2, "<p>Rendez-vous et devis</p>", [invitation, pdf])
            await server.post("c1", "devis", from: "Ana <ana@exemple.example>", to: me, days: 0.3, "<p>Devis</p>", [pdf])
        }
        try await quiet(box)
        func threads() -> Set<String> { Set(box.shown.flatMap(\.threads).map(\.id)).intersection(["seule", "deux", "devis"]) }
        // Le trombone d'une ligne dit la même chose.
        func marked() -> Set<String> { Set(box.shown.filter(box.hasFiles).flatMap(\.threads).map(\.id)).intersection(["seule", "deux", "devis"]) }
        await box.lookFiles()
        #expect(marked() == ["deux", "devis"])
        box.ignoreInvitations(false)
        await box.lookFiles()
        #expect(marked() == ["seule", "deux", "devis"])
        box.ignoreInvitations(true)
        await box.lookFiles()
        #expect(marked() == ["deux", "devis"])
        box.filter(Criteria { $0.files = true })
        try await wait("filtre") { box.status == .ready && threads() == ["deux", "devis"] }
        box.ignoreInvitations(false)
        try await wait("tout") { box.status == .ready && threads() == ["seule", "deux", "devis"] }
        box.ignoreInvitations(true)
        try await wait("sans") { box.status == .ready && threads() == ["deux", "devis"] }
    }

    /// Le volet va chercher plus loin que la discussion affichée, et y mène.
    @Test func gmailTellsTheOlderOnes() async throws {
        let (box, _) = try await mailbox { server, me in
            for i in 0..<30 { await server.put("m\(i)", "s\(i)", from: "Zoé <\(zoe)>", to: me, days: Double(i + 1), i == 0 ? ["INBOX"] : [], file: i % 2 == 0) }
            await server.put("x1", "autre", from: "Tom <tom@exemple.example>", to: me, days: 3, ["INBOX"], file: true)
        }
        try await opened(box)
        let near = box.pieces.shown.count
        #expect(near < 15 && !box.pieces.isKnown)
        await box.readPieces()
        #expect(box.pieces.isKnown && box.pieces.hasMore && box.pieces.failure == nil && box.pieces.shown.count > near)
        // Aussitôt après, Gmail n'est pas redérangé.
        let round = box.pieces.round
        await box.readPieces()
        #expect(box.pieces.round == round)
        await box.readPieces(more: true)
        #expect(!box.pieces.hasMore)
        let threads = box.pieces.shown.map(\.thread)
        #expect(threads == (0..<15).map { "s\($0 * 2)" })
        #expect(!box.timeline.contains { $0.id == "m28" })
        let colour = box.hues[box.timeline.last!.meta.threadId]
        #expect(box.reach(message: "m28", in: "s28") == "m28" && box.timeline.contains { $0.id == "m28" })
        // Remonter ne repeint pas le sujet qu'on lisait.
        #expect(box.hues[box.timeline.last!.meta.threadId] == colour)
        #expect(box.subject(of: "s28") == "S-s28")
    }

    @Test func aFailureIsSaidAndRepaired() async throws {
        let transport = Flaky()
        await transport.demo.put("a1", "un", from: "Zoé <\(zoe)>", to: "camille@atelier-roche.example", days: 1, ["INBOX"], file: true)
        let box = try await open(transport)
        try await opened(box)
        transport.fails = .get
        await box.readPieces()
        #expect(box.pieces.failure != nil && !box.pieces.isReading && !box.pieces.isKnown && names(box.pieces.shown) == ["un:devis.pdf"])
        transport.fails = nil
        await box.readPieces()
        #expect(box.pieces.failure == nil && box.pieces.isKnown && !box.pieces.hasMore)
        // Une autre discussion ne garde rien de celle-ci.
        box.close()
        #expect(box.pieces.shown.isEmpty)
    }

    /// La suite échoue en plein défilement : « Réessayer » la reprend aussitôt.
    @Test func theNextPageCanBeRetried() async throws {
        let transport = Flaky()
        for i in 0..<30 { await transport.demo.put("m\(i)", "s\(i)", from: "Zoé <\(zoe)>", to: "camille@atelier-roche.example", days: Double(i + 1), i == 0 ? ["INBOX"] : [], file: true) }
        let box = try await open(transport)
        try await opened(box)
        await box.readPieces()
        let first = box.pieces.shown.count
        #expect(box.pieces.hasMore)
        transport.fails = .get
        await box.readPieces(more: true)
        #expect(box.pieces.failure != nil && box.pieces.hasMore && box.pieces.shown.count == first)
        transport.fails = nil
        await box.readPieces()
        #expect(box.pieces.failure == nil && box.pieces.shown.count > first)
    }

    @Test func thisMacRemembersAndForgets() async throws {
        let library = Library(url: nil)
        let message = letter(id: "a1", signed, [logo, pdf]), bare = letter(id: "a2", "<p>Rien</p>", [])
        await library.keep([message, bare])
        #expect(await library.pieces(["a1", "a2", "a3"]).mapValues { $0.map(\.role) } == ["a1": [.decor, .joined], "a2": []])
        // Gardé avant que Pli sache trier : relu à la demande.
        await library.write("DELETE FROM pieces", [[]])
        #expect(await library.pieces(["a1"])["a1"]?.map(\.file.name) == ["image.png", "devis.pdf"])
        #expect(await library.sortedMessages() == ["a1"])
        await library.remove(messages: ["a1"], mine: [])
        #expect(await library.pieces(["a1"]).isEmpty)
        #expect(await library.sortedMessages().isEmpty)
    }
}

@Suite struct LoneMarkTests {
    private func plain(_ html: String) -> String? { if case .text(let body) = Reader.body(letter(html, [])) { "\(body.plain)|\(body.hasMore)" } else { nil } }
    /// Sans son logo, une signature ne laisse pas deux tirets au bas de la bulle.
    @Test func dashesGoWithTheLogo() {
        #expect(plain("<div>Parfait, merci.<br><br>-- <br><img src=\"cid:logo\"></div>") == "Parfait, merci.|true")
        #expect(plain("<p>Parfait</p><p><b>--</b></p><p><img src=\"cid:logo\"></p>") == "Parfait|true")
        #expect(plain("<p>Parfait</p><p>--</p><p>Zoé</p>") == "Parfait\n--\nZoé|false" || plain("<p>Parfait</p><p>--</p><p>Zoé</p>") == "Parfait\n\n--\n\nZoé|false")
        #expect(plain("<p>Le code finit par --</p>") == "Le code finit par --|false")
        #expect(plain("<p>Le code finit par <b>--</b></p>") == "Le code finit par --|false")
    }
}
