import Foundation
import Testing
@testable import PliKit

private func demo(answer: Double = 60) -> GmailAPI { GmailAPI(transport: DemoServer(latency: 0, answerAfter: answer), pace: Pace(unlimited: true)) }
private let lea = Address(name: "Léa Marchand", email: "lea.marchand@courriel.example")

@Suite struct GmailTests {
    @Test func inbox() async throws {
        let api = demo()
        let me = try await api.me()
        #expect(me.email == "camille@atelier-roche.example" && me.name == "Camille Roche" && me.demo)
        let list = try await api.threads(label: "INBOX", priority: .reading)
        #expect(list.threads.count == 13 && list.next == nil)
        let summaries = try await api.summaries(list.threads.map(\.id), priority: .reading)
        #expect(summaries.map(\.id) == list.threads.map(\.id))
        #expect(summaries.map(\.historyId) == list.threads.map(\.historyId))
        let canoe = try #require(summaries.first { $0.messages[0].subject == "Week-end canoë" })
        #expect(canoe.messages.count == 7 && canoe.messages[0].from == lea)
        let messages = try await api.messages(canoe.messages.map(\.id), priority: .action)
        #expect(messages[4].reaction == "❤️" && messages[5].attachments.map(\.name) == ["lac-matin.jpg", "bivouac.jpg"])
        #expect(try await api.attachment(messages[5].attachments[0]).count == 73208)
        #expect(try await api.summaries(["inconnu"], priority: .reading).isEmpty)
    }

    @Test func pages() async throws {
        let api = demo()
        let first = try await api.threads(label: "INBOX", max: 5, priority: .reading)
        let second = try await api.threads(label: "INBOX", page: first.next, max: 5, priority: .reading)
        #expect(first.threads.count == 5 && second.threads.count == 5 && Set(first.threads).isDisjoint(with: second.threads))
    }

    @Test(arguments: [
        ("canoe", 1), ("from:karim is:unread", 1), ("has:attachment", 9), ("in:spam", 1), ("{from:sofia from:hugo}", 2),
        ("\"salle Prisme\"", 1), ("-in:inbox label:clients", 3), ("introuvable", 0), ("larger:5M", 0), ("newer_than:1d is:unread -from:lea", 5),
    ]) func search(query: String, count: Int) async throws {
        #expect(try await demo().threads(q: query, priority: .reading).threads.count == count)
    }

    @Test func send() async throws {
        let api = demo(answer: 0.05)
        let start = try await api.me().historyId
        let question = try #require(try await api.threads(q: "subject:canoe", priority: .reading).threads.first)
        let origin = try #require(try await api.thread(question.id, priority: .action).last)
        var out = Outgoing()
        (out.to, out.text, out.replyToId, out.quote, out.signature) = ([lea], "Ça marche ! À vendredi 🙌", origin.id, true, true)
        let photo = LocalFile(name: "été à la plage.jpg", mime: "image/jpeg", data: Data((0..<9000).map { UInt8($0 % 256) }))
        let sent = try await api.send(out, files: [photo])
        #expect(sent.threadId == question.id)
        let message = try #require(try await api.messages([sent.id], priority: .action).first)
        #expect(message.subject == "Re: Week-end canoë" && message.to == [lea] && message.from.name == "Camille Roche")
        #expect(message.inReplyTo == origin.rfcId && message.references.contains(origin.rfcId))
        #expect(message.text.hasPrefix("Ça marche ! À vendredi 🙌\n\n-- \nCamille Roche") && message.text.contains("> Par contre il va faire froid"))
        #expect(message.html.contains("gmail_quote") && message.html.contains("gmail_signature"))
        #expect(message.attachments.map(\.name) == [photo.name])
        #expect(try await api.attachment(message.attachments[0]) == photo.data)
        try await Task.sleep(for: .milliseconds(400))
        #expect(try await api.sync(since: start).changed == [question.id])
        let answer = try #require(try await api.thread(question.id, priority: .action).last)
        #expect(answer.from == lea && answer.text == "Bien reçu, merci\u{a0}!" && answer.has("UNREAD"))
    }

