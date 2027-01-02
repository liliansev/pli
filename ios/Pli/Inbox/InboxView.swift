import PliKit
import SwiftUI

struct InboxView: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox

    var body: some View {
        ConversationList(box: box)
            .navigationTitle(title)
            .fadesUnderTop(Theme.chat, full: 0.8)
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    ListHeader(title: title) {
                        if !app.isPicking {
                            Button { app.showsSide = true } label: { MenuIcon().frame(width: 44, height: 44).contentShape(.circle) }
                        }
                    } actions: { actions }
                    if isInbox { shelves }
                    FilterChips(box: box)
                }
            }
            .sensoryFeedback(.selection, trigger: box.criteria.kind)
            .sensoryFeedback(.selection, trigger: box.shelf)
            .onChange(of: "\(box.view) \(box.shelf)") { app.stopPicking() }.onChange(of: box.criteria) { app.stopPicking() }
            // Un nouveau message en tête : ses fichiers se demandent avec lui.
            .task(id: "\(box.shown.first?.last.id ?? "") \(box.isConfirmed) \(box.preferences.ignoresInvitations)") { if isInbox { await box.lookFiles() } }
    }

    private var title: String {
        if let drafts = app.pickedDrafts { return drafts.isEmpty ? "Sélectionner" : plural(drafts.count, "choisi") }
        if let picked = app.picked { let count = box.shown.count { picked[$0.key] != nil }; return count == 0 ? "Sélectionner" : plural(count, "choisie") }
        return box.view == Folder.inbox.rawValue ? Place.inbox.title : box.title
    }

    @ViewBuilder private var actions: some View {
        if app.isPicking {
            let isAll = app.picksAllShown, isDraft = app.pickedDrafts != nil
            Button {
                if isAll { app.pickNone() } else { app.pickShown() }
            } label: {
                Text(isAll ? isDraft ? "Aucun" : "Aucune" : isDraft ? "Tous" : "Toutes")
                    .font(.pli(15, 600)).padding(.horizontal, 14).frame(minHeight: 44).contentShape(.rect)
            }
            Button { app.stopPicking() } label: {
                Text("OK").font(.pli(15, 700)).frame(minWidth: 50, minHeight: 44).contentShape(.rect)
            }
        } else {
            let canSort = isInbox && box.toSort.count > 0
            if box.isOffline {
                if canSort {
                    Label("Hors connexion", systemImage: "wifi.slash").labelStyle(.iconOnly)
                        .font(.pli(15, 600)).foregroundStyle(Theme.muted).frame(width: 44, height: 44)
                } else { OfflineMark().frame(minHeight: 44) }
            } else if box.isElsewhere, !box.shown.isEmpty {
                Button(action: empty) {
                    Text("Vider").font(.pli(15, 600)).padding(.horizontal, 14).frame(minHeight: 44).contentShape(.rect)
                }
            }
            if canSort {
                Button { app.sort() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.stack").accessibilityHidden(true)
                        Text("Trier")
                    }.font(.pli(15, 650)).padding(.horizontal, 16).frame(minHeight: 44).contentShape(.rect)
                }.accessibilityValue(box.toSort.more ? "Plus de \(box.toSort.count)" : "\(box.toSort.count)")
            }
            if box.canFilter {
                let isOn = box.saved == nil ? !box.visibleCriteria.isEmpty : box.isChanged
                Button { app.panel = .filters } label: {
                    TopIcon("Filtrer", isOn ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                        .frame(width: canSort ? 50 : 44, height: 44).contentShape(.rect)
                }.accessibilityValue(isOn ? "Un filtre est en place" : "")
            }
        }
    }

    /// La corbeille ou les spams, effacés de Gmail pour de bon : c'est dit avant.
    private func empty() {
        let isTrash = box.view == Folder.trash.rawValue
        app.ask(isTrash ? "Vider la corbeille ?" : "Supprimer tous les spams ?", app.session.isPresentation ? "Tous les messages de ce dossier seront effacés." : "Tous les messages de ce dossier seront effacés de Gmail. Impossible de revenir en arrière.", isTrash ? "Vider la corbeille" : "Supprimer les spams") { Task { await box.emptyFolder() } }
    }
    private var isInbox: Bool { box.view == Folder.inbox.rawValue }

    /// Dans la boîte unifiée, .people sans filtre correspond à tous les e-mails.
    /// Les filtres de date, de lecture et de libellé survivent au changement de catégorie.
    private func show(_ kind: Criteria.Kind? = nil) {
        let next = box.criteria.with { $0.kind = kind }
        box.setView(Folder.inbox.rawValue)
        box.filter(next)
    }

    /// Les préférences changent l’ordre des raccourcis, jamais leur présence.
    private var shelves: some View {
        let selected = box.criteria.kind ?? (box.shelf == .people ? nil : Criteria.Kind(box.shelf))
        let priorities = box.preferences.splitsInbox ? box.preferences.extraShelves : []
        let categories = Shelf.inboxShortcuts
        let ordered = categories.filter(priorities.contains) + categories.filter { !priorities.contains($0) }
        var kinds = [Criteria.Kind.people] + ordered.map(Criteria.Kind.init)
        // Une discussion rouverte peut venir d’une catégorie sans raccourci.
        if let selected, selected != .automatic, !kinds.contains(selected) { kinds.append(selected) }
        let active = selected?.rawValue ?? "all"

        return ScrollViewReader { reader in
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        pill("Tous", symbol: "tray", on: selected == nil) { show() }.id("all")
                        ForEach(kinds, id: \.rawValue) { kind in
                            pill(kind == .people ? "Personnes" : kind.title, symbol: kind.shelf?.symbol ?? "person.3", on: selected == kind) { show(kind) }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden).scrollClipDisabled().contentMargins(.horizontal, 16, for: .scrollContent)
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 16)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 16)
                }.padding(.vertical, -8)
            }
            .onChange(of: selected, initial: true) { old, now in
                // Ne pas laisser un ancien filtre actif sans pastille pour le signaler.
                if now == .automatic, isInbox { show(); return }
                if old == now { reader.scrollTo(active) }
                else { withMotion { reader.scrollTo(active) } }
            }
            .onChange(of: ordered) { reader.scrollTo(active) }
        }
        .padding(.bottom, 4).dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func pill(_ title: String, symbol: String, on: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 5) {
                Image(systemName: symbol).symbolVariant(on ? .fill : .none)
                    .font(.system(size: 13, weight: .semibold)).frame(width: 17).accessibilityHidden(true)
                Text(title).font(.pli(14, 650))
            }.fixedSize()
                .foregroundStyle(on ? Theme.onPrimary : Theme.foreground.opacity(0.82)).padding(.horizontal, 10).frame(minHeight: 36)
                .glassEffect(on ? .regular.tint(Theme.primary).interactive() : .regular.interactive(), in: .capsule)
                .frame(minHeight: 44).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension Mailbox {
    /// La catégorie est déjà visible sur sa pastille.
    var visibleCriteria: Criteria {
        view == Folder.inbox.rawValue ? criteria.with { $0.kind = nil } : criteria
    }
}

extension Shelf {
    static let inboxShortcuts: [Shelf] = [.newsletters, .promotions, .social]

    var symbol: String {
        switch self { case .people: "person.2"; case .news: "bell"; case .social: "bubble.left.and.bubble.right"; case .promotions: "megaphone"; case .newsletters: "newspaper" }
    }
}

extension Folder {
    var symbol: String {
        switch self {
        case .inbox: "tray"; case .todos: "checklist"; case .contacts: "person.2"; case .starred: "star"; case .sent: "paperplane"
        case .draft: "doc.text"; case .archive: "archivebox"; case .spam: "exclamationmark.shield"; case .trash: "trash"
        }
    }
}

struct OfflineMark: View {
    var body: some View { Label("Hors connexion", systemImage: "wifi.slash").labelStyle(.titleAndIcon).font(.pli(12, 600)).foregroundStyle(Theme.muted).fixedSize().padding(.horizontal, 6) }
}
