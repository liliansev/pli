import PliKit
import SwiftUI

/// Les messages commencés, les plus récents en tête. Toucher rouvre là où on en était.
struct DraftRows: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    /// Celui que Gmail est en train de rendre.
    @State private var opening: String?
    @State private var isReadingMore = false

    var body: some View {
        let drafts = box.shownDrafts
        if drafts.isEmpty { empty.plainRow() }
        ForEach(drafts) { draft in
            Button { open(draft) } label: { row(draft) }.buttonStyle(.row).plainRow()
                .swipeActions(edge: .trailing, allowsFullSwipe: true) { Button("Supprimer", systemImage: "trash") { box.delete([draft]) }.tint(Theme.swipeDanger) }
                .contextMenu { Button("Supprimer le brouillon", systemImage: "trash", role: .destructive) { box.delete([draft]) }.tint(.red) }
        }
        if box.draftsNext != nil {
            Button(isReadingMore ? "Chargement…" : "Voir les plus anciens") { isReadingMore = true; Task { await box.loadMoreDrafts(); isReadingMore = false } }
                .buttonStyle(.pli()).disabled(isReadingMore).frame(maxWidth: .infinity).padding(.vertical, 20).plainRow()
        }
    }

    @ViewBuilder private var empty: some View {
        switch box.draftsStatus {
        case .loading: RowSkeletons()
        case .failed(let text): EmptyState(title: "Les brouillons ne se chargent pas", text: text, action: "Réessayer") { Task { await box.refresh() } }.padding(.top, 90)
        case .ready: EmptyState(title: "Aucun brouillon", text: "Un message fermé avant d’être envoyé se retrouve ici.").padding(.top, 90)
        }
    }

    private func open(_ draft: DraftSummary) {
        guard opening == nil else { return }
        opening = draft.id
        Task {
            if let id = await box.compose(draft: draft.id) {
                // Partie voir autre chose entre-temps, la personne ne voit pas surgir un brouillon.
                if box.isDraftList, app.place == .inbox, app.opened == nil { app.composing = id } else { await box.composers[id]?.close() }
            }
            opening = nil
        }
    }

    private func row(_ draft: DraftSummary) -> some View {
        let message = draft.message, people = message.to + message.cc
        let bare = stripSubjectPrefix(message.subject)
        // Les mêmes tailles et le même air qu'une discussion d'Inbox.
        return HStack(alignment: .top, spacing: 12) {
            Avatar(kind: people.count > 1 ? .group : .person, people: people.isEmpty ? [Address(name: box.me.name, email: box.me.email)] : people, size: 42).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                RowHead { Text(people.isEmpty ? "Sans destinataire" : people.map(displayName).joined(separator: ", ")).font(.pli(15, 600)) } detail: {
                    // Gmail met parfois une seconde à rendre le texte : la ligne touchée le dit.
                    if opening == draft.id { ProgressView().controlSize(.small) }
                    else { Text(Dates.list(message.date)).font(.pli(12)).monospacedDigit().foregroundStyle(Theme.muted) }
                }
                Text(bare.isEmpty ? "Sans objet" : bare).font(.pli(14))
                Text(message.snippet.isEmpty ? "Rien d’écrit" : message.snippet).font(.pli(14)).foregroundStyle(Theme.muted)
            }.lineLimit(1)
        }
        .padding(.vertical, 9).padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
