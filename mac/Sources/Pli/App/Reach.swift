import PliKit
import SwiftUI

/// Choisir toute une liste, pas seulement ce qu'on a fait défiler.
///
/// Les discussions se lisent page par page et se cochent à mesure. Les brouillons se comptent d'un coup, sans se lire : la liste n'en montre alors qu'une partie.
@MainActor @Observable final class Reach {
    enum Stage { case idle, reading, failed, whole }
    private(set) var stage = Stage.idle
    /// Tous les brouillons, une fois comptés.
    private var every: Set<String> = []
    @ObservationIgnored private var task: Task<Void, Never>?

    var isReading: Bool { stage == .reading }

    /// Les brouillons choisis, même ceux que la liste n'a pas encore montrés.
    func drafts(in box: Mailbox) -> Set<String> { box.pickedDrafts.intersection(every.union(box.shownDrafts.map(\.id))) }

    /// Tout ce qu'on voit est choisi, et la liste continue.
    func canStart(in box: Mailbox) -> Bool {
        guard !isReading, holdsAllShown(box) else { return false }
        return box.isDraftList ? box.draftsNext != nil && (every.isEmpty || !every.isSubset(of: box.pickedDrafts)) : box.hasMore
    }
    /// Il ne reste rien à choisir : on peut le dire.
    func isWhole(in box: Mailbox) -> Bool { stage == .whole && holdsAllShown(box) && every.isSubset(of: box.pickedDrafts) && (box.isDraftList || !box.hasMore) }
    private func holdsAllShown(_ box: Mailbox) -> Bool {
        if box.isDraftList { return box.pickedDrafts.count > 1 && box.shownDrafts.allSatisfy { box.pickedDrafts.contains($0.id) } }
        return !box.isHome && !box.isDirectory && !box.isTodoList && box.selection.count > 1 && box.shown.allSatisfy { box.selection.contains($0.key) }
    }

    func start(in box: Mailbox) {
        task?.cancel()
        stage = .reading
        task = Task {
            let isWhole = box.isDraftList ? await countDrafts(in: box) : await box.selectThrough()
            guard !Task.isCancelled else { return }
            stage = isWhole ? .whole : .failed
            announce(isWhole ? "Tout est sélectionné : \(box.isDraftList ? plural(drafts(in: box).count, "brouillon") : plural(box.selection.count, "discussion"))." : "La suite ne vient pas.")
        }
    }
    private func countDrafts(in box: Mailbox) async -> Bool {
        let seen = box.pickedDrafts.union(box.shownDrafts.map(\.id))
        guard let all = try? await box.everyDraft(), !Task.isCancelled, box.isDraftList, box.pickedDrafts.count > 1 else { return false }
        // Décoché pendant l'attente : il le reste, sinon il partirait avec les autres.
        let left = Set(seen.subtracting(box.pickedDrafts).map(box.draftName))
        every = all.subtracting(left)
        box.pickedDrafts = every
        return true
    }
    func stop() {
        task?.cancel()
        (task, stage, every) = (nil, .idle, [])
    }
    /// Retirer une ligne ne change rien au reste. En choisir une autre, ou plusieurs, c'est ne plus vouloir tout.
    func follow(_ old: Set<String>, _ new: Set<String>) {
        guard stage != .idle else { return }
        if new.count < 2 || isReading && old.subtracting(new).count > 1 { stop() }
    }
}

/// « Tout sélectionner dans Inbox », puis où en est la lecture.
struct ReachLine: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    let box: Mailbox
    /// Au pied d'une seule colonne, la place manque.
    var short = false

    var body: some View {
        let reach = app.reach
        Group {
            if reach.isReading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini).accessibilityHidden(true)
                    if !short { Text("Lecture de la suite…").foregroundStyle(Theme.muted) }
                    word("Arrêter") { reach.stop() }
                }
            } else if reach.stage == .failed, reach.canStart(in: box) {
                HStack(spacing: 8) {
                    if !short { Text("La suite ne vient pas.").foregroundStyle(Theme.muted) }
                    word("Réessayer") { reach.start(in: box) }
                }
            } else if reach.canStart(in: box) {
                word(short ? "Tout sélectionner" : offer) { reach.start(in: box) }
            } else if reach.isWhole(in: box), !short {
                Text("Toute la liste est sélectionnée.").foregroundStyle(Theme.muted)
            }
        }.font(.pli(13, 500)).lineLimit(1)
    }
    private func word(_ title: String, _ run: @escaping () -> Void) -> some View {
        Button(title, action: run).buttonStyle(.pliWord).font(.pli(13, 600)).foregroundStyle(Theme.primary)
    }
    private var offer: String {
        if box.isDraftList { return box.draftCount > box.shownDrafts.count ? "Sélectionner les \(box.draftCount) brouillons" : "Sélectionner tous les brouillons" }
        return box.isSearching || !box.criteria.isEmpty ? "Sélectionner tous les résultats" : "Tout sélectionner dans \(box.title)"
    }
}
