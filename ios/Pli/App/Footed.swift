import PliKit
import SwiftUI

/// Le bas d'un onglet, au-dessus de la barre du système : l'avis de la dernière action, puis quoi faire d'ici, sous le pouce.
struct Footed: ViewModifier {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var place: Place

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 10) {
                    NoticeBar(box: box)
                    if let picked { PickBar(box: box, picked: picked) } else { deeds }
                }.padding(.bottom, picked != nil || !acts && box.notice == nil ? 0 : 10)
            }
            // Le titre tient sur la ligne des boutons : la liste commence juste dessous. Inbox pose le sien, qui se touche.
            .toolbarTitleDisplayMode(place == .inbox ? .inline : .inlineLarge).toolbarVisibility(picked == nil ? .automatic : .hidden, for: .tabBar)
    }
    private var picked: [String: Conversation]? { place == .inbox ? app.picked : nil }
    /// Contacts et Recherche servent à trouver : rien ne flotte sur leurs listes.
    private var acts: Bool { place != .people && place != .search }
    private var sorts: Bool { place == .home || place == .inbox && box.view == Folder.inbox.rawValue && box.shelf == .people }

    /// Le jaune va à celui qui écrit, un seul par écran.
    @ViewBuilder private var deeds: some View {
        if acts {
            // Deux verres côte à côte : le même reflet pour les deux.
            GlassEffectContainer(spacing: 12) { HStack(spacing: 12) {
                Spacer(minLength: 0)
                if sorts, box.toSort.count > 0 {
                    FloatingButton(title: "Faire le tri", symbol: "rectangle.stack") { app.sort() }.accessibilityValue(box.toSort.more ? "Plus de \(box.toSort.count)" : "\(box.toSort.count)")
                }
                if place == .todos { FloatingButton(title: "Nouvelle tâche", symbol: "plus", isMain: true) { app.note() } }
                else { FloatingButton(title: "Nouveau message", symbol: "square.and.pencil", isMain: true) { app.write() } }
            } }.padding(.horizontal, 16)
        }
    }
}

/// Un rond sous le pouce, sans texte.
struct FloatingButton: View {
    var title: String
    var symbol: String
    var isMain = false
    var run: () -> Void

    var body: some View {
        Button(action: run) { Image(systemName: symbol).font(.system(size: 21, weight: isMain ? .semibold : .medium)).foregroundStyle(isMain ? Theme.onSignal : Theme.foreground).frame(width: 56, height: 56).contentShape(.circle) }
            .buttonStyle(.plain).glassEffect(isMain ? .regular.tint(Theme.signal).interactive() : .regular.interactive(), in: .circle)
            .accessibilityLabel(title).accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}

/// Le titre d'Inbox : le toucher ouvre les dossiers, sauf pendant qu'on choisit. Même place et même lettre que les titres du système.
struct TopTitle: View {
    var title: String
    var run: (() -> Void)?
    var body: some View {
        Button { run?() } label: {
            HStack(spacing: 6) {
                Text(title).font(UIFont.pliDisplay(22).map { Font($0) } ?? .pliDisplay(22)).foregroundStyle(Theme.foreground).lineLimit(1)
                if run != nil { Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted).padding(.top, 3) }
            }.frame(maxWidth: 250, minHeight: 44, alignment: .leading).fixedSize().contentShape(.rect)
        }.buttonStyle(.press).allowsHitTesting(run != nil).accessibilityLabel(title).accessibilityHint(run == nil ? "" : "Ouvre les dossiers et les libellés").accessibilityAddTraits(.isHeader).accessibilityRemoveTraits(run == nil ? .isButton : [])
    }
}

/// Une icône en haut d'un onglet, sans rond derrière.
struct TopIcon: View {
    var title, symbol: String
    init(_ title: String, _ symbol: String) { (self.title, self.symbol) = (title, symbol) }
    var body: some View { Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.primary).frame(width: 30, height: 44).contentShape(.rect).accessibilityLabel(title).accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) } }
}
