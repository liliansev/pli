import Foundation
import Testing
@testable import PliKit

@MainActor @Suite struct ReplyHeadersTests {
    private func ready() async throws -> Mailbox {
        let (box, _) = try await mailbox { server, me in
            await server.put("ab1", "ab", from: zoe, to: me, days: 1, ["INBOX"], headers: ["Reply-To": "reponse@equipe.example"])
        }
        box.preferences.undoSeconds = 30
        box.open(Z)
        try await wait { box.replyHeaders(Z) != nil && box.timeline.last?.message != nil }
        box.setReplyText("Bien reçu", Z)
        return box
    }

    @Test func copiesAndUndo() async throws {
        let box = try await ready()
        var headers = try #require(box.replyHeaders(Z))
        #expect(headers.to == "reponse@equipe.example" && headers.subject == "Re: S-ab")
        #expect(box.reply(Z).headers == nil)
        headers.cc = "Aline <aline@equipe.example>"
        headers.bcc = "copie@equipe.example"
        headers.from = "bonjour@atelier-roche.example"
        var reply = box.reply(Z)
        reply.headers = headers
        reply.files = [LocalFile(name: "plan.txt", mime: "text/plain", data: Data("plan".utf8))]
        reply.follow = Date.now.addingTimeInterval(3600)
        box.setReply(reply, Z)
        await box.sendReply(Z)
        let sent = try #require(box.outbox.first)
        #expect(sent.input.replyToId == "ab1" && !sent.input.quote)
        #expect(sent.input.from == headers.from && sent.input.text == "Bien reçu")
        #expect(sent.input.to.map(\.email) == [headers.to])
        #expect(sent.input.cc.map(\.email) == ["aline@equipe.example"])
        #expect(sent.input.bcc.map(\.email) == [headers.bcc])
        #expect(box.recallToReply(sent.id))
        #expect(box.replyHeaders(Z) == headers && box.replyText(Z) == "Bien reçu")
        #expect(box.reply(Z).files.first?.name == "plan.txt" && box.reply(Z).follow == reply.follow)
    }

    @Test func invalidThenNewSubject() async throws {
        let box = try await ready()
        var reply = box.reply(Z)
        reply.headers = box.replyHeaders(Z)
        for bad in ["nom@", "reponse@equipe.example"] {
            reply.headers?.cc = bad
            box.setReply(reply, Z)
            #expect(!box.canSend(Z))
            await box.sendReply(Z)
            #expect(box.outbox.isEmpty && box.replyText(Z) == "Bien reçu")
        }
        reply.headers?.cc = ""
        reply.headers?.subject = "Nouvelle date"
        box.setReply(reply, Z)
        #expect(box.topic(Z) == nil)
        await box.sendReply(Z)
        let sent = try #require(box.outbox.first)
        #expect(sent.input.subject == "Nouvelle date" && sent.input.replyToId == nil && !sent.input.quote)
        #expect(sent.input.to.map(\.email) == ["reponse@equipe.example"])
    }

    @Test func savedWithPrivateReply() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        let key = try #require(box.shown.first { $0.kind == .group }).key
        box.open(key)
        try await wait { box.timeline.last?.message != nil && !box.isLoadingConversation }
        var reply = box.reply(key)
        (reply.target, reply.toAll) = (box.timeline.last?.message, false)
        box.setReply(reply, key)
        var fields = try #require(box.replyHeaders(key))
        #expect(fields.cc.isEmpty)
        fields.bcc = "adresse-en-cours@"
        reply.headers = fields
        box.setReply(reply, key)
        await box.saved()
        let next = await relaunch(box, transport, place)
        #expect(next.reply(key).headers == fields)
        var changed = next.reply(key)
        changed.target = nil
        next.setReply(changed, key)
        #expect(next.reply(key).headers == nil)
    }
}
