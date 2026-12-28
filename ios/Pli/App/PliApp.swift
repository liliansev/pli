import PliKit
import SwiftUI

@main struct PliApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView().environment(app).environment(app.pages).task { await app.start() }
                .onOpenURL { app.receive($0) }
        }
        .onChange(of: phase, initial: true) { app.turned(phase) }
    }
}
