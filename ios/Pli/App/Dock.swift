import PliKit
import SwiftUI
import UIKit

extension Place {
    var title: String { switch self { case .home: "Dashboard"; case .inbox: "Inbox"; case .todos: "À faire"; case .people: "Contacts"; case .search: "Recherche" } }
    func symbol(_ isOn: Bool = false) -> String {
        switch self { case .home: isOn ? "square.grid.2x2.fill" : "square.grid.2x2"; case .inbox: isOn ? "tray.fill" : "tray"; case .todos: "checklist"; case .people: isOn ? "person.2.fill" : "person.2"; case .search: "magnifyingglass" }
    }
}

/// Le bas de l'écran, en verre : où l'on est dans une capsule, puis chercher et écrire en ronds. D'après Proton Mail.
/// Contacts et le reste de Gmail sont dans la barre latérale.
struct Dock: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    /// Chaque onglet a son dock, au même endroit : il part de l'onglet quitté, et le choix glisse jusqu'au nouveau.
    @State private var shown: Place?
    static let side: CGFloat = 54

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                DockTabs(box: box, shown: shown, go: go).padding(4).frame(maxWidth: .infinity).frame(height: Self.side).glassEffect(.regular.interactive(), in: .capsule)
                    .accessibilityElement(children: .contain).accessibilityAddTraits(.isTabBar)
                FloatingButton(title: "Recherche", symbol: "magnifyingglass", isOn: app.place == .search) { if app.place == .search { app.seeks = true } else { app.place = .search } }
                if app.place == .todos { FloatingButton(title: "Nouvelle tâche", symbol: "plus", isMain: true) { app.note() } }
                else { FloatingButton(title: "Nouveau message", symbol: "square.and.pencil", isMain: true) { app.write() } }
            }
        }
        .padding(.horizontal, 16).frame(maxWidth: 560).dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onAppear {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { shown = app.left ?? current }
            app.left = nil
            Task { settle() }
        }
        // En changeant d'onglet, c'est l'arrivée du nouveau dock qui fait glisser le choix.
        .onChange(of: current) { if app.left == nil { settle() } }
    }
    /// Un dossier de Gmail n'est plus Inbox : toucher Inbox y ramène.
    private var current: Place? { app.place == .inbox && box.view != Folder.inbox.rawValue ? nil : app.place }
    private func settle() { withAnimation(still ? nil : .snappy(duration: 0.28)) { shown = current } }

    /// Toucher l'onglet où l'on est déjà remonte tout en haut, comme partout sur l'iPhone.
    private func go(_ place: Place) {
        if current == place { return Self.toTop() }
        if app.place == place { box.setView(Folder.inbox.rawValue) } else { app.place = place }
    }
    private static func toTop() {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        var view = window.hitTest(CGPoint(x: window.bounds.midX, y: window.bounds.midY), with: nil)
        while let now = view {
            if let list = now as? UIScrollView, list.contentSize.height + list.adjustedContentInset.top + list.adjustedContentInset.bottom > list.bounds.height { return list.setContentOffset(CGPoint(x: list.contentOffset.x, y: -list.adjustedContentInset.top), animated: !UIAccessibility.isReduceMotionEnabled) }
            view = now.superview
        }
    }
}

