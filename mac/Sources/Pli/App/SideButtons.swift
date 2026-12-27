import AppKit
import SwiftUI

/// Les boutons « retour » et « avancer » sur le côté de la souris, et le balayage à trois doigts si le Mac le règle ainsi.
@MainActor enum SideButtons {
    static func install(_ app: AppModel) {
        NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .swipe]) { event in MainActor.assumeIsolated { steps(event, app) } ? nil : event }
    }

    /// Vrai : le geste est pour nous. Le bouton du milieu, et les autres fenêtres, gardent le leur.
    private static func steps(_ event: NSEvent, _ app: AppModel) -> Bool {
        guard let window = event.window, window.identifier?.rawValue == "main", window.attachedSheet == nil else { return false }
        let isBack = event.type == .swipe ? event.deltaX > 0 : event.buttonNumber == 3
        guard isBack || (event.type == .swipe ? event.deltaX < 0 : event.buttonNumber == 4) else { return false }
        if isBack { app.goBack() } else { app.goForward() }
        return true
    }
}

extension AppModel {
    /// D'abord ce qui est posé devant, puis l'écran d'avant.
    func goBack() {
        guard let box, question == nil else { return }
        if let layer = layers.last { return layer.close() }
        if let sorting = box.sorting {
            // La première du tri : avant elle, il y a ce qu'on faisait avant de trier.
            return sorting.at == nil || sorting.queue.first == sorting.at ? box.stopSorting() : box.backSorting()
        }
        // Une seule colonne : la discussion cache les résultats, on revient d'abord à eux.
        if box.isSearching, isSingle, box.openKey != nil { return box.close() }
        if box.isSearching, let start = trail.current { _ = box.revisit(start); return }
        if !trail.move(-1, box.revisit), box.openKey != nil, box.isHome || isSingle { box.close() }
    }
    func goForward() {
        guard let box, question == nil, layers.isEmpty else { return }
        if box.sorting != nil { return box.passSorting() }
        if !box.isSearching { trail.move(1, box.revisit) }
    }
}

extension View {
    /// Tant que `isOn`, le bouton « retour » de la souris fait `close` avant toute autre chose.
    func goesBack(_ isOn: Bool = true, _ close: @escaping @MainActor () -> Void) -> some View { modifier(BackLayer(isOn: isOn, close: close)) }
}

private struct BackLayer: ViewModifier {
    @Environment(AppModel.self) private var app
    var isOn: Bool
    var close: @MainActor () -> Void
    @State private var id = UUID()
    func body(content: Content) -> some View {
        content
            .onChange(of: isOn, initial: true) {
                app.layers.removeAll { $0.id == id }
                if isOn { app.layers.append((id, close)) }
            }
            .onDisappear { app.layers.removeAll { $0.id == id } }
    }
}
