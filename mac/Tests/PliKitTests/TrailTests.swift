import Foundation
import Testing
@testable import PliKit

@Suite struct TrailTests {
    private typealias Place = Trail.Place
    private let home = Place(view: "INBOX", isHome: true), inbox = Place(view: "INBOX"), people = Place(view: "CONTACTS")
    private func at(_ place: Place, _ key: String) -> Place { var next = place; next.key = key; return next }

    @Test func aDiscussionOpenedAloneReturnsToWhatItCovered() {
        var trail = Trail()
        trail.visit(home, alone: true)
        trail.visit(at(home, "a"), alone: true)
        // J passe à la voisine : on revient quand même à l'accueil, pas à la première.
        trail.visit(at(home, "b"), alone: true)
        #expect(trail.places == [home, at(home, "b")])
        #expect(trail.move(-1) { $0 } && trail.current == home)
        #expect(!trail.move(-1) { $0 } && trail.current == home)
        #expect(trail.move(1) { $0 } && trail.current == at(home, "b"))
        // La flèche de l'écran et Échap reviennent aussi : le chemin ne s'allonge pas.
        trail.visit(home, alone: true)
        #expect(trail.current == home && trail.places.count == 2)
    }

    @Test func besideTheListEveryDiscussionIsAStep() {
        var trail = Trail()
        trail.visit(home, alone: true)
        trail.visit(inbox, alone: false)
        for key in ["a", "b", "c"] { trail.visit(at(inbox, key), alone: false) }
        #expect(trail.places == [home, at(inbox, "a"), at(inbox, "b"), at(inbox, "c")])
        // « b » vient d'être rangée : on passe à celle d'avant.
        trail.move(-1) { $0.key == "b" ? nil : $0 }
        #expect(trail.current == at(inbox, "a"))
        // Une autre direction efface la suite.
        trail.visit(people, alone: false)
        #expect(!trail.move(1) { $0 } && trail.places == [home, at(inbox, "a"), people])
        // Rien ne s'ouvre plus : on reste où l'on est.
        #expect(!trail.move(-1) { _ in nil } && trail.current == people)
    }

    @Test func theTrailStaysShort() {
        var trail = Trail()
        for number in 0..<300 { trail.visit(at(inbox, "\(number)"), alone: false) }
        #expect(trail.places.count == 100 && trail.current == at(inbox, "299"))
        #expect(trail.move(-1) { $0 } && trail.current == at(inbox, "298"))
    }
}

@MainActor @Suite struct RevisitTests {
    @Test func returningOpensTheSameScreen() async throws {
        let box = try await open()
        defer { box.stop() }
        let row = try #require(box.shown.first?.key)
        box.goHome()
        let home = try #require(box.place)
        #expect(home.isHome && home.key == nil)
        box.open(row)
        let inHome = try #require(box.place)
        box.setView("SENT")
        #expect(box.revisit(inHome) == inHome && box.isHome && box.openKey == row)
        #expect(box.revisit(home) == home && box.openKey == nil)
        // Un libellé supprimé depuis : on ne va pas dans une liste qui n'existe plus.
        #expect(box.revisit(Trail.Place(view: "Label_disparu")) == nil && box.isHome)
    }

    @Test func whatIsArchivedOrSearchedIsNotAPlace() async throws {
        let box = try await open()
        defer { box.stop() }
        let row = try #require(box.shown.first)
        box.setView("INBOX")
        box.open(row.key)
        let there = try #require(box.place)
        box.searchText = "devis"
        for _ in 0..<200 where !box.isSearching { try await Task.sleep(for: .milliseconds(10)) }
        #expect(box.isSearching && box.place == nil)
        #expect(box.revisit(there) == there && !box.isSearching && box.searchText.isEmpty)
        box.dismiss([row], .archive)
        #expect(!box.shown.contains { $0.key == row.key })
        #expect(box.revisit(there) == nil)
        // D'une autre liste, on retrouve au moins celle-ci.
        box.setView("SENT")
        #expect(box.revisit(there) == Trail.Place(view: "INBOX") && box.openKey == nil)
        box.startSorting()
        #expect(box.sorting != nil && box.place == nil)
    }
}
