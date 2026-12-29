import Foundation
import Testing
@testable import PliKit

/// Bloque les lectures de contenu sans bloquer la liste ni les changements de discussion.
private actor DelayedMail: GmailTransport {
    let isDemo = true
    let fallbackName = "Camille"
    let demo = DemoServer(latency: 0)
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var holding = true
    private var offline = false
    private(set) var requests = [String]()

    func send(_ request: GmailRequest) async throws -> Data {
        if request.first("format") == "full", !request.path.contains("drafts"), let id = request.path.last {
            requests.append(id)
            if holding { await withCheckedContinuation { waiting.append($0) } }
            try Task.checkCancellation()
            if offline { throw GmailError.offline }
        }
        return try await demo.send(request)
    }

    func release(offline: Bool = false) {
        self.offline = offline
        holding = false
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func started() async throws {
        // Tous les essais partent ensemble : le fil principal peut se faire attendre.
        for _ in 0..<3_000 where requests.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!requests.isEmpty)
    }
}

@MainActor @Suite struct SwitchTests {
    private func ready(_ server: DelayedMail) async throws -> Mailbox {
        let api = GmailAPI(transport: server, pace: Pace(unlimited: true))
        let preferences = Preferences(UserDefaults(suiteName: "pli.tests.\(UUID().uuidString)")!)
        preferences.offline = .opened
        let box = Mailbox(me: try await api.me(), api: api, library: Library(url: nil), preferences: preferences)
        box.isActive = false
        await box.start()
        return box
    }

    @Test func localMessagesAppearEvenIfTheNewReplyIsBlocked() async throws {
        let server = DelayedMail()
        let box = try await ready(server)
        let row = try #require(box.shown.first { $0.key.hasPrefix("p:lea.") })
        let thread = try #require(row.threads.first { $0.messages.count > 1 })
        let meta = try #require(thread.messages.first)
        await box.library.keep([Message(meta: meta, text: "Déjà ici")])
        box.open(row.key)
        try await server.started()
        #expect(box.timeline.first { $0.id == meta.id }?.message?.text == "Déjà ici")
        #expect(box.timeline.contains { $0.message == nil })
        #expect(box.displayTimeline.map(\.id) == [meta.id])
        await server.release()
        try await wait { box.timeline.allSatisfy { $0.message != nil } }
        #expect(box.displayTimeline == box.timeline)
        #expect(box.timeline.first { $0.id == meta.id }?.message?.text == "Déjà ici")
        box.stop()
    }

    @Test func snippetOnlyAppearsIfLoadingFailsAndRetryShowsTheRealMessage() async throws {
        let server = DelayedMail()
        let box = try await ready(server)
        let row = try #require(box.shown.first { $0.threads.count == 1 && $0.threads[0].messages.count == 1 })
        box.open(row.key)
        try await server.started()
        #expect(box.timeline.first?.id == row.last.id)
        #expect(box.displayTimeline.isEmpty)
        await server.release(offline: true)
        try await wait { box.hasFailedBodies }
        #expect(box.displayTimeline.first?.meta.snippet == row.last.snippet)
        #expect(box.displayTimeline.first?.message == nil)
        await server.release()
        box.retryConversation()
        try await wait { box.displayTimeline.first?.message?.id == row.last.id }
        #expect(!box.hasFailedBodies)
        box.stop()
    }

    @Test func quickReturnSharesThePendingRequestAndKeepsTheRightScope() async throws {
        let server = DelayedMail()
        let box = try await ready(server)
        let rows = box.shown.filter { $0.threads.count == 1 && $0.threads[0].messages.count == 1 }
        let first = try #require(rows.first)
        let second = try #require(box.shown.first { $0.key != first.key })
        box.open(first.key)
        try await server.started()
        box.open(second.key)
        #expect(box.timeline.allSatisfy { $0.id != first.last.id })
        box.open(first.key)
        await server.release()
        try await wait { box.timeline.first?.message?.id == first.last.id }
        #expect(await server.requests.filter { $0 == first.last.id }.count == 1)
        let current = try #require(box.current)
        #expect(box.scope(current).map(\.id) == first.threads.map(\.id))
        box.open(second.key)
        box.open(first.key)
        #expect(box.timeline.first?.message?.id == first.last.id)
        #expect(box.displayTimeline.first?.message?.id == first.last.id)
        box.stop()
    }

