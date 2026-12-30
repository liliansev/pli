import Foundation
import Testing
@testable import PliKit

@MainActor @Suite struct CategoryTests {
    @Test func optionalCategoriesPartitionTheInboxWithoutChangingGmail() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        defer { box.stop() }
        let before = await transport.demo.kept()
        let all = box.shown.flatMap(\.threads).map(\.id).sorted()
        box.split(true)
        let alerts = box.alerting
        #expect(box.preferences.inboxShelves == [.people, .news])
        for side in Shelf.optional { box.separate(side, true) }
        #expect(box.preferences.inboxShelves == Shelf.allCases)
        var seen = [String]()
        for side in Shelf.allCases {
            box.setView("INBOX", side)
            #expect(box.title == side.title && !box.shown.isEmpty)
            #expect(box.unread("INBOX", side) == box.shown.count { $0.unread > 0 })
            #expect(box.shown.allSatisfy { box.shelf(of: $0) == side })
            #expect(box.shown.allSatisfy { box.shouldNotify($0.last) == (side == .people) })
            seen += box.shown.flatMap(\.threads).map(\.id)
        }
        #expect(seen.sorted() == all && box.alerting == alerts)
        #expect(box.shown.map(\.title) == ["La Gazette du Dehors"])
        box.separate(.newsletters, false)
        #expect(box.shelf == .news && box.shown.contains { $0.title == "La Gazette du Dehors" })
        box.setView("INBOX", .social)
        #expect(box.shown.map(\.title) == ["Forge"])
        box.setView("INBOX", .promotions)
        #expect(box.shown.map(\.title) == ["Le Panier d'à côté"])
        box.split(false)
        #expect(box.shown.flatMap(\.threads).map(\.id).sorted() == all)
        #expect(await transport.demo.kept() == before)
    }

    @Test func foldedGroupsKeepTheChosenRowAndEveryUnread() async throws {
        let box = try await open()
        defer { box.stop() }
        let defaults = MemoryDefaults()
        #expect(Preferences(defaults).foldedGroups == [.news, .folders])
        #expect(box.sideShelves.isEmpty)
        box.split(true)
        #expect(box.sideShelves == [.news] && box.foldedNews == box.unread("INBOX", .news))
        for side in Shelf.optional { box.separate(side, true) }
        #expect(box.sideShelves == [.news, .social, .promotions, .newsletters])
        // Repliée, la ligne compte toutes les catégories ; dépliée, seulement la sienne.
        let each = box.sideShelves.map { box.unread("INBOX", $0) }
        #expect(each.dropFirst().contains { $0 > 0 } && box.foldedNews == each.reduce(0, +))
        box.setView("INBOX", .news)
        #expect(!box.expandCurrent(false))
        #expect(box.expandCurrent(true) && !box.isFolded(.news) && box.foldedNews == each[0])
        #expect(box.expandCurrent(false) && box.isFolded(.news))
        // Un dossier ouvert au clavier se voit, même replié.
        #expect(box.shown(Folder.tidy, in: .folders) { $0.rawValue == box.view }.isEmpty)
        box.setView("SENT")
        #expect(box.shown(Folder.tidy, in: .folders) { $0.rawValue == box.view } == [.sent])
        #expect(!box.expandCurrent(true))
        box.toggle(.folders)
        #expect(box.shown(Folder.tidy, in: .folders) { $0.rawValue == box.view } == Folder.tidy)
        // Une flèche n'a de raison d'être que si elle change quelque chose.
        #expect(box.folds(Folder.tidy) { $0.rawValue == box.view } && box.folds([Folder.trash]) { $0.rawValue == box.view })
        #expect(!box.folds([Folder.sent]) { $0.rawValue == box.view } && !box.folds([Folder]()) { _ in false })
        let kept = Preferences(defaults)
        kept.foldedGroups = []
        #expect(Preferences(defaults).foldedGroups.isEmpty)
    }

    @Test func sameSenderDifferentCategoriesProtectsOtherSubjects() async throws {
        let sender = "info@magasin.example"
        let (box, server) = try await mailbox { server, me in
            for (id, tag) in [("promo", "CATEGORY_PROMOTIONS"), ("ticket", "CATEGORY_UPDATES"), ("promo2", "CATEGORY_PROMOTIONS")] {
                await server.put(id, id, from: sender, to: me, days: 1, ["INBOX", "UNREAD", tag], headers: ["List-Unsubscribe": "<mailto:stop@magasin.example>"])
            }
        }
        defer { box.stop() }
        box.split(true)
        box.separate(.promotions, true)
        box.separate(.newsletters, true)
        box.setView("INBOX", .promotions)
        let row = try #require(box.shown.first { $0.last.from.email == sender })
        #expect(Set(row.threads.map(\.id)) == ["promo", "promo2"])
        #expect(box.unread("INBOX", .promotions) == 1)
        box.open(row.key)
        try await wait("lu") { box.current?.unread == 0 }
        try await Task.sleep(for: .milliseconds(350))
        #expect(Set(box.current?.threads.map(\.id) ?? []) == ["promo", "promo2"])
        box.dismiss(box.selected, .archive)
        await box.settle()
        let kept = await server.kept()
        #expect(kept["ticket"] == ["INBOX", "UNREAD", "CATEGORY_UPDATES"])
        #expect(kept["promo"] == ["CATEGORY_PROMOTIONS"] && kept["promo2"] == ["CATEGORY_PROMOTIONS"])
        box.undoLast()
        await box.settle()
        box.setView("INBOX", .news)
        #expect(box.shown.first { $0.last.from.email == sender }?.threads.map(\.id) == ["ticket"])
    }

    @Test func automaticManualAndIncoming() async throws {
        let (box, server) = try await mailbox { server, me in
            await server.put("alert", "alert", from: "order@atelier.example", to: me, days: 1, ["INBOX"], headers: ["Auto-Submitted": "auto-generated"])
            await server.put("list", "list", from: "info@lettre.example", to: me, days: 1, ["INBOX"], headers: ["List-Id": "<lettre.example>"])
            await server.put("direct", "direct", from: zoe, to: me, days: 2, ["INBOX", "CATEGORY_SOCIAL"])
            await server.put("reply", "direct", from: me, to: zoe, days: 1, ["SENT"])
        }
        defer { box.stop() }
        box.split(true)
        for side in Shelf.optional { box.separate(side, true) }
        #expect(box.shown.contains { $0.last.id == "reply" })
        box.setView("INBOX", .news)
        #expect(box.shown.contains { $0.last.id == "alert" })
        box.setView("INBOX", .newsletters)
        let row = try #require(box.shown.first { $0.last.id == "list" })
        box.sort(row, .social)
        box.setView("INBOX", .social)
        #expect(box.shown.contains { $0.key == row.key })
        await server.put("new", "new", from: row.last.from.email, to: box.me.email, days: 0, ["INBOX", "UNREAD", "CATEGORY_PROMOTIONS"], headers: ["List-Id": "<lettre.example>"])
        await box.sync()
        #expect(box.shown.contains { $0.last.id == "new" && $0.threads.count == 2 })
        box.sort(row, nil)
        box.setView("INBOX", .promotions)
        #expect(box.shown.contains { $0.last.id == "new" })
        box.filter(Criteria { $0.unread = true })
        let draft = box.draftView
        #expect(draft.criteria.kind == .promotions)
        box.save(SavedView(name: "Offres à lire", criteria: draft.criteria))
        try await quiet(box)
        box.separate(.promotions, false)
        #expect(box.shown.map(\.last.id) == ["new"])
    }

    @Test func remembersOnlyOptionalShelves() {
        let defaults = MemoryDefaults()
        defaults.set(["people", "unknown", "social"], forKey: "extraShelves")
        let prefs = Preferences(defaults)
        #expect(prefs.inboxShelves == [.people, .news, .social])
        prefs.extraShelves = [.newsletters, .promotions]
        #expect(Preferences(defaults).inboxShelves == [.people, .news, .promotions, .newsletters])
    }

    /// Sur iPhone, Inbox montre tout : une catégorie n'est qu'un filtre, et ce qui serait mal classé se voit quand même.
    @Test func inboxCanGatherEverything() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("alert", "alert", from: "order@atelier.example", to: me, days: 1, ["INBOX", "UNREAD"], headers: ["Auto-Submitted": "auto-generated"])
            await server.put("offer", "offer", from: "promo@boutique.example", to: me, days: 1, ["INBOX", "UNREAD", "CATEGORY_PROMOTIONS"], headers: ["List-Id": "<boutique.example>"])
            await server.put("direct", "direct", from: zoe, to: me, days: 2, ["INBOX", "UNREAD"])
        }
        defer { box.stop() }
        box.split(true)
        let apart = box.toSort.count, people = box.unread("INBOX"), alerting = box.alerting
        box.preferences.gatherInbox(with: [.promotions, .newsletters])
        box.rebuild()
        #expect(box.sideShelves == [.news, .promotions, .newsletters])
        #expect(Set(["alert", "offer", "direct"]).isSubset(of: box.shown.map(\.last.id)) && !box.splits)
        #expect(box.unread("INBOX") == people + box.unread("INBOX", .news) + box.unread("INBOX", .promotions) + box.unread("INBOX", .newsletters))
        #expect(box.toSort.count == box.shown.count && box.toSort.count > apart)
        // La pastille de l'icône ne compte toujours que les gens.
        #expect(box.alerting == alerting)
        box.setView("INBOX", .promotions)
        #expect(box.shown.contains { $0.last.id == "offer" } && !box.shown.contains { $0.last.id == "direct" } && box.splits)
        // Ouverte depuis une notification, une discussion se retrouve parmi toutes les autres.
        let key = try #require(box.shown.first { $0.last.id == "offer" }?.key)
        box.reveal(key)
        #expect(box.shelf == .people && box.openKey == key && box.current?.key == key)
        box.filter(Criteria { $0.kind = .automatic })
        #expect(box.shown.contains { $0.last.id == "offer" })
        #expect(box.shown.contains { $0.last.id == "alert" })
        #expect(!box.shown.contains { $0.last.id == "direct" })
        box.filter(Criteria())
        box.startSorting()
        #expect(box.sorting?.queue.contains(key) == true)
        box.stopSorting()
        box.resetSettings()
        #expect(box.sideShelves == [.news, .promotions, .newsletters])
    }
}
