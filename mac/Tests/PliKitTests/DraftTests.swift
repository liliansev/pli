import Foundation
import os
import Testing
@testable import PliKit

/// Les brouillons se lisent à côté de leur liste, comme les discussions, et se choisissent à plusieurs.
@MainActor @Suite struct DraftTests {
    /// La boîte de démo, avec `count` brouillons de plus : « Texte 1 » est le plus ancien.
    private func drafting(_ transport: Flaky = Flaky(), _ count: Int = 3, library: Library? = nil) async throws -> Mailbox {
        let box = if let library { try await open(transport, library: library) } else { try await open(transport) }
        for i in 1...count {
            var out = Outgoing()
            (out.to, out.subject, out.text) = ([Address(email: "p\(i)@neuf.example")], "Sujet \(i)", "Texte \(i)")
            _ = try await box.api.saveDraft(out, files: [], id: nil)
        }
        await box.loadLabels()
        box.setView("DRAFT")
        try await wait("liste") { box.shownDrafts.count >= min(count, 20) }
        return box
    }
    private func ready(_ box: Mailbox) async throws -> ComposeModel {
        try await wait("texte") { if case .ready = box.openDraft?.state { true } else { false } }
        return try #require(box.openDraft?.model)
    }

    @Test func opensBesideTheList() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        var windows = 0
        box.onReopen = { _ in windows += 1 }
        let rows = box.shownDrafts
        box.pickedDrafts = [rows[0].id]
        #expect(box.openDraft?.id == rows[0].id && box.openKey == nil)
        #expect(try await ready(box).text == "Texte 3")
        // Passer au suivant sans rien changer n'enregistre rien, et n'en laisse qu'un d'ouvert.
        let before = transport.writes.count
        box.step(1)
        #expect(try await ready(box).text == "Texte 2")
        #expect(box.composers.count == 1 && transport.writes.count == before && box.notice == nil && windows == 0 && box.shownDrafts.map(\.id) == rows.map(\.id))
        box.close()
        #expect(box.openDraft == nil && box.composers.isEmpty)
        // Quitter le dossier referme ce qui y était ouvert.
        box.pickedDrafts = [rows[1].id]
        box.setView("INBOX")
        #expect(box.openDraft == nil && box.pickedDrafts.isEmpty && box.composers.isEmpty)
    }

    /// Changer de ligne range ce qu'on vient d'écrire, sans déplacer celle qu'on ouvre.
    @Test func leavingSaves() async throws {
        let box = try await drafting()
        let rows = box.shownDrafts, count = box.draftCount
        box.pickedDrafts = [rows[2].id]
        let model = try await ready(box)
        model.text = "Texte récrit"
        #expect(!model.isSaved && box.shownDrafts.map(\.id) == rows.map(\.id))
        box.pickedDrafts = [rows[1].id]
        try await wait("enregistré") { box.unsaved.isEmpty && box.storing.isEmpty && box.draftsStatus == .ready && box.notice?.text == "Brouillon enregistré" }
        #expect(box.pickedDrafts == [rows[1].id] && box.openDraft?.id == rows[1].id && box.draftCount == count)
        #expect(box.shownDrafts.first { $0.id == rows[2].id }?.message.snippet == "Texte récrit" && box.shownDrafts.count == rows.count)
        // Il garde sa place tant qu'on est là, et monte en tête quand on revient dans le dossier.
        #expect(box.shownDrafts.map(\.id) == rows.map(\.id))
        box.pickedDrafts = [rows[2].id]
        #expect(try await ready(box).text == "Texte récrit" && box.openDraft?.row.isKept == false)
        box.setView("INBOX")
        box.setView("DRAFT")
        #expect(box.shownDrafts.map(\.id) == [rows[2].id] + rows.map(\.id).filter { $0 != rows[2].id })
    }

    /// Dès que la liste est là, chaque brouillon s'ouvre sans attendre. La relire ne redemande que ce qui a changé.
    @Test func textComesWithTheList() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        try await wait("lu") { box.draftsStatus == .ready }
        let rows = box.shownDrafts, before = transport.reads
        for row in rows {
            box.pickedDrafts = [row.id]
            guard case .ready = box.openDraft?.state else { Issue.record("il fallait attendre"); return }
        }
        #expect(transport.reads == before)
        box.close()
        await box.loadDrafts()
        #expect(transport.reads == before + 1)
        var out = Outgoing()
        (out.to, out.text) = ([Address(email: "p1@neuf.example")], "Du téléphone")
        _ = try await box.api.saveDraft(out, files: [], id: rows[1].id)
        let then = transport.reads
        await box.loadDrafts()
        #expect(transport.reads == then + 2 && box.shownDrafts.map(\.id) == rows.map(\.id))
        #expect(box.shownDrafts[1].message.snippet == "Du téléphone")
    }

    /// Un double clic sur un autre brouillon tombe deux fois sur la même ligne, même quand le premier vient d'être modifié.
    @Test func rowsStayUnderTheMouse() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        let rows = box.shownDrafts.map(\.id)
        for isCut in [false, true] {
            transport.isCut = isCut
            box.pickedDrafts = [rows[3]]
            try await ready(box).text = "Récrit \(isCut)"
            box.pickedDrafts = [rows[1]]
            #expect(box.shownDrafts.map(\.id) == rows)
            try await wait("enregistré") { box.storing.isEmpty && box.unsaved.count == (isCut ? 1 : 0) && box.notice != nil }
            #expect(box.shownDrafts.map(\.id) == rows && box.pickedDrafts == [rows[1]])
        }
    }

    /// Repris aussitôt, avant que Gmail l'ait reçu : c'est le nouveau texte qui revient, une seule fois.
    @Test func backBeforeItIsSaved() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        let rows = box.shownDrafts
        box.pickedDrafts = [rows[0].id]
        try await ready(box).text = "Vite"
        let isBack = OSAllocatedUnfairLock(initialState: false)
        transport.meanwhile = { request in
            guard request.method == .put, isBack.withLock({ was in defer { was = true }; return !was }) else { return }
            await MainActor.run {
                box.step(-1)
                // Il se relit déjà pendant que Gmail le reçoit.
                guard case .saving(let shown)? = box.openDraft?.state else { Issue.record("il devrait s'enregistrer"); return }
                #expect(shown.text == "Vite" && box.composers.isEmpty)
            }
        }
        box.step(1)
        try await wait("revenu") { isBack.withLock { $0 } && box.storing.isEmpty }
        #expect(try await ready(box).text == "Vite")
        #expect(box.composers.count == 1 && Set(box.shownDrafts.map(\.id)).count == rows.count && box.shownDrafts.count == rows.count)
    }

    /// Une liste demandée avant l'enregistrement, et arrivée après, ne ramène pas l'ancien texte.
    @Test func lateListIsIgnored() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        let id = box.shownDrafts[0].id
        box.pickedDrafts = [id]
        let model = try await ready(box)
        nonisolated(unsafe) var isFirst = true
        transport.meanwhile = { request in
            guard isFirst, request.method == .get, request.path.last == "drafts" else { return }
            isFirst = false
            // Gmail a déjà répondu : la réponse est en route quand on enregistre.
            await MainActor.run { model.text = "Le nouveau" }
            await model.close()
        }
        await box.loadDrafts()
        #expect(!isFirst && box.shownDrafts.first { $0.id == id }?.message.snippet == "Le nouveau" && box.draftsStatus == .ready)
        box.pickedDrafts = [id]
        #expect(try await ready(box).text == "Le nouveau")
    }

    /// Né sur ce Mac, il reçoit son nom Gmail pendant qu'on le regarde : il reste à l'écran.
    @Test func namedWhileShown() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        transport.isCut = true
        let model = try #require(box.composers[box.compose(to: [Address(email: "zoe@neuf.example")], subject: "Neuf")])
        model.text = "Né hors connexion"
        await model.close()
        let row = box.shownDrafts[0].id
        transport.isCut = false
        nonisolated(unsafe) var isPicked = false, isNamed = false
        transport.meanwhile = { request in
            await MainActor.run {
                if request.method == .post, !isPicked { isPicked = true; box.pickedDrafts = [row] }
                // Relu sous son nouveau nom, il n'a pas quitté l'écran.
                else if request.method == .get, isPicked, !isNamed, box.openDraft?.id != row { isNamed = true } else { return }
                if case .saving(let shown)? = box.openDraft?.state { #expect(shown.text == "Né hors connexion") } else { Issue.record("son texte a disparu, renommé : \(isNamed)") }
            }
        }
        box.storeUnsaved()
        try await wait("son nom") { isNamed && box.storing.isEmpty }
        #expect(try await ready(box).text == "Né hors connexion" && box.pickedDrafts == [box.openDraft?.id] && box.openDraft?.row.isKept == false)
    }

    @Test func manyAtOnce() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        let rows = box.shownDrafts.map(\.id)
        box.pickedDrafts = Set(rows)
        #expect(box.openDraft == nil && box.pickedRows.map(\.id) == rows)
        box.delete(box.pickedRows)
        #expect(box.shownDrafts.isEmpty && box.draftCount == 0 && box.pickedDrafts.isEmpty && box.notice?.text == "\(rows.count) brouillons supprimés")
        box.runNoticeAction()
        #expect(box.shownDrafts.map(\.id) == rows && box.discarding.isEmpty && box.draftCount == rows.count)
        // Un seul reste : les autres partent pour de bon, une fois le délai passé.
        box.discardDelay = .milliseconds(20)
        box.delete(Array(box.shownDrafts.dropLast()))
        try await wait("effacés") { box.discarding.isEmpty }
        #expect(box.shownDrafts.map(\.id) == [rows.last!] && box.draftCount == 1)
        #expect(try await box.api.drafts(page: nil).drafts.map(\.id) == [rows.last!])
    }

    /// J et K, Maj étend, et la ligne suivante prend la place de celle qu'on supprime.
    @Test func keysAndTheNextOne() async throws {
        let box = try await drafting()
        let rows = box.shownDrafts.map(\.id)
        box.step(1)
        #expect(box.pickedDrafts == [rows[0]])
        box.step(1, extending: true)
        #expect(box.pickedDrafts == [rows[0], rows[1]] && box.openDraft == nil)
        box.pickedDrafts = [rows[1]]
        let model = try await ready(box)
        model.text = "Changé puis jeté"
        box.delete(box.pickedRows)
        #expect(box.pickedDrafts == [rows[2]] && box.openDraft?.id == rows[2] && box.notice?.text == "Brouillon supprimé")
        // Annulé : il revient avec ce qu'on y avait écrit.
        box.runNoticeAction()
        #expect(box.pickedDrafts == [rows[1]] && box.shownDrafts.map(\.id) == rows)
        #expect(try await ready(box).text == "Changé puis jeté")
    }

    @Test func sendingStaysInTheList() async throws {
        let box = try await drafting()
        box.preferences.undoSeconds = 30
        let rows = box.shownDrafts.map(\.id)
        box.pickedDrafts = [rows[1]]
        #expect(try await ready(box).send())
        // Rien ne s'ouvre à la place : un second ⌘↩ n'enverrait pas le suivant.
        #expect(box.view == "DRAFT" && box.openKey == nil && box.openDraft == nil && box.pickedDrafts.isEmpty && box.outbox.count == 1)
        #expect(!box.shownDrafts.map(\.id).contains(rows[1]) && box.notice?.text == "Message envoyé")
        box.runNoticeAction()
        #expect(box.outbox.isEmpty && box.pickedDrafts == [rows[1]] && box.shownDrafts.map(\.id) == rows)
        #expect(try await ready(box).text == "Texte 2" && box.draftCount == rows.count)
        // Parti pour de bon : le compteur baisse tout de suite, et ne remonte pas.
        box.preferences.undoSeconds = 0
        #expect(try await ready(box).send() && box.draftCount == rows.count - 1)
        try await wait("parti") { box.outbox.isEmpty }
        #expect(box.draftCount == rows.count - 1 && !box.shownDrafts.map(\.id).contains(rows[1]))
    }

    /// Sans réseau : le texte récrit garde sa ligne, et le relire sans y toucher ne change rien à la liste.
    @Test func offline() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        let rows = box.shownDrafts.map(\.id)
        box.pickedDrafts = [rows[1]]
        let model = try await ready(box)
        transport.isCut = true
        model.text = "Loin du réseau"
        box.close()
        try await wait("gardé") { box.storing.isEmpty && box.unsaved.count == 1 && box.notice != nil }
        let kept = box.shownDrafts.map(\.id)
        #expect(kept == rows && box.shownDrafts[1].isKept)
        box.pickedDrafts = [rows[1]]
        #expect(try await ready(box).isSaved)
        box.close()
        #expect(box.shownDrafts.map(\.id) == kept && box.unsaved.count == 1)
        // Lu avec la liste, il s'ouvre même sans réseau.
        box.pickedDrafts = [rows[2]]
        #expect(try await ready(box).text == "Texte 1")
        box.close()
        // Jamais lu, sans réseau : on le dit, et « Réessayer » le trouve au retour.
        box.readDrafts = [:]
        box.pickedDrafts = [rows[2]]
        try await wait("échec") { if case .failed = box.openDraft?.state { true } else { false } }
        transport.isCut = false
        box.readOpenDraft()
        #expect(try await ready(box).text == "Texte 1")
    }

    /// Ce que ce Mac gardait change de nom en arrivant chez Gmail : choisi, il le reste.
    @Test func renamedWhilePicked() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        transport.isCut = true
        let model = try #require(box.composers[box.compose(to: [Address(email: "zoe@neuf.example")], subject: "Neuf")])
        model.text = "Né hors connexion"
        await model.close()
        let rows = box.shownDrafts.map(\.id)
        #expect(rows[0].hasPrefix(Unsaved.mark))
        box.pickedDrafts = [rows[0], rows[1]]
        transport.isCut = false
        box.storeUnsaved()
        try await wait("chez Gmail") { box.unsaved.isEmpty && box.storing.isEmpty }
        #expect(box.pickedRows.count == 2 && box.pickedRows.contains { $0.message.subject == "Neuf" } && !box.pickedDrafts.contains(rows[0]))
    }

    /// Enregistrer relit la première page ; les suivantes, déjà dépliées, restent. Revenir au dossier repart du début.
    @Test func pagesStayOpen() async throws {
        let box = try await drafting(Flaky(), 24)
        #expect(box.shownDrafts.count == 20 && box.draftsNext != nil)
        await box.loadMoreDrafts()
        let all = box.shownDrafts.map(\.id)
        #expect(all.count == 25 && Set(all).count == 25)
        await box.loadDrafts()
        #expect(box.shownDrafts.map(\.id) == all && box.draftsNext == nil)
        await box.refresh()
        #expect(box.shownDrafts.count == 20 && box.draftsNext != nil)
    }

    /// Une fenêtre et le volet ne portent jamais deux fois le même texte.
    @Test func oneTextInItsWindow() async throws {
        let box = try await drafting()
        let rows = box.shownDrafts
        box.pickedDrafts = [rows[0].id]
        let model = try await ready(box)
        model.text = "En fenêtre"
        #expect(await box.compose(draft: rows[0].id) == model.id && box.composers.count == 1)
        guard case .elsewhere = box.openDraft?.state else { Issue.record("il devrait être dans sa fenêtre"); return }
        // On passe à un autre : sa fenêtre n'a pas à se refermer.
        box.pickedDrafts = [rows[1].id]
        #expect(!model.isDone && box.composers[model.id] != nil)
        box.pickedDrafts = [rows[0].id]
        await model.close()
        #expect(try await ready(box).text == "En fenêtre")
        // Demandé deux fois pendant la lecture : un seul des deux l'emporte.
        box.pickedDrafts = [rows[2].id]
        let window = await box.compose(draft: rows[2].id)
        try await wait { box.openDraft?.model != nil }
        #expect(box.composers.count == 1 && box.openDraft?.model?.id == window)
    }

    /// Récrit au téléphone pendant qu'on le regarde ici : la nouvelle version s'affiche. Commencé ici, on n'y touche pas.
    @Test func rewrittenElsewhere() async throws {
        let box = try await drafting()
        let id = box.shownDrafts[0].id
        box.pickedDrafts = [id]
        _ = try await ready(box)
        var out = Outgoing()
        (out.to, out.text) = ([Address(email: "p3@neuf.example")], "Du téléphone")
        _ = try await box.api.saveDraft(out, files: [], id: id)
        await box.loadDrafts()
        #expect(try await ready(box).text == "Du téléphone")
        try await ready(box).text = "Le mien"
        out.text = "Encore du téléphone"
        _ = try await box.api.saveDraft(out, files: [], id: id)
        await box.loadDrafts()
        #expect(try await ready(box).text == "Le mien" && box.pickedDrafts == [id])
    }

    @Test func backButton() async throws {
        let box = try await drafting()
        let rows = box.shownDrafts.map(\.id)
        var trail = Trail()
        func see() { if let place = box.place { trail.visit(place, alone: false) } }
        see()
        for id in [rows[0], rows[1]] { box.pickedDrafts = [id]; _ = try await ready(box); see() }
        #expect(trail.move(-1, box.revisit) && box.pickedDrafts == [rows[0]] && box.openDraft?.id == rows[0])
        #expect(trail.move(1, box.revisit) && box.pickedDrafts == [rows[1]])
    }

    /* --- Pendant « Envoi… », le temps de relire les fichiers du brouillon --- */

    /// Envoie le premier brouillon, avec un fichier à relire, et fait `act` pendant ce temps.
    private func sending(_ box: Mailbox, _ transport: Flaky, _ act: @escaping @MainActor @Sendable () -> Void) async throws -> (model: ComposeModel, sent: Bool) {
        box.preferences.undoSeconds = 30
        let model = try await ready(box)
        let files = try await box.api.messages(box.summaries.values.flatMap(\.messages).map(\.id), priority: .action).flatMap(\.attachments)
        model.kept = Array(files.prefix(2))
        try #require(model.kept.count == 2)
        nonisolated(unsafe) var isFirst = true
        transport.meanwhile = { request in
            guard request.path.contains("attachments"), isFirst else { return }
            isFirst = false
            await MainActor.run { #expect(model.isBusy); act() }
        }
        return (model, await model.send())
    }

    @Test func deletedWhileSending() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        let rows = box.shownDrafts
        box.pickedDrafts = [rows[0].id]
        let (_, sent) = try await sending(box, transport) { box.pickedDrafts = [rows[1].id]; box.delete([rows[0]]) }
        #expect(!sent && box.outbox.isEmpty && !box.shownDrafts.map(\.id).contains(rows[0].id) && box.pickedDrafts == [rows[1].id])
        #expect(try await ready(box).text == "Texte 2")
        #expect(box.composers.count == 1 && !transport.writes.contains { $0.hasSuffix("send") })
        box.undoLast()
        #expect(Set(box.shownDrafts.map(\.id)) == Set(rows.map(\.id)))
    }

    /// Le réseau tombe après qu'on est passé au suivant : on ne le croit pas parti.
    @Test func failedOnceLeft() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        let rows = box.shownDrafts
        box.pickedDrafts = [rows[0].id]
        let (_, sent) = try await sending(box, transport) { box.pickedDrafts = [rows[1].id]; transport.isCut = true }
        #expect(!sent && box.outbox.isEmpty && box.unsaved.count == 1)
        #expect(box.notice?.text.hasPrefix("Ton message n’est pas parti.") == true && box.notice?.action == "Rouvrir")
        box.runNoticeAction()
        #expect(box.pickedDrafts == [rows[0].id])
        #expect(try await ready(box).text == "Texte 3")
    }

    /// Quitté puis repris : aucune copie ne traîne, et il part une seule fois.
    @Test func backWhileSending() async throws {
        let transport = Flaky(), box = try await drafting(transport)
        let rows = box.shownDrafts
        box.pickedDrafts = [rows[0].id]
        let (model, sent) = try await sending(box, transport) {
            box.pickedDrafts = [rows[1].id]
            #expect(box.unsaved.count == 1)
            box.pickedDrafts = [rows[0].id]
            #expect(box.unsaved.isEmpty)
        }
        #expect(sent && model.isDone && box.outbox.count == 1 && box.unsaved.isEmpty && box.openDraft == nil && box.pickedDrafts.isEmpty)
        await box.saved()
        #expect(await box.library.unsaved().isEmpty)
    }

    /// Pli s'arrête net au milieu d'une phrase : elle est encore là au retour.
    @Test func survivesACrash() async throws {
        let transport = Flaky(), place = Place(), box = try await drafting(transport, library: place.library)
        let id = box.shownDrafts[0].id
        box.pickedDrafts = [id]
        let model = try await ready(box)
        model.backUp()
        await box.saved()
        #expect(await place.library.unsaved().isEmpty)
        model.text = "Au milieu d’une phr"
        model.backUp()
        await box.saved()
        #expect(await place.library.unsaved().map(\.input.text) == ["Au milieu d’une phr"] && box.unsaved.isEmpty)
        // Rangé normalement, il n'en reste pas deux.
        await model.close()
        await box.saved()
        #expect(await place.library.unsaved().isEmpty)
        #expect(box.drafts.filter { $0.message.snippet == "Au milieu d’une phr" }.count == 1)
    }
}
