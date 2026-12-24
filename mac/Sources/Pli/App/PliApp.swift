import PliKit
import SwiftUI

@main struct PliApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some Scene {
        let app = delegate.app
        Window("Pli", id: "main") {
            RootView().environment(app).tint(Theme.primary)
                .onChange(of: appearance, initial: true) { NSApp.appearance = appearance.nsAppearance }
        }
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unified)
        .commands { PliCommands(app: app) }

        WindowGroup("Nouveau message", id: "compose", for: UUID.self) { $id in
            ComposeWindow(id: id).environment(app).tint(Theme.primary)
        }
        .defaultSize(width: 640, height: 560)
        .commandsRemoved()

        WindowGroup("E-mail", id: "email", for: String.self) { $id in
            EmailWindow(id: id).environment(app).tint(Theme.primary)
        }
        .defaultSize(width: 760, height: 720)
        .commandsRemoved()

        Settings { SettingsView().environment(app).tint(Theme.primary) }
    }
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
