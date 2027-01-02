import PliKit
import SwiftUI
import UniformTypeIdentifiers

extension Mailbox {
    /// Jamais sur un envoi de l'utilisateur, une usurpation ou dans les indésirables.
    func verificationCode(_ message: Message) -> String? {
        guard !isElsewhere, !isDoubtful(message), !mine.wrote(message.meta) else { return nil }
        return VerificationCode.find(in: message)
    }
}

/// Une seule cible tactile, y compris les chiffres. La copie ne passe ni par
/// l'historique de Pli, ni par le presse-papiers universel des autres appareils.
struct CodeCopy: View {
    let code: String
    var paper = Theme.bubble
    @State private var copied = false
    @State private var taps = 0

    static let minimumHeight: CGFloat = 76

    var body: some View {
        Button {
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: code]], options: [
                .localOnly: true, .expirationDate: Date().addingTimeInterval(120)
            ])
            taps += 1
            copied = true
            AccessibilityNotification.Announcement("Code copié").post()
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        caption
                        Text(verbatim: code).font(.pli(25, 700)).monospacedDigit().tracking(2.5)
                    }
                    Spacer(minLength: 0)
                    action
                }
                // Quand le code ne tient plus à côté du bouton, lui donner
                // toute la largeur et autant de lignes que nécessaire.
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        caption
                        Spacer(minLength: 0)
                        action
                    }
                    Text(verbatim: code).font(.pli(19, 650).monospaced())
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(Theme.foreground)
            .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 10)
            .frame(minHeight: Self.minimumHeight)
            .background(paper, in: .rect(cornerRadius: 18, style: .continuous))
            .contentShape(.rect).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .buttonStyle(.press)
        .accessibilityLabel("Copier le code de vérification")
        .accessibilityValue(code.map(String.init).joined(separator: " "))
        .sensoryFeedback(.success, trigger: taps)
        .task(id: taps) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copied = false
        }
    }

    private var caption: some View {
        Text("Code de vérification").font(.pli(13, 550)).foregroundStyle(Theme.muted)
    }

    private var action: some View {
        HStack(spacing: 6) {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
            Text(copied ? "Copié" : "Copier")
        }
        .font(.pli(14, 650)).fixedSize().frame(minWidth: 76, minHeight: 40)
        .padding(.horizontal, 10).foregroundStyle(Theme.onPrimary)
        .background(Theme.primary, in: .rect(cornerRadius: 13, style: .continuous))
        .motion(.easeOut(duration: 0.15), value: copied)
    }
}