/// Les onglets de la capsule. Tout découle de trois nombres, la part de chacun dans le choix : largeurs, noms et fond avancent d'un bloc.
/// Animés chacun de leur côté, les icônes se croisaient.
private struct DockTabs: View, Animatable {
    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(inbox, AnimatablePair(home, todos)) }
        set { (inbox, home, todos) = (newValue.first, newValue.second.first, newValue.second.second) }
    }
    nonisolated(unsafe) private var inbox, home, todos: CGFloat
    private var box: Mailbox
    private var shown: Place?
    private var go: (Place) -> Void
    /// La largeur d'un onglet qu'on ne regarde pas. Celui qu'on regarde prend le reste, et il lui faut 126 points pour « Dashboard ».
    private static func small(_ full: CGFloat) -> CGFloat { min(56, max(44, (full - 126) / 2)) }

    init(box: Mailbox, shown: Place?, go: @escaping (Place) -> Void) {
        (self.box, self.shown, self.go) = (box, shown, go)
        (inbox, home, todos) = (shown == .inbox ? 1 : 0, shown == .home ? 1 : 0, shown == .todos ? 1 : 0)
    }

    var body: some View {
        GeometryReader { space in
            let full = space.size.width, all = min(1, max(0, inbox + home + todos)), small = Self.small(full), wide = max(small, full - 2 * small)
            // Sans choix, dans un dossier par exemple, les trois se partagent la place.
            let width = { (part: CGFloat) in max(0, (1 - all) * full / 3 + all * small + part * (wide - small)) }
            ZStack(alignment: .leading) {
                // Un seul fond, qui va d'un onglet à l'autre.
                Capsule().fill(Theme.primary.opacity(0.11)).frame(width: wide).offset(x: (home + 2 * todos) / max(all, 0.01) * small).opacity(all)
                HStack(spacing: 0) {
                    tab(.inbox, inbox).frame(width: width(inbox))
                    tab(.home, home).frame(width: width(home))
                    tab(.todos, todos).frame(width: width(todos))
                }
            }
        }
    }

    private func tab(_ place: Place, _ part: CGFloat) -> some View {
        let count = switch place { case .inbox: box.unread(Folder.inbox.rawValue); case .todos: box.dueTodos.count; default: 0 }
        return Button { go(place) } label: {
            HStack(spacing: 0) {
                ZStack {
                    Image(systemName: place.symbol()).font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.foreground).opacity(1 - part)
                    Image(systemName: place.symbol(true)).font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.primary).opacity(part)
                }
                .overlay(alignment: .topTrailing) { if count > 0 { UnreadBadge(count: count).scaleEffect(0.86).offset(x: 12, y: -7).opacity(1 - 2 * part) } }
                Partly(part: part) {
                    HStack(spacing: 7) { Text(place.title).font(.pli(15, 700)).foregroundStyle(Theme.primary).lineLimit(1).fixedSize(); if count > 0 { UnreadBadge(count: count) } }.padding(.leading, 7)
                }
                .opacity(2 * part - 1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.capsule).accessibilityHidden(true)
        }
        .buttonStyle(.press).accessibilityElement().accessibilityAddTraits(shown == place ? [.isButton, .isSelected] : .isButton).accessibilityAction { go(place) }
        .accessibilityLabel(place.title).accessibilityValue(count == 0 ? "" : place == .inbox ? plural(count, "non lu", "non lus") : plural(count, "tâche à faire", "tâches à faire"))
        .accessibilityShowsLargeContentViewer { Label(place.title, systemImage: place.symbol(true)) }
    }
}
/// Ne prend qu'une part de sa largeur, sans se serrer.
private struct Partly: Layout {
    var part: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let full = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: max(0, full.width * part), height: full.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews.first?.place(at: bounds.origin, proposal: .unspecified) }
}

/// Un rond de verre sous le pouce, sans texte. Le jaune va à celui qui écrit, un seul par écran.
struct FloatingButton: View {
    var title: String
    var symbol: String
    var isMain = false
    var isOn = false
    var run: () -> Void

    var body: some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 19, weight: isMain || isOn ? .semibold : .medium)).foregroundStyle(isMain ? Theme.onSignal : isOn ? Theme.onPrimary : Theme.foreground).frame(width: Dock.side, height: Dock.side).contentShape(.circle)
        }
        .buttonStyle(.plain).glassEffect(isMain ? .regular.tint(Theme.signal).interactive() : isOn ? .regular.tint(Theme.primary).interactive() : .regular.interactive(), in: .circle)
        .accessibilityLabel(title).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}