    @Test func reactionAndForward() async throws {
        let api = demo()
        let thread = try #require(try await api.threads(q: "subject:reglisse", priority: .reading).threads.first)
        let first = try #require(try await api.thread(thread.id, priority: .action).first)
        var reaction = Outgoing()
        (reaction.to, reaction.reaction, reaction.replyToId) = ([first.from], "😂", first.id)
        let reacted = try await api.messages([try await api.send(reaction, files: []).id], priority: .action)[0]
        #expect(reacted.reaction == "😂" && reacted.text == "Camille Roche a réagi avec 😂" && reacted.inReplyTo == first.rfcId)
        var forward = Outgoing()
        (forward.to, forward.subject, forward.text, forward.forwardId) = ([lea], "Fwd: Réglisse", "Regarde", first.id)
        let forwarded = try await api.messages([try await api.send(forward, files: []).id], priority: .action)[0]
        #expect(forwarded.attachments.map(\.name) == ["reglisse.jpg"] && forwarded.text.contains("Message transféré") && forwarded.threadId != thread.id)
        await #expect(throws: GmailError.self) { _ = try await api.send(Outgoing(), files: []) }
    }

    /// L'image d'un e-mail qu'on cite repart avec la réponse : sans elle, la citation montrerait un cadre vide.
    @Test func quotedPicturesFollow() async throws {
        let api = demo(), logo = LocalFile(name: "logo.png", mime: "image/png", data: Data([1, 2, 3]))
        let carried = [Compose.Carried(file: logo, cid: "logo@x")]
        var first = Outgoing()
        (first.to, first.subject, first.below) = ([lea], "Plan", "<div>Voir <img src=\"cid:logo@x\"></div>")
        struct Sent: Decodable { var id: String }
        let envelope = Compose.build(first, files: [LocalFile(name: "plan.pdf", mime: "application/pdf", data: Data([4]))], sender: nil, fallbackName: "", origin: nil, forward: nil, carried: carried)
        let sent = try JSONDecoder().decode(Sent.self, from: try await api.transport.send(GmailRequest(.post, "messages", "send").with(envelope)))
        let origin = try await api.messages([sent.id], priority: .action)[0]
        #expect(origin.attachments.map(\.name).sorted() == ["logo.png", "plan.pdf"])
        var answer = Outgoing()
        (answer.to, answer.text, answer.replyToId, answer.quote) = ([lea], "Merci", origin.id, true)
        let back = try await api.messages([try await api.send(answer, files: []).id], priority: .action)[0]
        let picture = try #require(back.attachments.first)
        #expect(back.attachments.count == 1 && picture.isShown(in: back.html))
        #expect(try await api.attachment(picture) == logo.data)
    }

    /// Un e-mail reçu ne doit jamais pouvoir ajouter un destinataire caché à ma réponse.
    @Test func headersCannotBeInjected() {
        var out = Outgoing()
        (out.to, out.subject) = ([Address(name: "Eve\r\nBcc: x@y.fr", email: "eve@a.fr\r\nBcc: z@y.fr")], "Coucou\r\nBcc: w@y.fr")
        let envelope = Compose.build(out, files: [LocalFile(name: "a\"\r\nX: 1.txt", mime: "text/plain", data: Data())], sender: nil, fallbackName: "", origin: nil, forward: nil, carried: [])
        let lines = String(decoding: envelope.raw, as: UTF8.self).components(separatedBy: "\r\n")
        #expect(!lines.contains { $0.hasPrefix("Bcc") || $0.hasPrefix("X:") })
    }

    @Test func drafts() async throws {
        let api = demo()
        #expect(try await api.drafts(page: nil).drafts.map(\.message.subject) == ["Re: Devis identité visuelle"])
        var out = Outgoing()
        (out.to, out.bcc, out.subject, out.text) = ([lea], [Address(email: "secret@x.example")], "Idée", "À finir")
        let id = try await api.saveDraft(out, files: [], id: nil)
        out.text = "Fini"
        #expect(try await api.saveDraft(out, files: [], id: id) == id)
        let draft = try await api.draft(id)
        #expect(draft.message.text == "Fini" && draft.message.bcc.map(\.email) == ["secret@x.example"])
        #expect(try await api.labels().first { $0.id == "DRAFT" }?.total == 2)
        out.draftId = id
        _ = try await api.send(out, files: [])
        #expect(try await api.drafts(page: nil).drafts.count == 1)
        await #expect(throws: GmailError.self) { try await api.deleteDraft(id) }
    }

