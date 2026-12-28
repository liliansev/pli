import Foundation
import Testing
@testable import PliKit

@Suite struct HomeFitTests {
    private func fit(_ answers: Int, _ chases: Int, _ todos: Int, _ room: Double) -> HomeFit { HomeFit(answers: answers, chases: chases, todos: todos, room: room, width: 540) }

    @Test func showsAllWhenThereIsRoom() {
        let fit = fit(2, 4, 3, 900)
        #expect(fit.answers == 2 && fit.chases == 4 && fit.lines == 2 && fit.quote == 9 && !fit.isTight)
    }
    /// Les textes se raccourcissent avant que des noms ne disparaissent.
    @Test func shortensBeforeHiding() {
        let fit = fit(0, 4, 1, 280)
        #expect(fit.chases == 4 && fit.lines == 1 && !fit.isTight)
    }
    @Test func hidesTheLongestListFirst() {
        let fit = fit(1, 4, 3, 420)
        #expect(fit.answers == 1 && fit.chases == 2 && fit.lines == 1 && fit.height <= 420)
    }
    /// Même sans place, personne ne disparaît tout à fait.
    @Test func keepsOneOfEach() {
        let tiny = fit(6, 3, 3, 100)
        #expect(tiny.answers == 1 && tiny.chases == 1 && tiny.quote == 3 && tiny.isTight)
        #expect(fit(0, 0, 0, 100).answers == 0)
    }
    /// Une relance ouverte serre les autres, seulement s'il le faut.
    @Test func opensAChase() {
        let near = fit(0, 4, 1, 429), wide = fit(0, 4, 1, 900)
        #expect(near.lines == 2 && near.opened.lines == 1 && near.opened.quote == 3 && near.opened.chases == 4)
        #expect(wide.opened.lines == 2 && wide.opened.quote == 9 && HomeFit().opened == HomeFit())
    }
    /// Un long message se resserre autour de sa demande, qui reste entière.
    @Test func trimsAroundTheQuestion() {
        let ask = "Tu peux me renvoyer le devis signé avant vendredi ?", small = fit(1, 1, 1, 380), short = Ask.passage("Bonjour,\nTout est bon. \(ask)", ask)
        #expect(small.quote == 3 && small.trim(short) == short)
        let long = small.trim(Ask.passage("Bonjour,\n\n" + String(repeating: "Voici le détail. ", count: 40) + ask + " " + String(repeating: "Bonne journée. ", count: 40), ask))
        #expect(long.contains { $0.hit && $0.text == ask })
        #expect(long.map(\.text).joined().count <= small.quote * small.across && long.first?.text.hasPrefix("… ") == true)
        #expect(HomeFit().trim([Excerpt.Part(text: "Oui", hit: false)]).count == 1)
    }
}
