import PliKit
import SwiftUI

struct PliApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        let app = delegate.app
        Window(app.session.isPresentation ? "Démo Pli" : "Pli", id: "main") {
            RootView().environment(app).tint(Theme.primary)
                .followsAppearance()
        }
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unified)
        .commands { PliCommands(app: app) }

        WindowGroup("Nouveau message", id: "compose", for: UUID.self) { $id in
            ComposeWindow(id: id).mindsSheets().environment(app).tint(Theme.primary)
        }
        .defaultSize(width: 640, height: 560)
        .commandsRemoved()

        Settings { SettingsView().mindsSheets().followsAppearance().environment(app).tint(Theme.primary) }
    }
}

private struct FollowsAppearance: ViewModifier {
    @AppStorage("appearance") private var appearance = Appearance.system
    func body(content: Content) -> some View { content.onChange(of: appearance, initial: true) { NSApp.appearance = appearance.nsAppearance } }
}
private extension View {
    /// Sur chaque fenêtre qui peut être seule à l'écran : la principale fermée, le réglage agit encore.
    func followsAppearance() -> some View { modifier(FollowsAppearance()) }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "Automatique"
        case .light: "Claire"
        case .dark: "Sombre"
        }
    }
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