    @Test func organize() async throws {
        let api = demo()
        let id = try await api.threads(label: "INBOX", priority: .reading).threads[0].id
        let start = try await api.me().historyId
        try await api.modify(threads: [id], add: ["Label_5"], remove: ["INBOX"])
        #expect(try await api.threads(label: "INBOX", priority: .reading).threads.count == 12)
        #expect(try await api.sync(since: start).changed == [id])
        try await api.move(.trash, [id])
        #expect(try await api.threads(label: "TRASH", priority: .reading).threads.count == 2)
        try await api.move(.untrash, [id])
        try await api.destroy(try await api.thread(id, priority: .action).map(\.id))
        await #expect(throws: GmailError.self) { _ = try await api.thread(id, priority: .action) }
    }

    @Test func settings() async throws {
        let api = demo()
        let label = try await api.createLabel("Perso", LabelColor(textColor: "#ffffff", backgroundColor: "#4a86e8"))
        await #expect(throws: GmailError.self) { _ = try await api.createLabel("perso", nil) }
        try await api.updateLabel(label.id, "Privé", nil)
        #expect(try await api.labels().contains { $0.name == "Privé" && $0.color != nil })
        try await api.deleteLabel(label.id)
        _ = try await api.createFilter(FilterCriteria(from: "x@y.fr"), FilterAction(removeLabelIds: ["INBOX"]))
        try await api.saveSignature("camille@atelier-roche.example", "Camille")
        var away = Vacation()
        (away.enableAutoReply, away.responseSubject, away.responseBodyPlainText) = (true, "Absente", "De retour lundi")
        try await api.saveVacation(away)
        let settings = try await api.settings()
        #expect(settings.vacation == away && settings.filters.count == 2 && settings.sendAs[0].signature == "Camille")
        try await api.deleteFilter(settings.filters[1].id)
        #expect(try await api.settings().filters.count == 1)
    }

    @Test func paceWaitsOnlyWhenNeeded() async {
        let pace = Pace(unlimited: false)
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(await pace.delay(4000, .background, now: now) == 0)
        await pace.spend(4000, now: now)
        #expect(await pace.delay(100, .background, now: now.addingTimeInterval(10)) == 50)
        #expect(await pace.delay(1000, .reading, now: now.addingTimeInterval(10)) == 0)
        #expect(await pace.delay(100, .background, now: now.addingTimeInterval(61)) == 0)
        await pace.coolDown(0, now: now.addingTimeInterval(61))
        #expect(await pace.delay(1, .action, now: now.addingTimeInterval(61)) == 5)
    }

    @Test func urls() throws {
        struct None: TokenSource { func accessToken(renew: Bool) async throws -> String { "" } }
        let google = GoogleTransport(tokens: None())
        let search = try google.urlRequest(GmailRequest(.get, "threads", query: [("q", "from:a+b@x.fr & é"), ("pageToken", nil)]))
        #expect(search.url?.absoluteString == "https://gmail.googleapis.com/gmail/v1/users/me/threads?q=from%3Aa%2Bb%40x.fr%20%26%20%C3%A9")
        let alias = try google.urlRequest(GmailRequest(.patch, "settings", "sendAs", "a/b@x.fr"))
        #expect(alias.url?.absoluteString.hasSuffix("/settings/sendAs/a%2Fb%40x.fr") == true)
        let big = try google.urlRequest(GmailRequest(.post, "messages", "send").with(.init(raw: Data(count: 4_000_000), threadId: "t", kind: .message)))
        #expect(big.url?.absoluteString == "https://gmail.googleapis.com/upload/gmail/v1/users/me/messages/send?uploadType=multipart")
    }
}
