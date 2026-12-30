import Foundation
import Testing
@testable import PliKit

@MainActor @Suite struct PresentationTests {
    @Test func restartRestoresTheExamplesAndDropsPresenterEdits() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let session = Session.forPresentation(in: directory)
        defer {
            session.mailbox?.stop()
            try? FileManager.default.removeItem(at: directory)
        }
        session.preferences.gatherInbox(with: [])
        await session.start()
        let box = try #require(session.mailbox)
        #expect(!session.canConnect && session.isPresentation)
        #expect(box.isHome && box.me.demo && box.isConfirmed)
        #expect(box.todos.count == 3)
        await checkPriorities(box)
        let paper = try #require(box.bodies.values.first { $0.subject.hasPrefix("Trois refuges") })
        #expect(Reader.body(paper) == .rich)
        let cover = try #require(paper.embedded.first?.file)
        #expect(box.files[cover]?.isEmpty == false)
        #expect(box.bodies.values.allSatisfy { !$0.has("DRAFT") })
        let before = Set(box.summaries.keys)
        let phrases = box.quickPhrases
        let key = try #require(box.shown.first?.id)
        box.setView("INBOX")
        let news = try #require(box.shown.first { $0.threads.contains { $0.id == paper.threadId } })
        box.open(news.key)
        #expect(box.displayTimeline.contains { $0.meta.subject.hasPrefix("Une ville") })
        #expect(box.displayTimeline.contains { $0.id == paper.id })
        box.close()
        box.setReplyText("Je te réponds demain.", key)
        box.quickPhrases = ["Essai de présentation"]
        box.preferences.undoSeconds = 12
        #expect(!box.replyText(key).isEmpty)
        #expect(box.quickPhrases != phrases)
        for _ in 0..<3 { await session.receiveExample() }
        let added = box.summaries.filter { !before.contains($0.key) }.values
        #expect(added.count == 3)
        #expect(added.allSatisfy { $0.isUnread && $0.inInbox })
        let first = try #require(added.first { $0.messages.first?.subject == "Mise en ligne" })
        let row = try #require(box.shown.first { $0.threads.contains(first) })
        #expect(row.threads.count > 1)
        let folder = directory.appending(path: "Files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let preview = folder.appending(path: "Exemple.txt")
        try Data("Essai".utf8).write(to: preview)
        await session.restartPresentation()
        #expect(!FileManager.default.fileExists(atPath: preview.path))
        let fresh = try #require(session.mailbox)
        #expect(box.isClosed && fresh !== box)
        #expect(fresh.isHome && fresh.me.demo && fresh.isConfirmed)
        #expect(fresh.todos.count == 3)
        await checkPriorities(fresh)
        let restored = try #require(fresh.bodies.values.first { $0.attachments.count == 3 })
        #expect(restored.attachments.allSatisfy { fresh.files[$0]?.isEmpty == false })
        #expect(Set(fresh.summaries.keys) == before)
        #expect(fresh.replyText(key).isEmpty && fresh.quickPhrases == phrases)
        #expect(fresh.preferences.undoSeconds == 5 && fresh.preferences.gathersInbox)
        await session.receiveExample()
        #expect(fresh.summaries[first.id]?.messages.first?.subject == "Mise en ligne")
    }

    private func checkPriorities(_ box: Mailbox) async {
        #expect(!box.hasMore)
        box.lookHome(true)
        await box.homeTask?.value
        while let reading = box.askTask { await reading.value }
        #expect(box.home.isReady)
        #expect(box.home.answers.first?.conversation.title == "Karim Benali")
        #expect(box.home.chases.contains { $0.conversation.title == "Cabinet Verdier" })
        box.lookHome(false)
    }

    @Test func extraExamplesAreLocalAndOnlyInThePresentation() async throws {
        let basic = Seed.load()
        let full = Seed.load(presentation: true)
        #expect(full.threads.starts(with: basic.threads, by: { $0.subject == $1.subject }))
        #expect(full.threads.count >= basic.threads.count + 15)
        #expect(full.drafts.count > basic.drafts.count)
        let extra = full.threads.dropFirst(basic.threads.count).flatMap(\.messages)
        #expect(extra.allSatisfy { mail in
            let people = [mail.from].compactMap { $0 } + (mail.to ?? []) + (mail.cc ?? [])
            return people.allSatisfy { $0.email.hasSuffix(".example") }
        })
        #expect(extra.filter { ($0.files?.count ?? 0) > 1 }.count >= 5)
        let ordinary = await DemoServer().examples()
        let examples = await DemoServer(presentation: true).examples()
        #expect(examples.messages.count == ordinary.messages.count + extra.count)
        let originalIDs = ordinary.messages.map(\.id)
        #expect(examples.messages.map(\.id).starts(with: originalIDs))
        let files = examples.messages.flatMap(\.attachments)
        #expect(files.allSatisfy { examples.files[$0.id]?.isEmpty == false })
        let posters = try #require(examples.messages.first { $0.attachments.count == 3 })
        let contents = posters.attachments.compactMap { examples.files[$0.id] }
        #expect(contents.allSatisfy { $0.starts(with: Data("%PDF".utf8)) })
        #expect(Set(contents).count == 3)
    }

    @Test func anOrdinarySessionIgnoresPresentationCommands() async {
        let session = Session(client: nil, defaults: MemoryDefaults(), faces: Faces(root: URL.temporaryDirectory.appending(path: UUID().uuidString)))
        await session.start()
        await session.receiveExample()
        await session.restartPresentation()
        #expect(!session.isPresentation && session.mailbox == nil)
        if case .welcome = session.phase {} else { Issue.record("La démo a remplacé l’accueil de Pli.") }
    }
}
