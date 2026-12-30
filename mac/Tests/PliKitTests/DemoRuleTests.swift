import Foundation
import Testing
@testable import PliKit

@MainActor @Suite struct DemoRuleTests {
    private let karim = "karim@studio-lumen.example"
    private let lea = "lea.marchand@courriel.example"

    @Test func previewAndIncomingMailUseTheSameCriteria() async throws {
        let transport = Flaky(), box = try await open(transport)
        defer { box.stop() }
        var rule = RuleDraft(from: "\(karim) OR \(lea)")
        rule.to = "me"
        rule.words = "mobile OR train"
        rule.without = "annulé indisponible"
        (rule.archives, rule.reads, rule.stars, rule.label) = (true, true, true, "Label_1")
        let before = try await box.countMatches(rule.criteria).count
        try await box.saveRule(rule, everywhere: false)
        for _ in 0..<3 { await transport.demo.receiveExample() }
        let incoming = await transport.demo.messages.suffix(3).map(Parse.message)
        #expect(incoming.map(\.from.email).prefix(2) == [karim, lea])
        for mail in incoming.prefix(2) { #expect(Set(mail.meta.labelIds) == ["STARRED", "Label_1"]) }
        #expect(incoming.last?.meta.labelIds == ["INBOX", "UNREAD"])
        #expect(try await box.countMatches(rule.criteria).count == before + 2)
        rule.without = "mobile train"
        rule.subject = "Mise en ligne"
        #expect(try await box.countMatches(rule.criteria).count == 0)
    }

    @Test func multipleRulesApplyToTheOriginalAndDeletionStopsThem() async throws {
        let server = DemoServer(latency: 0, presentation: true)
        let api = GmailAPI(transport: server, pace: Pace(unlimited: true))
        let first = try await api.createFilter(FilterCriteria(from: "@studio-lumen.example"), FilterAction(addLabelIds: ["TRASH"]))
        let second = try await api.createFilter(FilterCriteria(from: karim, subject: "Mise en ligne", query: "in:inbox"), FilterAction(addLabelIds: ["STARRED"]))
        await server.receiveExample()
        let mail = try #require(await server.messages.last)
        #expect(Set(mail.labelIds ?? []) == ["TRASH", "UNREAD", "STARRED"])
        try await api.deleteFilter(first.id)
        try await api.deleteFilter(second.id)
        for _ in 0..<3 { await server.receiveExample() }
        #expect(await server.messages.last?.labelIds == ["INBOX", "UNREAD"])
    }

    @Test func automaticReplyIsFilteredButOutgoingMailIsUntouched() async throws {
        let api = GmailAPI(transport: DemoServer(latency: 0, answerAfter: 0), pace: Pace(unlimited: true))
        _ = try await api.createFilter(FilterCriteria(subject: "Essai de réponse"), FilterAction(addLabelIds: ["IMPORTANT"], removeLabelIds: ["UNREAD"]))
        var out = Outgoing()
        (out.to, out.subject, out.text) = ([Address(email: lea)], "Essai de réponse", "Bonjour")
        let sent = try await api.send(out, files: [])
        var mail = try await api.thread(sent.threadId, priority: .action)
        for _ in 0..<50 where mail.count == 1 {
            try await Task.sleep(for: .milliseconds(10))
            mail = try await api.thread(sent.threadId, priority: .action)
        }
        try #require(mail.count == 2)
        #expect(mail[0].meta.labelIds == ["SENT"])
        #expect(Set(mail[1].meta.labelIds) == ["INBOX", "IMPORTANT"])
    }

    @Test func groupRuleOnlyTouchesMailFromTheChosenSender() async throws {
        let box = try await open()
        defer { box.stop() }
        let group = try #require(box.shown.first { $0.kind == .group && $0.people.contains { $0.email == karim } })
        let old = group.threads.flatMap(\.messages)
        let targets = old.filter { $0.from.email == karim }
        try #require(!targets.isEmpty && targets.count < old.count)
        for action in ["STARRED", "TRASH"] {
            try await box.addRule(FilterCriteria(from: karim), FilterAction(addLabelIds: [action]), title: "Test", also: group.threads)
            await box.settle()
            let changed = try await box.api.messages(old.map(\.id), priority: .action)
            for mail in changed {
                if mail.from.email == karim { #expect(mail.has(action)) }
                else { #expect(mail.meta.labelIds == old.first { $0.id == mail.id }?.labelIds) }
            }
            box.undoLast()
            await box.settle()
            let restored = try await box.api.messages(old.map(\.id), priority: .action)
            for mail in restored { #expect(Set(mail.meta.labelIds) == Set(old.first { $0.id == mail.id }?.labelIds ?? [])) }
        }
    }
}
