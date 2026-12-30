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
        #expect(Set(fresh.summaries.keys) == before)
        #expect(fresh.replyText(key).isEmpty && fresh.quickPhrases == phrases)
        #expect(fresh.preferences.undoSeconds == 5 && fresh.preferences.gathersInbox)
        await session.receiveExample()
        #expect(fresh.summaries[first.id]?.messages.first?.subject == "Mise en ligne")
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
