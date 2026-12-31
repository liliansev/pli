import Foundation
import Testing
@testable import PliKit

@MainActor private func names(_ box: Mailbox) -> [String] { box.allLabelRows.map(\.label.name) }
@MainActor private func id(_ box: Mailbox, _ name: String) -> String { box.labels.first { $0.name == name }?.id ?? "?" }
@MainActor private func remote(_ box: Mailbox) async throws -> Set<String> { Set(try await box.api.labels().filter(\.isUser).map(\.name)) }

@MainActor @Suite struct ArrangementTests {
    @Test func newcomersFollowTheirUsualNeighbour() {
        func order(_ items: [String], _ order: [String]?) -> [String] { Arrangement.arranged(items, order) { $0 } }
        #expect(order(["a", "b", "c"], nil) == ["a", "b", "c"])
        #expect(order(["a", "b", "c"], ["c", "a", "b"]) == ["c", "a", "b"])
        #expect(order(["a", "b", "b2", "c"], ["c", "b", "a", "parti", "c"]) == ["c", "b", "b2", "a"])
        #expect(order(["0", "a", "b"], ["b", "a"]) == ["0", "b", "a"])
        #expect(Arrangement.moving(["a"], in: ["a", "b", "c"], to: .after("c")) == ["b", "c", "a"])
        #expect(Arrangement.moving(["a"], in: ["a", "b", "c"], to: .before("b")) == nil)
        #expect(Arrangement.moving(["a"], in: ["a", "b"], to: .after("a")) == nil)
    }

    @Test func theSidebarKeepsItsOrder() async throws {
        let box = try await open(Flaky())
        box.split(true)
        #expect(!box.isRearranged)
        // Ordre enregistré avant que Favoris ne rejoigne les accès directs du Mac.
        box.preferences.sideOrder["folder"] = ["STARRED", "SENT", "DRAFT", "ARCHIVE", "SPAM", "TRASH"]
        box.move(SideItem(.line, "TODOS"), to: .before("INBOX"))
        box.move(SideItem(.folder, "DRAFT"), to: .before("STARRED"))
        box.move(SideItem(.group, "labels"), to: .before("folders"))
        #expect(box.sideLines == [.home, .todos, .inbox, .contacts, .news] && box.sideFolders.prefix(2) == [.draft, .starred] && box.sideGroups == [.labels, .folders, .views])
        #expect(box.isRearranged)
        // D'un cran, et pas plus loin que le bout.
        #expect(box.nudge(SideItem(.line, "HOME"), down: true) && box.sideLines.prefix(2) == [.todos, .home])
        #expect(!box.nudge(SideItem(.line, "TODOS"), down: false) && !box.nudge(SideItem(.line, "NEWS"), down: true))
        // Notifications reste en tête des siennes, et disparaît avec la séparation.
        for shelf in Shelf.optional { box.separate(shelf, true) }
        box.move(SideItem(.shelf, "newsletters"), to: .before("social"))
        #expect(box.sideShelves == [.news, .newsletters, .social, .promotions])
        box.split(false)
        #expect(box.sideShelves.isEmpty && !box.sideLines.contains(.news) && !box.nudge(SideItem(.line, "CONTACTS"), down: true))
        box.resetOrder()
        #expect(!box.isRearranged && box.sideGroups == [.folders, .views, .labels])
    }

    @Test func favoritesHaveOnePlace() async throws {
        let box = try await open(Flaky())
        box.split(true)
        #if os(macOS)
        #expect(box.sideLines == SideLine.allCases && !box.sideFolders.contains(.starred))
        box.move(SideItem(.folder, "DRAFT"), to: .before("SENT"))
        box.move(SideItem(.line, "STARRED"), to: .before("INBOX"))
        #expect(box.sideFolders.first == .draft && !box.sideFolders.contains(.starred))
        #expect(box.sideLines.prefix(3) == [.home, .starred, .inbox])
        box.resetOrder()
        #expect(box.sideLines.prefix(3) == [.home, .inbox, .starred])
        #else
        #expect(box.sideFolders == Folder.tidy && !box.sideLines.contains(.starred))
        #endif
    }

