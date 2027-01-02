import SwiftUI

/// Toute la carte est cliquable, chiffres compris.
struct CodeCopy: View {
    @Environment(AppModel.self) private var app
    let code: String
    var paper = Theme.bubble
    @State private var copies = 0
    @State private var copied = false
    static let minimumHeight: CGFloat = 62

    var body: some View {
        Button {
            guard CodeClipboard.shared.copy(code) else {
                app.box?.say("Impossible de copier le code")
                return
            }
            copies += 1
            copied = true
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        caption
                        Text(verbatim: code).font(.system(size: 19, weight: .semibold, design: .monospaced))
                            .tracking(1.4).foregroundStyle(Theme.foreground)
                    }
                    Spacer(minLength: 0)
                    action
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack { caption; Spacer(minLength: 0); action }
                    Text(verbatim: code).font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.foreground).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: code.count <= 8 ? 264 : 410, minHeight: Self.minimumHeight)
            .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(paper).bubbleShadow() }
        }
        .buttonStyle(.pliAction(14))
        .accessibilityLabel(copied ? "Code copié" : "Copier le code de vérification")
        .accessibilityValue(code.map(String.init).joined(separator: " "))
        .tip("Copier le code sur ce Mac pendant deux minutes")
        .task(id: copies) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copied = false
        }
    }

    private var caption: some View {
        Text("Code de vérification").font(.pli(12, 550)).foregroundStyle(Theme.muted)
    }

    private var action: some View {
        HStack(spacing: 5) {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
            Text(copied ? "Copié" : "Copier")
        }.font(.pli(13, 600)).fixedSize().frame(minWidth: 68)
    }
}
