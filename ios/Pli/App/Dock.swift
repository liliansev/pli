import PliKit
import SwiftUI
import UIKit

extension Place {
    var title: String { switch self { case .home: "Aujourd’hui"; case .inbox: "Inbox"; case .todos: "À faire"; case .people: "Contacts"; case .search: "Recherche" } }
    func symbol(_ isOn: Bool = false) -> String {
        switch self { case .home: isOn ? "sun.max.fill" : "sun.max"; case .inbox: isOn ? "tray.fill" : "tray"; case .todos: "checklist"; case .people: isOn ? "person.2.fill" : "person.2"; case .search: "magnifyingglass" }
    }
}

/// Le bas de l'écran, en verre : où l'on est dans une capsule, puis chercher et écrire en ronds. D'après Proton Mail.
/// Recherche donne accès aux contacts, Aujourd’hui au détail des tâches.
struct Dock: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    /// Chaque onglet a son dock, au même endroit : il part de l'onglet quitté, et le choix glisse jusqu'au nouveau.
    @State private var shown: Place?
    static let side: CGFloat = 54

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                DockTabs(box: box, shown: shown, go: go).padding(4).frame(maxWidth: .infinity).frame(height: Self.side).glassEffect(.regular.interactive(), in: .capsule)
                    .accessibilityElement(children: .contain).accessibilityAddTraits(.isTabBar)
                FloatingButton(title: "Recherche", symbol: "magnifyingglass", isOn: app.place == .search || app.place == .people) { if app.place == .search { app.seeks = true } else { app.place = .search } }
                if app.place == .todos || app.place == .home { FloatingButton(title: "Nouvelle tâche", symbol: "plus", isMain: true) { app.note() } }
                else { FloatingButton(title: "Nouveau message", symbol: "square.and.pencil", isMain: true) { app.write() } }
            }
        }
        .padding(.horizontal, 16).frame(maxWidth: 560).dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onAppear {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { shown = app.left?.tab ?? current }
            app.left = nil
            Task { settle() }
        }
        // En changeant d'onglet, c'est l'arrivée du nouveau dock qui fait glisser le choix.
        .onChange(of: current) { if app.left == nil { settle() } }
    }
    /// Un dossier de Gmail n'est plus Inbox : toucher Inbox y ramène.
    private var current: Place? { app.place == .inbox && box.view != Folder.inbox.rawValue ? nil : app.place.tab }
    private func settle() { withMotion(.snappy(duration: 0.28)) { shown = current } }

    /// Toucher l'onglet où l'on est déjà remonte tout en haut, comme partout sur l'iPhone.
    private func go(_ place: Place) {
        if app.place == place, current == place { return Self.toTop() }
        if app.place == place { box.setView(Folder.inbox.rawValue) } else { app.place = place }
    }
    private static func toTop() {
        guard let window = UIApplication.shared.window else { return }
        var view = window.hitTest(CGPoint(x: window.bounds.midX, y: window.bounds.midY), with: nil)
        while let now = view {
            if let list = now as? UIScrollView, list.contentSize.height + list.adjustedContentInset.top + list.adjustedContentInset.bottom > list.bounds.height { return list.setContentOffset(CGPoint(x: list.contentOffset.x, y: -list.adjustedContentInset.top), animated: !UIAccessibility.isReduceMotionEnabled) }
            view = now.superview
        }
    }
}

extension Place {
    /// Les contacts et la recherche restent accessibles depuis la loupe.
    var tab: Place? {
        switch self { case .home, .todos: .home; case .inbox: .inbox; case .people, .search: nil }
    }
}

private struct DockTabs: View {
    var box: Mailbox
    var shown: Place?
    var go: (Place) -> Void
    @Namespace private var slide

    var body: some View {
        HStack(spacing: 0) {
            tab(.inbox, count: box.unread(Folder.inbox.rawValue))
            tab(.home, count: box.dueTodos.count)
        }
    }

    private func tab(_ place: Place, count: Int) -> some View {
        let active = shown == place
        return Button { go(place) } label: {
            VStack(spacing: 2) {
                Image(systemName: place.symbol(active)).font(.system(size: 17, weight: .semibold)).frame(height: 20)
                    .overlay(alignment: .topTrailing) {
                        if count > 0 { UnreadBadge(count: count).scaleEffect(0.82).offset(x: 18, y: -4) }
                    }
                Text(place.title).font(.pli(12, active ? 700 : 550)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(active ? Theme.primary : Theme.foreground.opacity(0.8))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if active { Capsule().fill(Theme.primary.opacity(0.11)).matchedGeometryEffect(id: "tab", in: slide) } }
            .contentShape(.capsule).accessibilityHidden(true)
        }
        .buttonStyle(.press).accessibilityElement().accessibilityAction { go(place) }.accessibilityLabel(place.title).accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityValue(count == 0 ? "" : place == .inbox ? plural(count, "non lu", "non lus") : plural(count, "tâche à faire", "tâches à faire"))
    }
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
