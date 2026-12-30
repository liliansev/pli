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

    private var shelves: some View {
        let kind = box.criteria.kind
        let automatic = box.shelf != .people || (kind != nil && kind != .people && kind != .group)
        let sites = Criteria.Kind.automatic.title
        return ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    pill("Tous", on: !automatic && kind == nil) { show() }
                    pill("Personnes", on: !automatic && kind == .people) { show(.people) }
                    HStack(spacing: 0) {
                        Button { show(.automatic) } label: {
                            Text(automatic ? kind?.title ?? box.shelf.title : sites)
                                .font(.pli(14, 650)).fixedSize().padding(.leading, 14)
                                .frame(minHeight: 36).contentShape(.rect)
                        }.accessibilityAddTraits(automatic ? .isSelected : [])
                        Menu {
                            if kind != .automatic {
                                Button(sites, systemImage: "tray.full") { show(.automatic) }
                            }
                            let extras = box.preferences.splitsInbox ? box.preferences.extraShelves : []
                            let ordered = Shelf.optional.filter(extras.contains) + Shelf.optional.filter { !extras.contains($0) }
                            ForEach(ordered, id: \.self) { side in
                                Button(side.title, systemImage: side.symbol) { show(Criteria.Kind(side)) }
                            }
                            Divider()
                            Button("Faire le ménage", systemImage: "sparkles") { app.panel = .clutter }
                        } label: {
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                                .frame(width: 38, height: 36).contentShape(.rect)
                        }.menuOrder(.fixed).accessibilityLabel("Catégories des sites et applis")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(automatic ? Theme.onPrimary : Theme.foreground.opacity(0.82))
                    .glassEffect(automatic ? .regular.tint(Theme.primary).interactive() : .regular.interactive(), in: .capsule)
                    .frame(minHeight: 44)
                }
            }
        }
        .scrollIndicators(.hidden).scrollClipDisabled().contentMargins(.horizontal, 16, for: .scrollContent)
        .padding(.bottom, 4).dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func pill(_ title: String, on: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(.pli(14, 650)).fixedSize()
                .foregroundStyle(on ? Theme.onPrimary : Theme.foreground.opacity(0.82)).padding(.horizontal, 14).frame(minHeight: 36)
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
    var symbol: String {
        switch self { case .people: "tray.fill"; case .news: "bell.fill"; case .social: "bubble.left.and.bubble.right.fill"; case .promotions: "megaphone.fill"; case .newsletters: "newspaper.fill" }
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
