import PliKit
import SwiftUI

struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    var expired: Bool
    @State private var opensDemo = false

    var body: some View {
        let session = app.session
        ZStack {
            Theme.Side.of(scheme).background
            Lining(motif: .of("pli"), color: Theme.Side.of(scheme).lining)
            VStack(spacing: 0) {
                OpenEnvelope(width: 150)
                Text("Pli").font(.pliDisplay(34)).tracking(-1).padding(.top, 22)
                Text(expired ? "Ta connexion Google a expiré. " + (session.leftBehind.map { "Reconnecte-toi au même compte : ce Mac garde encore \($0) pour Gmail." } ?? "Reconnecte-toi pour retrouver tes discussions.") : "Tes e-mails Gmail, comme une messagerie. Tu ouvres une personne, pas un fil.")
                    .font(.pli(14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: 280).padding(.top, 6)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    if session.canConnect {
                        BigButton(title: session.isConnecting ? "Suite dans ton navigateur…" : "Connecter Gmail", prominent: true) { Task { await app.connect() } }
                            .disabled(session.isConnecting).keyboardShortcut(.defaultAction)
                    }
                    BigButton(title: "Essayer la démo", prominent: !session.canConnect) {
                        opensDemo = true
                        Task { await session.startDemo(); opensDemo = false }
                    }.disabled(opensDemo)
                }.padding(.top, 26)
                if let error = session.error { Text(error).font(.pli(12.5, 500)).foregroundStyle(Theme.destructive).multilineTextAlignment(.center).padding(.top, 14).fixedSize(horizontal: false, vertical: true) }
                Text(session.canConnect ? "Pli parle directement à Gmail depuis ce Mac. Rien ne passe par un autre serveur." : "La connexion à Gmail n’est pas encore branchée dans cette version.")
                    .font(.pli(11.5)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.top, 18).fixedSize(horizontal: false, vertical: true)
            }
            .announces(session.error)
            .frame(width: 300).padding(.horizontal, 40).padding(.vertical, 36)
            // L'ombre appartient à la carte seule : sur le texte, elle le rendait flou.
            .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.background).shadow(color: .black.opacity(0.3), radius: 30, y: 12) }
            .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Theme.border) }
        }
        .ignoresSafeArea().navigationTitle("Pli").toolbarBackground(.hidden, for: .windowToolbar).modifier(NoTitle())
    }
}

/// Le nom de l'app est déjà au centre de la fenêtre.
private struct NoTitle: ViewModifier {
    func body(content: Content) -> some View { if #available(macOS 15, *) { content.toolbar(removing: .title) } else { content } }
}

struct BigButton: View {
    var title: String
    var prominent: Bool
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.pli(14, 600)).frame(maxWidth: .infinity).frame(height: 42)
                .foregroundStyle(prominent ? Theme.onSignal : Theme.foreground)
                .background(prominent ? Theme.signal : Theme.secondary, in: .rect(cornerRadius: 12))
                .brightness(over ? -0.04 : 0).contentShape(.rect(cornerRadius: 12))
        }.buttonStyle(.plain).opacity(enabled ? 1 : Theme.off).onHover { over = $0 }
    }
}
