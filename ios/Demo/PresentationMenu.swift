import PliKit
import SwiftUI

/// Dans le tiroir, la commande reste accessible depuis les deux onglets.
struct PresentationMenu: View {
    @Environment(AppModel.self) private var app
    let box: Mailbox
    @State private var busy = false

    var body: some View {
        Menu {
            Button("Recevoir un message", systemImage: "envelope.badge", action: receive)
            Divider()
            Button("Recommencer la démo…", systemImage: "arrow.counterclockwise", role: .destructive, action: restart)
        } label: {
            HStack(spacing: 12) {
                Seal(width: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(box.me.name).font(.pli(15, 700)).foregroundStyle(Theme.foreground)
                    HStack(spacing: 5) {
                        Text("Mode démo").font(.pli(13, 600))
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                    }.foregroundStyle(Theme.primary)
                }.lineLimit(1)
            }
            .frame(minHeight: 44).contentShape(.rect)
        }
        .menuOrder(.fixed).disabled(busy || !box.isConfirmed)
        .accessibilityLabel("Mode démo").accessibilityValue(box.me.name)
    }

    private func receive() {
        guard !busy, app.box === box else { return }
        busy = true
        app.showsSide = false
        app.place = .inbox
        // Une nouvelle arrivée doit aussi se voir depuis un dossier ou un filtre vide.
        box.setView(Folder.inbox.rawValue)
        box.filter(Criteria())
        Task {
            defer { busy = false }
            await app.session.receiveExample()
            guard app.box === box else { return }
            box.say("Nouveau message reçu")
        }
    }

    private func restart() {
        app.ask("Recommencer la démo ?", "Les messages et les tâches d’exemple retrouveront leur état initial. Tes modifications seront effacées.", "Recommencer") {
            guard app.box === box else { return }
            app.showsSide = false
            Task { await app.session.restartPresentation() }
        }
    }
}
