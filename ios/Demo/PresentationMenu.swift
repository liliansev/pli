import PliKit
import SwiftUI

/// Dans le tiroir, la commande reste accessible depuis les deux onglets.
struct PresentationMenu: View {
    @Environment(AppModel.self) private var app
    let box: Mailbox
    @State private var busy = false

    var body: some View {
        Menu {
            Button("Recevoir un message", systemImage: "envelope.badge") { receive() }
            Button("Recevoir un code", systemImage: "number") { receive(code: true) }
            Divider()
            Button("Réinitialiser les données…", systemImage: "arrow.counterclockwise", role: .destructive) {
                app.askToResetPresentation(box)
            }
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

    private func receive(code: Bool = false) {
        guard !busy, app.box === box else { return }
        busy = true
        app.showsSide = false
        app.place = .inbox
        // Une nouvelle arrivée doit aussi se voir depuis un dossier ou un filtre vide.
        box.setView(Folder.inbox.rawValue)
        box.filter(Criteria())
        Task {
            defer { busy = false }
            await app.session.receiveExample(code: code)
            guard app.box === box else { return }
            box.say("Nouveau message reçu")
        }
    }
}

extension AppModel {
    func askToResetPresentation(_ box: Mailbox) {
        guard session.isPresentation, self.box === box else { return }
        ask("Réinitialiser la démo ?", "Les messages, les pièces jointes, les tâches et les réglages reviendront à leur état initial. Seules tes modifications dans la démo seront effacées.", "Réinitialiser") { [weak self] in
            guard let self, self.box === box else { return }
            self.showsSide = false
            Task { await self.session.restartPresentation() }
        }
    }
}
