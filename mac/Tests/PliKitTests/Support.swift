import Foundation
import Testing
@testable import PliKit

let zoe = "zoe@exemple.example", Z = "p:zoe@exemple.example"

extension DemoServer {
    /// Un message posé à la main. `days` : son âge en jours.
    func put(_ id: String, _ thread: String, from: String, to: String, days: Double, _ labels: [String], _ body: String = "Bonjour", file: Bool = false, emoji: String? = nil, html: String? = nil, headers extra: [String: String] = [:]) {
        let head = [("From", from), ("To", to), ("Subject", "S-\(thread)"), ("Message-ID", "<\(id)@t>")].map { RawHeader(name: $0.0, value: $0.1) } + extra.map { RawHeader(name: $0.key, value: $0.value) }
        var parts = [RawPart(mimeType: "text/plain", body: RawBody(size: body.utf8.count, data: Data(body.utf8).base64url))]
        if let emoji { parts.append(RawPart(mimeType: Parse.reactionType, filename: "", body: RawBody(data: Data("{\"version\":1,\"emoji\":\"\(emoji)\"}".utf8).base64url))) }
        if let html { parts.append(RawPart(mimeType: "text/html", body: RawBody(size: html.utf8.count, data: Data(html.utf8).base64url))) }
        if file { parts.append(RawPart(mimeType: "application/pdf", filename: "devis.pdf", headers: [], body: RawBody(size: 10, attachmentId: "x"))) }
        messages.append(RawMessage(id: id, threadId: thread, labelIds: labels, snippet: body, internalDate: String(Int((Date().timeIntervalSince1970 - days * 86_400) * 1000)), payload: RawPart(mimeType: "multipart/mixed", headers: head, parts: parts)))
        touch(thread)
    }
    /// Les libellés de chaque message, tels que Gmail les garde.
    func kept() -> [String: Set<String>] { Dictionary(uniqueKeysWithValues: messages.map { ($0.id, Set($0.labelIds ?? [])) }) }
}

/// Une boîte où l'on pose ses propres messages.
@MainActor func mailbox(answerAfter: Double = 0.05, _ fill: (DemoServer, String) async throws -> Void) async throws -> (box: Mailbox, server: DemoServer) {
    let transport = Flaky(answerAfter: answerAfter)
    try await fill(transport.demo, "camille@atelier-roche.example")
    return (try await open(transport), transport.demo)
}
@MainActor func quiet(_ box: Mailbox) async throws {
    for _ in 0..<300 where box.status != .ready { try await Task.sleep(for: .milliseconds(5)) }
    await box.settle()
}
extension Mailbox {
    /// Une tâche datée, comme depuis la carte. `archives` : Entrée, sinon ⌘ Entrée.
    @discardableResult func plan(_ row: Conversation?, at date: Date, unlessAnswered: Bool = false, message: MessageMeta? = nil, only: [ThreadSummary]? = nil, archives: Bool = true) throws -> Todo {
        let draft = draftTodo(try #require(row), message: message, only: only)
        return try #require(addTodo(draft, title: draft.title, due: date, unlessAnswered: unlessAnswered, archives: archives))
    }
}
