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
        if drafts.isEmpty { if box.draftsStatus == .loading { Section { RowSkeletons().cardRow() } } else { empty.plainRow() } }
        Section { ForEach(drafts) { draft in
            let isPicked = app.pickedDrafts?.contains(draft.id)
            Button { if isPicked == nil { open(draft) } else { pick(draft) } } label: { row(draft, isPicked) }.buttonStyle(.row)
                .background { if isPicked == true { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.selection.opacity(0.6)).padding(.horizontal, 6).padding(.vertical, 1.5) } }
                // Toucher l'avatar commence une sélection, comme dans Inbox.
                .overlay(alignment: .topLeading) { Button { pick(draft) } label: { Color.clear.frame(width: 62, height: 68).contentShape(.rect) }.buttonStyle(.plain).accessibilityHidden(true) }
                .accessibilityActions { Button("Sélectionner") { pick(draft) } }.accessibilityAddTraits(isPicked == true ? .isSelected : [])
                .cardRow(isFirst: draft.id == drafts.first?.id, isLast: draft.id == drafts.last?.id)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) { Button("Supprimer", systemImage: "trash") { delete(draft) }.tint(Theme.swipeDanger) }
                .contextMenu {
                    Button("Sélectionner", systemImage: "checkmark.circle") { app.pickedDrafts = (app.pickedDrafts ?? []).union([draft.id]) }
                    Section { Button("Supprimer", systemImage: "trash", role: .destructive) { delete(draft) }.tint(.red) }
                }
        } }
        if box.draftsNext != nil {
            Section { Button(isReadingMore ? "Chargement…" : "Voir les plus anciens") { isReadingMore = true; Task { await box.loadMoreDrafts(); isReadingMore = false } }
                .buttonStyle(.pli()).disabled(isReadingMore).frame(maxWidth: .infinity).padding(.vertical, 20).plainRow() }
        }
    }

    @ViewBuilder private var empty: some View {
        switch box.draftsStatus {
        case .loading: EmptyView()
        case .failed(let text): EmptyState(title: "Les brouillons ne se chargent pas", text: text, action: "Réessayer") { Task { await box.refresh() } }.padding(.top, 90)
        case .ready: EmptyState(title: "Aucun brouillon", text: "Un message fermé avant d’être envoyé se retrouve ici.").padding(.top, 90)
        }
    }

    /// Supprimé tout seul, il ne compte plus parmi ceux qu'on a cochés.
    private func delete(_ draft: DraftSummary) { app.pickedDrafts?.remove(draft.id); box.delete([draft]) }
    private func pick(_ draft: DraftSummary) { app.pickedDrafts = (app.pickedDrafts ?? []).symmetricDifference([draft.id]) }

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

    private func row(_ draft: DraftSummary, _ isPicked: Bool?) -> some View {
        let message = draft.message, people = message.to + message.cc
        let bare = stripSubjectPrefix(message.subject)
        // Les mêmes tailles et le même air qu'une discussion d'Inbox.
        return HStack(alignment: .top, spacing: 12) {
            Group {
                if let isPicked { PickMark(isOn: isPicked) } else { Avatar(kind: people.count > 1 ? .group : .person, people: people.isEmpty ? [Address(name: box.me.name, email: box.me.email)] : people, size: 42, ring: Theme.raised) }
            }.padding(.top, 2)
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
        .padding(.vertical, 9).padding(.horizontal, 14).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
