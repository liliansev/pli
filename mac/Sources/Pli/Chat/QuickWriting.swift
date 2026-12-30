import PliKit
import SwiftUI

/// Les mêmes choix au clic droit sur Envoyer et dans le menu voisin, accessible au clavier.
extension SendButton {
    @ViewBuilder func withOptions<Actions: View>(when shown: Bool, @ViewBuilder actions: () -> Actions) -> some View {
        self.contextMenu { if shown && enabled { actions() } }
        if shown {
            Menu { actions() } label: {
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                    .frame(width: 30, height: 34).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.pliTouch(12)).menuIndicator(.hidden).fixedSize()
            .tip("Autres options d’envoi").accessibilityLabel("Autres options d’envoi")
            .disabled(!enabled)
        }
    }
}

struct PhraseMenu: View {
    var box: Mailbox
    private var key: String { box.preferenceScope + ".quickPhrases" }
    @Binding var text: String
    @State private var edits = false
    @AppStorage("pli.v2.phrasesRevision") private var revision = 0

    var body: some View {
        let _ = revision
        Menu {
            ForEach(QuickPhrases.read(from: .standard, key: key), id: \.self) { phrase in
                Button(String(phrase.prefix(85)) + (phrase.count > 85 ? "…" : "")) {
                    text += (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + phrase
                }
            }
            Divider()
            Button("Modifier mes réponses…") { edits = true }
        } label: {
            Image(systemName: "text.bubble").font(.system(size: 15)).frame(width: 30, height: 30).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.pliTouch(12)).menuIndicator(.hidden).fixedSize()
        .tip("Réponses rapides").accessibilityLabel("Réponses rapides")
        .sheet(isPresented: $edits) { PhraseEditor(key: key) { revision += 1 }.inFront() }
    }
}

private struct PhraseEditor: View {
    @Environment(\.dismiss) private var dismiss
    let key: String
    @State private var text: String
    var saved: () -> Void

    init(key: String, saved: @escaping () -> Void) {
        self.key = key
        self.saved = saved
        _text = State(initialValue: QuickPhrases.read(from: .standard, key: key).joined(separator: "\n"))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mes réponses rapides").font(.pli(18, 700))
            Text("Une réponse par ligne. Tu peux la modifier avant l’envoi.").foregroundStyle(Theme.muted)
            TextEditor(text: $text).font(.pli(14)).scrollContentBackground(.hidden).padding(10)
                .background(Theme.fill, in: .rect(cornerRadius: 12)).frame(height: 154).accessibilityLabel("Mes réponses rapides")
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Enregistrer") {
                    QuickPhrases.save(text.components(separatedBy: .newlines), in: .standard, key: key)
                    saved()
                    dismiss()
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 410).background(Theme.background)
    }
}

/// Une promesse est un rappel pour moi. Elle ne doit pas dépendre d'une réponse du destinataire.
struct CommitmentHint: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var text: String
    var separateWindow = false
    @State private var reminder: TodoRequest?
    @State private var proposed: String?
    @State private var hidden: String?

    var body: some View {
        VStack(spacing: 0) {
            if let phrase = proposed, phrase != hidden {
                HStack(spacing: 6) {
                    Button("Me le rappeler", systemImage: "bell.badge") {
                        let request = TodoRequest(suggestion: phrase)
                        if separateWindow { reminder = request } else { app.planning = request }
                    }.buttonStyle(.pliWord).tip(phrase)
                    if let day = TodoPhrase(phrase, now: box.now).moment {
                        Text(Dates.moment(day, now: box.now)).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                    Spacer()
                    IconButton(title: "Ignorer", symbol: "xmark", size: 24) { hidden = phrase }
                }.font(.pli(12, 550)).padding(.horizontal, 12).padding(.top, 5)
            }
        }.task(id: text) {
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            proposed = QuickPhrases.commitment(in: text)
        }
        .sheet(item: $reminder) { request in
            TodoCard(box: box, request: request) { reminder = nil }.inFront()
        }
    }
}