    @Test func hoveringDoesNotOpenMarkReadOrSaveToDisk() async throws {
        let server = DelayedMail()
        await server.release()
        let box = try await ready(server)
        box.isActive = true
        let row = try #require(box.shown.first { $0.unread > 0 && $0.threads.count == 1 && $0.threads[0].messages.count == 1 })
        let id = row.last.id
        let before = await server.demo.kept()
        await box.prepare(row)
        await box.prepare(row)
        #expect(await server.requests == [id])
        #expect(box.openKey == nil && box.timeline.isEmpty && box.bodies[id] == nil)
        #expect(await server.demo.kept() == before)
        #expect(await box.library.take(Message.self, from: .messages, [id]).isEmpty)
        box.open(row.key)
        #expect(box.timeline.first?.message?.id == id)
        try await wait { box.current?.unread == 0 }
        await box.settle()
        #expect(await server.requests == [id])
        #expect(await box.library.take(Message.self, from: .messages, [id])[id]?.id == id)
        box.stop()
    }

    @Test func aClickUsesThePreviewInFlight() async throws {
        let server = DelayedMail()
        let box = try await ready(server)
        box.isActive = true
        let row = try #require(box.shown.first { $0.threads.count == 1 && $0.threads[0].messages.count == 1 })
        let preparing = Task { await box.prepare(row) }
        try await server.started()
        box.open(row.key)
        await server.release()
        await preparing.value
        try await wait { box.timeline.first?.message?.id == row.last.id }
        #expect(await server.requests == [row.last.id])
        box.stop()
    }

    @Test func previewBudgetLeavesRoomForUserActions() async {
        let pace = Pace(unlimited: false)
        let now = Date()
        for _ in 0..<5 { #expect(await pace.reservePreview(60, now: now)) }
        #expect(await !pace.reservePreview(60, now: now))
        #expect(await pace.delay(120, .action, now: now) == 0)
        let later = now.addingTimeInterval(61)
        #expect(await pace.reservePreview(60, now: later))
        await pace.spend(3900, now: later)
        #expect(await !pace.reservePreview(60, now: later))
        await pace.coolDown(0, now: later.addingTimeInterval(61))
        #expect(await !pace.reservePreview(60, now: later.addingTimeInterval(62)))
    }

    @Test func noLatePreviewAfterClosing() async throws {
        let server = DelayedMail()
        let box = try await ready(server)
        box.isActive = true
        let row = try #require(box.shown.first { $0.threads.count == 1 && $0.threads[0].messages.count == 1 })
        let preparing = Task { await box.prepare(row) }
        try await server.started()
        box.stop()
        await server.release()
        await preparing.value
        #expect(box.bodies.isEmpty)
        #expect(await box.library.take(Message.self, from: .messages, [row.last.id]).isEmpty)
    }

    @Test func pruningRetainsTheLastConversation() async throws {
        let box = try await open()
        box.isActive = false
        let first = try #require(box.shown.first)
        let second = try #require(box.shown.dropFirst().first)
        box.open(first.key)
        try await wait { box.bodies[first.last.id] != nil }
        let recent = try #require(box.bodies[first.last.id])
        for i in 0..<600 { box.bodies["ancien-\(i)"] = recent }
        box.open(second.key)
        try await wait { box.bodies[second.last.id] != nil }
        #expect(box.bodies.count <= 600)
        box.open(first.key)
        #expect(box.timeline.contains { $0.message?.id == first.last.id })
        box.stop()
    }
}
