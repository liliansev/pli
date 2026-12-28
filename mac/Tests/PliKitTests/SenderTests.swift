import Foundation
import Testing
@testable import PliKit

private let pro = "bonjour@atelier-roche.example"

/// D'où part ce qu'on écrit, quand on a plusieurs adresses.
@Suite struct SenderRules {
    private let mine: Set<String> = ["moi@x.fr", "pro@x.fr"]
    private func mail(from: String, to: [String], cc: [String] = []) -> MessageMeta {
        MessageMeta(id: "m", threadId: "t", labelIds: [], date: .now, from: Address(email: from), to: to.map { Address(email: $0) }, cc: cc.map { Address(email: $0) }, subject: "", snippet: "", bulk: false)
    }

    @Test func fromTheAddressTheyWroteTo() {
        #expect(Replying.sender(mail(from: "lea@y.fr", to: ["pro@x.fr"]), mine: mine) == "pro@x.fr")
        #expect(Replying.sender(mail(from: "lea@y.fr", to: ["paul@y.fr"], cc: ["pro@x.fr", "moi@x.fr"]), mine: mine) == "pro@x.fr")
        #expect(Replying.sender(mail(from: "lea@y.fr", to: ["moi@x.fr", "pro@x.fr"]), mine: mine) == "moi@x.fr")
        // Je relance : le message repart d'où il était parti.
        #expect(Replying.sender(mail(from: "pro@x.fr", to: ["lea@y.fr"]), mine: mine) == "pro@x.fr")
        // Une liste, ou une copie cachée : rien ne dit à laquelle on a écrit.
        #expect(Replying.sender(mail(from: "lea@y.fr", to: ["liste@y.fr"]), mine: mine) == nil)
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
        #expect(box.sender(Z) == nil && !box.preferences.keepsAddress)
        box.preferences.keepsAddress = true
        #expect(box.sender(Z) == pro)
        box.setReplyText("Bien reçu", Z)
        await box.sendReply(Z)
        let sent = try #require(box.outbox.first)
        #expect(sent.input.from == pro)
        box.sendNow(sent.id)
        try await wait("l’envoi") { box.outbox.isEmpty }
        #expect(try await box.api.thread("se", priority: .action).first { $0.has("SENT") }?.from.email == pro)
    }

    @Test func replyToTheMainAddressLeavesFromIt() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("sf1", "sf", from: zoe, to: me, days: 1, ["INBOX"])
        }
        box.preferences.keepsAddress = true
        box.open(Z)
        try await wait("la discussion") { box.timeline.last?.message != nil }
        #expect(box.sender(Z) == box.me.email)
    }

    /// Sans le choisir, rien ne change : tout part de l'adresse principale.
    @Test func offByDefault() async throws {
        let (box, _) = try await mailbox { server, _ in
            await server.put("sg1", "sg", from: zoe, to: pro, days: 1, ["INBOX"])
        }
        box.open(Z)
        try await wait("la discussion") { box.timeline.last?.message != nil }
        box.setReplyText("Bien reçu", Z)
        await box.sendReply(Z)
        #expect(box.outbox.first?.input.from == nil && box.outbox.count == 1)
    }

    @Test func draftKeepsItsAddress() async throws {
        let (box, _) = try await mailbox { _, _ in }
        var out = Outgoing()
        (out.to, out.subject, out.text, out.from) = ([Address(email: zoe)], "Devis", "Voici", pro)
        let id = try await box.api.saveDraft(out, files: [], id: nil)
        let draft = try await box.api.draft(id)
        #expect(draft.message.from.email == pro)
        // Rouvert, il ne garde cette adresse que si on l'a choisi.
        #expect(box.sender(of: draft.message.meta) == nil)
        box.preferences.keepsAddress = true
        #expect(box.sender(of: draft.message.meta) == pro)
        out.from = nil
        let usual = try await box.api.saveDraft(out, files: [], id: nil)
        #expect(try await box.api.draft(usual).message.from.email == box.me.email)
    }

    /// Un e-mail attendait, le choix s'éteint : il part de l'adresse principale.
    @Test func switchedOffBeforeItLeaves() async throws {
        let (box, _) = try await mailbox { server, _ in
            await server.put("sh1", "sh", from: zoe, to: pro, days: 1, ["INBOX"])
        }
        box.preferences.keepsAddress = true
        box.open(Z)
        try await wait("la discussion") { box.timeline.last?.message != nil }
        box.setReplyText("Bien reçu", Z)
        await box.sendReply(Z)
        let sent = try #require(box.outbox.first)
        #expect(sent.input.from == pro)
        box.preferences.keepsAddress = false
        box.sendNow(sent.id)
        try await wait("l’envoi") { box.outbox.isEmpty }
        #expect(try await box.api.thread("sh", priority: .action).first { $0.has("SENT") }?.from.email == box.me.email)
    }

    @Test func reactionAndUnsubscribeFollow() async throws {
        let (box, _) = try await mailbox { server, _ in
            await server.put("si1", "si", from: zoe, to: pro, days: 1, ["INBOX"])
        }
        box.preferences.keepsAddress = true
        box.open(Z)
        try await wait("la discussion") { box.timeline.last?.message != nil }
        box.react(try #require(box.timeline.last?.message), "👍")
        #expect(box.outbox.first?.input.from == pro)
        #expect(await box.unsubscribe(mailto: "mailto:stop@liste.example?subject=stop", from: pro))
        let left = try #require(try await box.api.threads(q: "to:stop@liste.example", priority: .reading).threads.first)
        #expect(try await box.api.thread(left.id, priority: .action).first { $0.has("SENT") }?.from.email == pro)
    }

    /// L'Accueil répond au dernier message du sujet, pas forcément à la question affichée.
    @Test func homeFollowsTheLastMessage() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("sj1", "sj", from: zoe, to: pro, days: 2, ["INBOX"])
            await server.put("sj2", "sj", from: zoe, to: me, days: 1, ["INBOX"])
        }
        box.preferences.keepsAddress = true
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
}
