import PliKit
import SwiftUI
import UIKit

extension Place {
    static let all: [Place] = [.home, .inbox, .todos, .people, .search]
    var title: String { switch self { case .home: "Accueil"; case .inbox: "Inbox"; case .todos: "À faire"; case .people: "Contacts"; case .search: "Recherche" } }
    func symbol(_ isOn: Bool) -> String {
        switch self { case .home: isOn ? "house.fill" : "house"; case .inbox: isOn ? "tray.fill" : "tray"; case .todos: "checklist"; case .people: isOn ? "person.2.fill" : "person.2"; case .search: "magnifyingglass" }
    }
}

/// Le bas d'un onglet : l'avis de la dernière action, puis une seule ligne fine, où aller à gauche et quoi faire à droite.
/// Celle du système est plus haute, écrit le nom de chaque onglet et ne se règle pas.
struct Footed: ViewModifier {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var place: Place

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    NoticeBar(box: box)
                    if place == .inbox, let picked = app.picked { PickBar(box: box, picked: picked) }
                    // Le clavier prend sa place le temps de chercher.
                    else if !app.isSeeking { BottomBar(box: box) }
                }
                .padding(.bottom, app.isSeeking ? 10 : 0).frame(maxWidth: .infinity)
                // La liste s'efface avant d'arriver dessous : rien ne se lit à travers.
                .background { LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .init(x: 0.5, y: 0.6)).padding(.top, -26).ignoresSafeArea(edges: .bottom).allowsHitTesting(false).opacity(app.isSeeking ? 0 : 1) }
            }
            // Le titre tient sur la ligne des boutons : la liste commence juste dessous.
            .toolbarTitleDisplayMode(.inlineLarge).toolbarVisibility(.hidden, for: .tabBar)
    }
}

/// Une icône en haut d'un onglet : la mesure de celles du bas, sans rond derrière.
struct TopIcon: View {
    var title, symbol: String
    init(_ title: String, _ symbol: String) { (self.title, self.symbol) = (title, symbol) }
    var body: some View { Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.primary).frame(width: 30, height: 44).contentShape(.rect).accessibilityLabel(title).accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) } }
}

struct BottomBar: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 0) { ForEach(Place.all, id: \.self) { tab($0) } }
                    .padding(.horizontal, 3).glassEffect(.regular, in: .capsule).accessibilityElement(children: .contain).accessibilityAddTraits(.isTabBar)
                Spacer(minLength: 0)
                deeds
            }
        }.padding(.horizontal, 16).frame(maxWidth: 560)
    }

    private func tab(_ place: Place) -> some View {
        let isOn = app.place == place, count = count(place)
        return Button { if isOn { Self.toTop() } else { app.place = place } } label: {
            Image(systemName: place.symbol(isOn)).font(.system(size: place == .people ? 15 : 17, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? Theme.primary : Theme.muted)
                .frame(width: 36, height: 36).background(isOn ? Theme.accent : .clear, in: .circle)
                .overlay(alignment: .topTrailing) { if count > 0 { Dot(count: count).offset(x: 3, y: -1) } }
                .frame(maxWidth: 48, minHeight: 46).contentShape(.rect)
        }
        .buttonStyle(.press).accessibilityLabel(place.title).accessibilityValue(count == 0 ? "" : place == .inbox ? plural(count, "non lu", "non lus") : plural(count, "tâche à faire", "tâches à faire")).accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(place.title, systemImage: place.symbol(true)) }
    }
    private func count(_ place: Place) -> Int { switch place { case .inbox: box.unread(Folder.inbox.rawValue); case .todos: box.dueTodos.count; default: 0 } }

    /// Ce qu'on fait le plus souvent d'ici. Le jaune va à celui qui écrit.
    @ViewBuilder private var deeds: some View {
        if app.place == .home || app.place == .inbox && box.view == Folder.inbox.rawValue && box.shelf == .people, box.toSort.count > 0 {
            RoundDeed(title: "Faire le tri", symbol: "rectangle.stack") { app.sort() }.accessibilityValue(box.toSort.more ? "Plus de \(box.toSort.count)" : "\(box.toSort.count)")
        }
        if app.place == .todos { RoundDeed(title: "Nouvelle tâche", symbol: "plus", isMain: true) { app.note() } }
        else { RoundDeed(title: "Nouveau message", symbol: "square.and.pencil", isMain: true) { app.write() } }
    }

    /// Toucher l'onglet où l'on est déjà remonte tout en haut, comme partout sur l'iPhone.
    private static func toTop() {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        var view = window.hitTest(CGPoint(x: window.bounds.midX, y: window.bounds.midY), with: nil)
        while let now = view {
            if let list = now as? UIScrollView, list.contentSize.height > list.bounds.height { return list.setContentOffset(CGPoint(x: list.contentOffset.x, y: -list.adjustedContentInset.top), animated: !UIAccessibility.isReduceMotionEnabled) }
            view = now.superview
        }
    }

    /// Combien attendent là. Petit, il se lit encore ; l'icône reste visible.
    private struct Dot: View {
        var count: Int
        var body: some View {
            Text(count > 99 ? "99+" : "\(count)").font(.custom("WixMadeforText-Regular", fixedSize: 10.5).weight(.bold)).monospacedDigit().foregroundStyle(Theme.onSignal)
                .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16).background(Theme.signal, in: .capsule).overlay { Capsule().strokeBorder(Theme.signalEdge) }.fixedSize().accessibilityHidden(true)
        }
    }
}

/// Un rond sous le pouce, sans texte. Le jaune va à celui qui écrit, un seul par écran.
struct RoundDeed: View {
    var title: String
    var symbol: String
    var isMain = false
    var run: () -> Void

    var body: some View {
        Button(action: run) { Image(systemName: symbol).font(.system(size: 17, weight: isMain ? .semibold : .medium)).foregroundStyle(isMain ? Theme.onSignal : Theme.foreground).frame(width: 46, height: 46).contentShape(.circle) }
            .buttonStyle(.plain).glassEffect(isMain ? .regular.tint(Theme.signal).interactive() : .regular.interactive(), in: .circle)
            .accessibilityLabel(title).accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}
