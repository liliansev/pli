import PliKit
import SwiftUI

/// L'habillage d'un onglet : la barre latérale et le titre en haut ; en bas l'avis de la dernière action, le tri, et le dock.
struct Footed: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    var place: Place
    /// Un iPhone à bouton n'a pas de bande libre en bas, où le dock descend un peu.
    @State private var hasRoom = true

    func body(content: Content) -> some View {
        // Inbox pose le sien sous ses pastilles.
        content.fadesUnderTop(place == .inbox ? .clear : Theme.background)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                VStack(spacing: 10) {
                    // L'avis se pose à côté du rond, pas au-dessus : deux étages cachaient la moitié de la liste.
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 10)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 0))
                    layout {
                        // Barre latérale ouverte, c'est elle qui le dit.
                        if !app.showsSide { NoticeBar(box: box).frame(maxWidth: .infinity).opacity(isUnderGlass ? 0 : 1) } else { Spacer(minLength: 0) }
                        if !isPicking, !app.isSeeking, sorts, box.toSort.count > 0 {
                            FloatingButton(title: "Faire le tri", symbol: "rectangle.stack") { app.sort() }.accessibilityValue(box.toSort.more ? "Plus de \(box.toSort.count)" : "\(box.toSort.count)").padding(.trailing, 16)
                        }
                    }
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
            // Le titre du système se recentre en défilant : celui-ci reste à côté du bouton.
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
            .toolbar {
                if !isPicking { ToolbarItem(placement: .topBarLeading) { Button { app.showsSide = true } label: { MenuIcon() } } }
                ToolbarItem(placement: .topBarLeading) { TopTitle(title: title) }.sharedBackgroundVisibility(.hidden)
            }
    }
    private var isUnderGlass: Bool { app.panel?.isGlass == true || app.planning != nil || app.postpones }
    private var title: String {
        guard place == .inbox else { return place.title }
        if let drafts = app.pickedDrafts { return drafts.isEmpty ? "Sélectionner" : plural(drafts.count, "choisi") }
        if let picked = app.picked { let count = box.shown.count { picked[$0.key] != nil }; return count == 0 ? "Sélectionner" : plural(count, "choisie") }
        return box.view == Folder.inbox.rawValue ? place.title : box.title
    }
    private var isPicking: Bool { place == .inbox && app.isPicking }
    private var sorts: Bool { place == .home || place == .inbox && box.view == Folder.inbox.rawValue && box.shelf == .people }
}

/// Le titre d'un onglet, à gauche. Un nom long se coupe avant les boutons.
private struct TopTitle: View {
    var title: String
    var body: some View {
        Text(title).font(UIFont.pliDisplay(20).map { Font($0) } ?? .pliDisplay(20)).foregroundStyle(Theme.foreground).lineLimit(1).frame(maxWidth: 210, alignment: .leading).fixedSize().accessibilityAddTraits(.isHeader)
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
