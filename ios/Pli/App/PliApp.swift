import PliKit
import SwiftUI

/// Une notification touchée quand Pli est fermé n'est remise qu'à qui écoute avant la fin du lancement : le modèle naît donc ici, et non avec le premier écran.
@MainActor final class AppDelegate: NSObject, UIApplicationDelegate {
    let app = AppModel()
    /// `UIApplication.shared.delegate` rend celui de SwiftUI, pas celui-ci.
    private(set) static weak var shared: AppDelegate?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Self.shared = self
        guard !app.session.isPresentation else { return true }
        app.alerts.start()
        // Appui long sur l'icône.
        application.shortcutItems = [("trier", "Trier", "rectangle.stack"), ("ecrire", "Nouveau message", "square.and.pencil"), ("noter", "Nouvelle tâche", "checklist"), ("chercher", "Rechercher", "magnifyingglass")].map {
            UIApplicationShortcutItem(type: $0.0, localizedTitle: $0.1, localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: $0.2))
        }
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { run(item) }
        let scene = UISceneConfiguration(name: nil, sessionRole: session.role)
        scene.delegateClass = SceneDelegate.self
        return scene
    }
    @discardableResult func run(_ item: UIApplicationShortcutItem) -> Bool {
        guard !app.session.isPresentation else { return false }
        switch item.type { case "trier": app.run(.sort); case "ecrire": app.run(.write); case "noter": app.run(.note); case "chercher": app.run(.search); default: return false }
        return true
    }
}

/// Un raccourci touché quand Pli est déjà ouvert arrive ici, et nulle part ailleurs.
@MainActor final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ scene: UIWindowScene, performActionFor item: UIApplicationShortcutItem, completionHandler done: @escaping (Bool) -> Void) {
        done(AppDelegate.shared?.run(item) ?? false)
    }
}

@main struct PliApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        let app = delegate.app
        WindowGroup {
            RootView()
                #if !PLI_PRESENTATION
                .modifier(PliHandoff())
                .onOpenURL { app.receive($0) }
                #endif
                .environment(app).environment(app.pages).task { await app.start(); app.pages.warm() }
        }
        .onChange(of: phase, initial: true) { app.turned(phase) }
        #if !PLI_PRESENTATION
        .backgroundTask(.appRefresh(Alerts.task)) { await app.alerts.refresh() }
        #endif
    }
}
