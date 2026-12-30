import Foundation
import Testing
@testable import PliKit

private let pro = "bonjour@atelier-roche.example"

/// D'où part ce qu'on écrit, quand on a plusieurs adresses.
@Suite struct SenderRules {
    private let mine: Set<String> = ["moi@x.fr", "pro@x.fr"]
    private func mail(from: String, to: [String], cc: [String] = []) -> MessageMeta {
        MessageMeta(id: "m", threadId: "t", labelIds: mine.contains(from) ? ["SENT"] : [], date: .now, from: Address(email: from), to: to.map { Address(email: $0) }, cc: cc.map { Address(email: $0) }, subject: "", snippet: "", bulk: false)
    }

    @Test func fromTheAddressThatReceived() {
        #expect(Replying.sender(mail(from: "lea@y.fr", to: ["pro@x.fr"]), mine: mine) == "pro@x.fr")
        #expect(Replying.sender(mail(from: "lea@y.fr", to: ["paul@y.fr"], cc: ["pro@x.fr", "moi@x.fr"]), mine: mine) == "pro@x.fr")
        #expect(Replying.sender(mail(from: "lea@y.fr", to: ["moi@x.fr", "pro@x.fr"]), mine: mine) == "moi@x.fr")
        // Je relance : le message repart d'où il était parti.
        #expect(Replying.sender(mail(from: "pro@x.fr", to: ["lea@y.fr"]), mine: mine) == "pro@x.fr")
        // Une liste, ou une copie cachée : rien ne dit à laquelle on a écrit.
        #expect(Replying.sender(mail(from: "lea@y.fr", to: ["liste@y.fr"]), mine: mine) == nil)
    }

    /// Le dernier e-mail du sujet n'est pas toujours celui qui dit où l'on m'a écrit.
    @Test func theRestOfTheTopicTells() {
        let asked = mail(from: "lea@y.fr", to: ["pro@x.fr"]), older = mail(from: "lea@y.fr", to: ["moi@x.fr"]), list = mail(from: "lea@y.fr", to: ["liste@y.fr"])
        let answered = mail(from: "moi@x.fr", to: ["lea@y.fr"])
        // J'avais répondu de la mauvaise adresse : je relance depuis celle qui a reçu, la plus récente.
        #expect(Replying.sender(answered, in: [older, asked, answered], mine: mine) == "pro@x.fr")
        #expect(Replying.sender(list, in: [asked, list], mine: mine) == "pro@x.fr")
        // Rien reçu qui le dise : celle d'où j'ai écrit.
        #expect(Replying.sender(list, in: [answered, list], mine: mine) == "moi@x.fr")
        #expect(Replying.sender(answered, in: [answered], mine: mine) == "moi@x.fr")
    }

    @Test func unknownAddressFallsBack() {
        let list = [SendAs(sendAsEmail: "moi@x.fr", isPrimary: true), SendAs(sendAsEmail: "Pro@x.fr", isDefault: true), SendAs(sendAsEmail: "asso@x.fr")]
        #expect(list.sending(from: "asso@x.fr")?.sendAsEmail == "asso@x.fr" && list.sending(from: "pro@x.fr")?.sendAsEmail == "Pro@x.fr")
        #expect(list.sending(from: nil)?.sendAsEmail == "Pro@x.fr" && list.sending(from: "partie@x.fr")?.sendAsEmail == "Pro@x.fr")
        #expect([list[0]].sending(from: nil)?.sendAsEmail == "moi@x.fr" && [SendAs]().sending(from: "moi@x.fr") == nil)
    }

    /// Un envoi gardé par une version d'avant n'avait pas d'adresse.
    @Test func olderOutgoingStillReads() throws {
        let old = try JSONSerialization.data(withJSONObject: ["to": [], "cc": [], "bcc": [], "subject": "S", "text": "T", "quote": false, "signature": true])
        #expect(try JSONDecoder().decode(Outgoing.self, from: old).from == nil)
    }
}

@MainActor @Suite struct SenderTests {
    @Test func replyLeavesFromTheRightAddress() async throws {
        let (box, _) = try await mailbox { server, _ in
            await server.put("se1", "se", from: zoe, to: pro, days: 1, ["INBOX"])
        }
        box.open(Z)
        try await wait("la discussion") { box.timeline.last?.message != nil }
        #expect(box.sender(Z) == pro && box.notable(box.sender(Z)) == pro)
        box.setReplyText("Bien reçu", Z)
        await box.sendReply(Z)
        let sent = try #require(box.outbox.first)
        #expect(sent.input.from == pro)
        box.sendNow(sent.id)
        try await wait("l’envoi") { box.outbox.isEmpty }
        #expect(try await box.api.thread("se", priority: .action).first { $0.has("SENT") }?.from.email == pro)
    }

