import PliKit
import SwiftUI

/// L'habillage d'un onglet : la barre latérale et le titre en haut ; en bas l'avis de la dernière action, le tri, et le dock.
struct Footed: ViewModifier {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var place: Place
    /// Un iPhone à bouton n'a pas de bande libre en bas, où le dock descend un peu.
    @State private var hasRoom = true

    func body(content: Content) -> some View {
        page(content)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                VStack(spacing: 10) {
                    if !app.showsSide && !app.isSorting { NoticeBar(box: box).frame(maxWidth: .infinity).opacity(isUnderGlass ? 0 : 1) }
                    if isPicking { ReachBar(box: box); PickBar(box: box) }
                    // Le clavier prend sa place le temps de chercher.
                    else if !app.isSeeking {
                        // Sous le verre d'une feuille, ses couleurs feraient des taches.
                        Dock(box: box).opacity(isUnderGlass ? 0 : 1).animation(.easeOut(duration: 0.2), value: app.panel)
                    }
                }.padding(.bottom, app.isSeeking ? 10 : hasRoom ? -8 : 8)
            }
            .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.bottom > 0 } action: { hasRoom = $0 }
            .toolbarVisibility(.hidden, for: .tabBar)
    }

    @ViewBuilder private func page(_ content: Content) -> some View {
        if place == .inbox || place == .people {
            content.toolbarVisibility(.hidden, for: .navigationBar)
        } else {
            content.fadesUnderTop(Theme.chat)
                .navigationTitle(place.title).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if place == .todos {
                            Button { app.place = .home } label: { TopIcon("Retour à Aujourd’hui", "chevron.left") }
                        } else { Button { app.showsSide = true } label: { MenuIcon() } }
                    }
                    ToolbarItem(placement: .topBarLeading) { TopTitle(title: place.title).fixedSize() }.sharedBackgroundVisibility(.hidden)
                }
        }
    }
    private var isUnderGlass: Bool { app.panel?.isGlass == true || app.planning != nil || app.postpones }
    private var isPicking: Bool { place == .inbox && app.isPicking }
}

/// Les boutons restent attachés à la liste pendant le retour d’une discussion.
/// Dans la barre système, la transition entre les deux jeux d’icônes les effaçait brièvement.
struct ListHeader<Leading: View, Actions: View>: View {
    var title: String
    @ViewBuilder var leading: Leading
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 12) {
            leading.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
            TopTitle(title: title)
            Spacer(minLength: 0)
            HStack(spacing: 0) { actions }
                .buttonStyle(.press).foregroundStyle(Theme.foreground).lineLimit(1)
                .glassEffect(in: .capsule).layoutPriority(1)
        }
        .padding(.horizontal, 16).padding(.bottom, 10).dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Le titre d'un onglet, à gauche. Un nom long se coupe avant les boutons.
private struct TopTitle: View {
    var title: String
    var body: some View {
        Text(title).font(Font(UIFont.pliDisplay(20))).foregroundStyle(Theme.foreground).lineLimit(1).frame(maxWidth: 210, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}

/// Deux traits, le second plus court : la barre latérale.
struct MenuIcon: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 5.5) { Capsule().frame(width: 18, height: 2.2); Capsule().frame(width: 11.5, height: 2.2) }
            .foregroundStyle(Theme.foreground).frame(width: 24, height: 24, alignment: .center).accessibilityElement().accessibilityLabel("Barre latérale").accessibilityShowsLargeContentViewer { Label("Barre latérale", systemImage: "sidebar.left") }
    }
}

/// Une icône en haut d'un onglet, dans son verre.
struct TopIcon: View {
    var title, symbol: String
    init(_ title: String, _ symbol: String) { (self.title, self.symbol) = (title, symbol) }
    var body: some View { Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.foreground).frame(width: 24, height: 24).accessibilityLabel(title).accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) } }
}