    @Test func whereTheMousePuts() {
        // A › A1, A2 › A2a ; B ; C (replié)
        let labels = ["A", "A/1", "A/2", "A/2/a", "B", "C", "C/1"].map { MailLabel(id: $0, name: $0, isUser: true) }
        let rows = LabelRow.visible(labels, folded: ["C"])
        func land(_ moved: String, _ over: String, _ y: Double, _ depth: Int = 9) -> Landing? { LabelRow.landing(of: moved, over: rows.first { $0.id == over }!, in: rows, y: y, depth: depth)?.place }
        #expect(land("B", "A", 0.1) == .before("A") && land("B", "A", 0.5) == .inside("A"))
        // Sous un groupe ouvert, on est déjà dedans ; replié, on passe derrière.
        #expect(land("B", "A", 0.9) == .before("A/1") && land("B", "C", 0.9) == .after("C"))
        // En bas d'un groupe, c'est la position à l'horizontale qui dit de combien on en sort.
        #expect(land("C", "A/2/a", 0.9) == .after("A/2/a") && land("C", "A/2/a", 0.9, 1) == .after("A/2") && land("C", "A/2/a", 0.9, 0) == .after("A"))
        #expect(land("C", "A/1", 0.9, 0) == .after("A/1"))
        // Ni sur soi, ni dans ce qu'on déplace.
        #expect(land("A", "A", 0.5) == nil && land("A", "A/2/a", 0.5) == nil)
        #expect(LabelRow.siblings("A/2", in: rows) == ["A/1", "A/2"] && LabelRow.siblings("B", in: rows) == ["A", "B", "C"])
    }