    /// Le choix pour les nouveaux messages ne change pas d'où l'on répond.
    @Test func replyToTheMainAddressLeavesFromIt() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("sf1", "sf", from: zoe, to: me, days: 1, ["INBOX"])
        }
        box.writesFrom = pro
        box.open(Z)
        try await wait("la discussion") { box.timeline.last?.message != nil }
        #expect(box.sender(Z) == box.me.email && box.notable(box.sender(Z)) == nil)
        // Un nouveau sujet pour la même personne n'est pas une réponse.
        var reply = box.reply(Z)
        (reply.topic, reply.subject) = (.new, "Autre chose")
        box.setReply(reply, Z)
        #expect(box.sender(Z) == pro)
        box.setReplyText("Au fait", Z)
        await box.sendReply(Z)
        #expect(box.outbox.first?.input.from == pro && box.outbox.count == 1)
    }

    /// Un nouveau message ou un transfert part de l'adresse choisie dans les réglages.
    @Test func newMessagesFollowTheChoice() async throws {
        let (box, _) = try await mailbox { _, _ in }
        #expect(box.writesFrom == box.me.email && box.chosenSender == nil)
        #expect(box.composers[box.compose(to: [Address(email: zoe)])]?.from == nil)
        box.writesFrom = pro
        let id = box.compose(to: [Address(email: zoe)], subject: "Zinnias", text: "Voici"), model = try #require(box.composers[id])
        #expect(model.from == pro)
        #expect(await model.send())
        box.sendNow(try #require(box.outbox.first).id)
        try await wait("l’envoi") { box.outbox.isEmpty }
        let sent = try #require(try await box.api.threads(q: "to:\(zoe) subject:Zinnias", priority: .reading).threads.first)
        #expect(try await box.api.thread(sent.id, priority: .action).first { $0.has("SENT") }?.from.email == pro)
        // Sans choix, c'est l'adresse par défaut de Gmail : une autre que la principale s'annonce aussi.
        #expect(box.notable(nil) == nil)
        box.preferences.senders = [:]
        box.me.usual = pro
        #expect(box.writesFrom == pro && box.notable(box.chosenSender) == pro)
        box.me.usual = box.me.email
        // Retirée de Gmail depuis, elle ne compte plus.
        box.writesFrom = "partie@atelier-roche.example"
        #expect(box.writesFrom == box.me.email && box.chosenSender == nil)
        // La déconnexion l'oublie.
        box.writesFrom = pro
        box.preferences.forgetTexts(box.me.email)
        #expect(box.chosenSender == nil)
    }

    @Test func draftKeepsItsAddress() async throws {
        let (box, _) = try await mailbox { _, _ in }
        var out = Outgoing()
        (out.to, out.subject, out.text, out.from) = ([Address(email: zoe)], "Devis", "Voici", pro)
        let id = try await box.api.saveDraft(out, files: [], id: nil)
        let draft = try await box.api.draft(id)
        #expect(draft.message.from.email == pro && ComposeModel(box, draft: draft).from == pro)
        out.from = nil
        let usual = try await box.api.draft(try await box.api.saveDraft(out, files: [], id: nil))
        box.writesFrom = pro
        #expect(usual.message.from.email == box.me.email && ComposeModel(box, draft: usual).from == box.me.email)
    }

    /// Dans la fenêtre d'écriture, l'adresse se change pour ce message, et pour lui seul.
    @Test func anotherAddressForThisMessageOnly() async throws {
        let (box, _) = try await mailbox { _, _ in }
        let id = box.compose(to: [Address(email: zoe)], subject: "Zinnias", text: ""), model = try #require(box.composers[id])
        #expect(model.sender == box.me.email && model.from == nil)
        // Choisir une adresse n'est pas encore écrire : refermé, il ne laisse pas de brouillon.
        model.sender = pro
        #expect(model.from == pro && model.isUnchanged && model.setAside() == nil && box.unsaved.isEmpty)
        #expect(box.writesFrom == box.me.email && box.composers[box.compose(to: [])]?.sender == box.me.email)

        box.writesFrom = pro
        let other = try #require(box.composers[box.compose(to: [Address(email: zoe)], subject: "Tulipes", text: "Voici")])
        #expect(other.sender == pro)
        await other.loadSignature()
        let before = other.signature
        other.sender = box.me.email
        await other.loadSignature()
        #expect(other.signature != before)
        #expect(await other.send())
        box.sendNow(try #require(box.outbox.first).id)
        try await wait("l’envoi") { box.outbox.isEmpty }
        let sent = try #require(try await box.api.threads(q: "to:\(zoe) subject:Tulipes", priority: .reading).threads.first)
        #expect(try await box.api.thread(sent.id, priority: .action).first { $0.has("SENT") }?.from.email == box.me.email)
        #expect(box.writesFrom == pro)
    }
    /// Changer l'adresse d'un brouillon le change : il s'enregistre avec elle.
    @Test func draftTakesItsNewAddress() async throws {
        let (box, _) = try await mailbox { _, _ in }
        var out = Outgoing()
        (out.to, out.subject, out.text) = ([Address(email: zoe)], "Devis", "Voici")
        let id = try await box.api.saveDraft(out, files: [], id: nil), model = ComposeModel(box, draft: try await box.api.draft(id))
        model.sender = box.me.email
        #expect(model.isUnchanged)
        model.sender = pro
        #expect(!model.isUnchanged && !model.isSaved)
        await model.close()
        #expect(try await box.api.draft(try #require(model.draftId)).message.from.email == pro)
    }
    /// Un brouillon sans signature n'en gagne une que si son adresse d'avant n'en avait pas.
    @Test func signatureFollowsTheAddress() async throws {
        let (box, _) = try await mailbox { _, _ in }
        var out = Outgoing()
        (out.to, out.subject, out.text, out.from) = ([Address(email: zoe)], "Devis", "Voici", pro)
        let bare = ComposeModel(box, draft: try await box.api.draft(try await box.api.saveDraft(out, files: [], id: nil)))
        await bare.loadSignature()
        #expect(bare.signature.isEmpty)
        bare.sender = box.me.email
        await bare.loadSignature()
        #expect(!bare.signature.isEmpty)
        // Celui-ci s'en passe exprès.
        out.from = nil
        let plain = ComposeModel(box, draft: try await box.api.draft(try await box.api.saveDraft(out, files: [], id: nil)))
        await plain.loadSignature()
        plain.sender = pro
        await plain.loadSignature()
        plain.sender = box.me.email
        await plain.loadSignature()
        #expect(plain.signature.isEmpty)
    }
    /// Répondre dans une fenêtre part aussi de l'adresse qui a reçu, pas de celle par défaut.
    @Test func replyInItsWindow() async throws {
        let (box, _) = try await mailbox { _, _ in }
        box.writesFrom = box.me.email
        #expect(box.composers[box.compose(to: [Address(email: zoe)], from: pro, subject: "Re: Devis")]?.sender == pro)
    }

    @Test func reactionAndUnsubscribeFollow() async throws {
        let (box, _) = try await mailbox { server, _ in
            await server.put("si1", "si", from: zoe, to: pro, days: 1, ["INBOX"])
        }
        box.open(Z)
        try await wait("la discussion") { box.timeline.last?.message != nil }
        box.react(try #require(box.timeline.last?.message), "👍")
        #expect(box.outbox.first?.input.from == pro)
        #expect(await box.unsubscribe(mailto: "mailto:stop@liste.example?subject=stop", from: pro))
        let left = try #require(try await box.api.threads(q: "to:stop@liste.example", priority: .reading).threads.first)
        #expect(try await box.api.thread(left.id, priority: .action).first { $0.has("SENT") }?.from.email == pro)
        try await Task.sleep(for: .milliseconds(150))
        #expect(try await box.api.thread(left.id, priority: .action).allSatisfy { !$0.has("INBOX") })
    }

    /// L'Accueil répond au dernier message du sujet, pas forcément à la question affichée.
    @Test func homeFollowsTheLastMessage() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("sj1", "sj", from: zoe, to: pro, days: 2, ["INBOX"])
            await server.put("sj2", "sj", from: zoe, to: me, days: 1, ["INBOX"])
        }
        try await quiet(box)
        #expect(box.sender(of: box.summaries["sj"]) == box.me.email && box.sender(of: ThreadSummary?.none) == nil)
    }

    /// Gmail refuse qu'une app change la signature d'une adresse secondaire : l'écran ne le propose pas.
    @Test func onlyTheMainSignatureIsEditable() async throws {
        let (box, _) = try await mailbox { _, _ in }
        let drafts = try await box.settings().sendAs.map(SignatureDraft.init)
        #expect(drafts.map(\.canEdit) == [true, false])
        await #expect(throws: GmailError.self) { try await box.saveSignature(pro, "Bonjour") }
        #expect(await box.plainSignature(from: nil).hasPrefix("Camille Roche"))
        #expect(await box.plainSignature(from: pro).isEmpty)
        try await box.saveSignature(box.me.email, "Camille")
        #expect(await box.plainSignature(from: nil) == "Camille")
    }

    /// Couper le blocage, ou croire un expéditeur, ne vaut ni pour un indésirable ni pour qui écrit sous mon adresse.
    @Test func doubtfulImagesWait() async throws {
        let me = "camille@atelier-roche.example"
        let (box, _) = try await mailbox { server, _ in
            await server.put("bon", "tbon", from: "zoe@x.example", to: me, days: 1, ["INBOX"])
            await server.put("spam", "tspam", from: "zoe@x.example", to: me, days: 1, ["SPAM"])
            await server.put("faux", "tfaux", from: me, to: me, days: 1, ["INBOX", "UNREAD"])
        }
        let read = Dictionary(uniqueKeysWithValues: try await box.api.messages(["bon", "spam", "faux"], priority: .action).map { ($0.id, $0) })
        func loads() -> [Bool] { ["bon", "spam", "faux"].map { box.loadsImages(of: read[$0]!) } }
        #expect(loads() == [false, false, false])
        box.trustImages("zoe@x.example")
        #expect(loads() == [true, false, false])
        box.preferences.blockImages = false
        #expect(loads() == [true, false, false])
    }
}
