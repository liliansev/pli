import PliKit
import SwiftUI

struct InboxView: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox

    var body: some View {
        ConversationList(box: box)
            // Les catégories restent en haut, en verre : la liste passe dessous.
            .fadesUnderTop(Theme.chat, full: 0.8)
            .safeAreaBar(edge: .top, spacing: 0) { VStack(alignment: .leading, spacing: 0) { if isInbox { shelves }; FilterChips(box: box) } }
            .sensoryFeedback(.selection, trigger: box.shelf)
            .onChange(of: "\(box.view) \(box.shelf)") { app.stopPicking() }.onChange(of: box.criteria) { app.stopPicking() }
            // Un nouveau message en tête : ses fichiers se demandent avec lui.
            .task(id: "\(box.shown.first?.last.id ?? "") \(box.isConfirmed) \(box.preferences.ignoresInvitations)") { if isInbox { await box.lookFiles() } }
            .toolbar { if app.isPicking {
                ToolbarItem(placement: .topBarTrailing) {
                    let isAll = app.picksAllShown, isDraft = app.pickedDrafts != nil
                    Button(isAll ? isDraft ? "Aucun" : "Aucune" : isDraft ? "Tous" : "Toutes") { if isAll { app.pickNone() } else { app.pickShown() } }.font(.pli(15, 600))
                }
                ToolbarItem(placement: .topBarTrailing) { Button("OK") { app.stopPicking() }.font(.pli(15, 700)) }
            } else {
                if box.isOffline { ToolbarItem(placement: .topBarTrailing) { OfflineMark() } }
                else if box.isElsewhere, !box.shown.isEmpty { ToolbarItem(placement: .topBarTrailing) { Button("Vider", action: empty).font(.pli(15, 600)) } }
                if box.canFilter {
                    let isOn = box.saved == nil ? !box.criteria.isEmpty : box.isChanged
                    ToolbarItem(placement: .topBarTrailing) { Button { app.panel = .filters } label: { TopIcon("Filtrer", isOn ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease") }.accessibilityValue(isOn ? "Un filtre est en place" : "") }
                }
            } }
    }
    /// La corbeille ou les spams, effacés de Gmail pour de bon : c'est dit avant.
    private func empty() {
        let isTrash = box.view == Folder.trash.rawValue
        app.ask(isTrash ? "Vider la corbeille ?" : "Supprimer tous les spams ?", "Tous les messages de ce dossier seront effacés de Gmail. Impossible de revenir en arrière.", isTrash ? "Vider la corbeille" : "Supprimer les spams") { Task { await box.emptyFolder() } }
    }
    private var isInbox: Bool { box.view == Folder.inbox.rawValue }

    /// Tout Inbox, puis ses catégories. Un point dit qu'un message y attend ; le nombre est pour VoiceOver.
    private var shelves: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(box.preferences.splitsInbox ? [.people] + box.sideShelves : [.people], id: \.self) { side in
                            ShelfPill(side: side, count: box.unread(Folder.inbox.rawValue, side), isOn: box.shelf == side) { box.setView(Folder.inbox.rawValue, side) }.id(side)
                        }
                    }
                }.padding(.top, 2).padding(.bottom, 6)
            }
            .scrollIndicators(.hidden).scrollClipDisabled().contentMargins(.horizontal, 16, for: .scrollContent)
            .onChange(of: box.shelf) { _, side in withMotion(.snappy(duration: 0.3)) { reader.scrollTo(side, anchor: .center) } }
        }.motion(.snappy(duration: 0.25), value: box.shelf)
    }
}

/// Une catégorie d'Inbox : son dessin, son nom, en verre. Celle qu'on regarde prend la couleur du thème.
private struct ShelfPill: View {
    var side: Shelf
    var count: Int
    var isOn: Bool
    var run: () -> Void
    var body: some View {
        Button(action: run) {
            HStack(spacing: 7) {
                Image(systemName: side.symbol).font(.system(size: 14, weight: .semibold))
                    .overlay(alignment: .topTrailing) { if count > 0, !isOn { Circle().fill(Theme.signal).strokeBorder(Theme.signalEdge, lineWidth: 0.5).frame(width: 8, height: 8).offset(x: 4, y: -3) } }
                Text(side == .people ? "Tous les mails" : side.title).font(.pli(14, 650)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(isOn ? Theme.onPrimary : Theme.foreground.opacity(0.82)).padding(.horizontal, 14).frame(minHeight: 38)
            .glassEffect(isOn ? .regular.tint(Theme.primary).interactive() : .regular.interactive(), in: .capsule)
            .padding(.vertical, 3).contentShape(.rect)
        }
        .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.accessibility2).accessibilityValue(count == 0 ? "" : plural(count, "non lu", "non lus")).accessibilityAddTraits(isOn ? .isSelected : [])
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