    @Test func aLabelMovesWithWhatItHolds() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        let first = names(box)
        #expect(first.contains("Clients/Devis") && first.contains("Factures"))
        // Seulement l'ordre : Gmail n'en sait rien.
        let writes = transport.writes.count
        box.move(SideItem(.label, id(box, "Voyages")), to: .before(id(box, "Clients")))
        #expect(names(box).firstIndex(of: "Voyages")! + 1 == names(box).firstIndex(of: "Clients")!)
        await box.labelWork?.task.value
        #expect(transport.writes.count == writes && box.labelRows.map(\.id) == box.allLabelRows.map(\.id))
        // Dans un autre : le nom change, celui de ses sous-libellés aussi.
        box.move(SideItem(.label, id(box, "Clients")), to: .inside(id(box, "Factures")))
        #expect(names(box).contains("Factures/Clients/Devis") && !names(box).contains("Clients"))
        await box.labelWork?.task.value
        #expect(try await remote(box).isSuperset(of: ["Factures/Clients", "Factures/Clients/Devis", "Factures/Clients/Studio Lumen"]))
        #expect(box.notice?.text == "« Clients » rangé dans « Factures »")
        box.undoLast()
        await box.labelWork?.task.value
        #expect(try await remote(box) == Set(first))
        #expect(names(box).firstIndex(of: "Voyages")! < names(box).firstIndex(of: "Clients")!)
        // Pas dans lui-même.
        box.move(SideItem(.label, id(box, "Clients")), to: .inside(id(box, "Clients/Devis")))
        #expect(Set(names(box)) == Set(first))
        // Derrière un groupe, c'est derrière tout ce qu'il contient.
        box.move(SideItem(.label, id(box, "Voyages")), to: .after(id(box, "Clients")))
        #expect(names(box).filter { $0.hasPrefix("Clients") } + ["Voyages"] == Array(names(box).drop { $0 != "Clients" }.prefix(4)))
    }

    @Test func aRefusedMoveGoesBack() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        let first = names(box)
        _ = try await box.createLabel("Factures/Devis")
        // Même nom au même endroit : rien ne part.
        let writes = transport.writes.count
        box.move(SideItem(.label, id(box, "Clients/Devis")), to: .inside(id(box, "Factures")))
        #expect(box.notice?.text.contains("déjà un libellé") == true && transport.writes.count == writes)
        transport.isCut = true
        box.move(SideItem(.label, id(box, "Voyages")), to: .inside(id(box, "Famille")))
        #expect(names(box).contains("Famille/Voyages"))
        await box.labelWork?.task.value
        #expect(Set(names(box)) == Set(first + ["Factures/Devis"]) && box.notice?.isError == true && !box.isRearranged)
    }

    /// Deux gestes de suite, sans réseau : l'écran revient à ce que Gmail a vraiment, pas à une étape.
    @Test func twoRefusedMovesGoBackToTheStart() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        let first = names(box)
        transport.isCut = true
        box.move(SideItem(.label, id(box, "Voyages")), to: .inside(id(box, "Famille")))
        box.move(SideItem(.label, id(box, "Famille")), to: .inside(id(box, "Factures")))
        #expect(names(box).contains("Factures/Famille/Voyages"))
        await box.labelWork?.task.value
        #expect(names(box) == first && !box.isRearranged && box.labelWork == nil)
        // Le réseau revenu, deux gestes de suite passent tous les deux.
        transport.isCut = false
        box.move(SideItem(.label, id(box, "Voyages")), to: .inside(id(box, "Famille")))
        box.move(SideItem(.label, id(box, "Famille")), to: .inside(id(box, "Factures")))
        await box.labelWork?.task.value
        #expect(try await remote(box).isSuperset(of: ["Factures/Famille", "Factures/Famille/Voyages"]) && box.labelWork == nil)
    }

    /// Gmail refuse un sous-libellé : celui déjà renommé reprend son nom, rien ne reste à moitié.
    @Test func allTheNamesOrNone() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        let first = names(box)
        // Créé ailleurs : ce Mac ne le connaît pas encore.
        _ = try await box.api.createLabel("Factures/Clients/Studio Lumen", nil)
        let there = try await remote(box)
        box.move(SideItem(.label, id(box, "Clients")), to: .inside(id(box, "Factures")))
        await box.labelWork?.task.value
        #expect(try await remote(box) == there && box.notice?.isError == true && Set(names(box)) == there)
        // Connu, il arrête le geste avant tout envoi.
        let writes = transport.writes.count
        box.move(SideItem(.label, id(box, "Clients")), to: .inside(id(box, "Factures")))
        #expect(transport.writes.count == writes && box.labelWork == nil && Set(names(box)) == Set(first + ["Factures/Clients/Studio Lumen"]))
        await #expect(throws: (any Error).self) { try await box.updateLabel(#require(box.labels.first { $0.name == "Clients" }), name: "Factures/Clients", color: nil) }
        #expect(try await remote(box) == there)
    }

    /// Renommer un parent dans l'éditeur emmène aussi ses sous-libellés.
    @Test func renamingAParentKeepsItsChildren() async throws {
        let box = try await open(Flaky())
        try await box.updateLabel(#require(box.labels.first { $0.name == "Clients" }), name: "Affaires", color: nil)
        #expect(names(box).contains("Affaires/Devis") && !names(box).contains { $0.hasPrefix("Clients") })
    }

    @Test func settingsGoBackToTheFirstDay() async throws {
        let box = try await open(Flaky())
        let view = SavedView(name: "À moi", criteria: Criteria { $0.starred = true })
        box.save(view)
        box.setView("INBOX")
        box.regroup(.subject)
        box.separate(.social, true)
        box.split(false)
        box.keepOffline(.opened)
        (box.preferences.undoSeconds, box.preferences.enterSends, box.preferences.blockImages, box.preferences.notifications) = (30, false, false, true)
        box.preferences.signReplies = true
        box.move(SideItem(.line, "TODOS"), to: .before("HOME"))
        box.move(SideItem(.label, id(box, "Voyages")), to: .before(id(box, "Clients")))
        box.resetSettings()
        let now = box.preferences
        #expect(now.grouping == .person && now.splitsInbox && now.extraShelves.isEmpty && now.undoSeconds == 5 && now.enterSends && now.blockImages)
        #expect(!box.isRearranged && box.isFolded(.folders) && !box.isFolded(.labels))
        // Ce qu'on a créé, ce que le Mac a permis et ce qui a son propre onglet ne bougent pas.
        #expect(box.views == [view] && now.notifications && now.signReplies && now.offline == .opened)
    }
}
