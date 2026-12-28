import PliKit
import SwiftUI

/// Une notification touchée quand Pli est fermé n'est remise qu'à qui écoute avant la fin du lancement : le modèle naît donc ici, et non avec le premier écran.
@MainActor final class AppDelegate: NSObject, UIApplicationDelegate {
    let app = AppModel()
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        app.alerts.start()
        return true
    }
}

@main struct PliApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        let app = delegate.app
        WindowGroup {
            RootView().environment(app).environment(app.pages).task { await app.start() }
                .onOpenURL { app.receive($0) }
        }
        .onChange(of: phase, initial: true) { app.turned(phase) }
        .backgroundTask(.appRefresh(Alerts.task)) { await app.alerts.refresh() }
    }
}
