import PliKit
import SwiftUI

/// Un compte, une liste. Une phrase personnelle ne doit jamais être proposée
/// dans la démo ou dans la boîte ouverte après une déconnexion.
extension Mailbox {
    private var phrasesKey: String { preferenceScope + ".quickPhrases" }
    var phrases: [String] {
        get { QuickPhrases.read(from: .standard, key: phrasesKey) }
        set { QuickPhrases.save(newValue, in: .standard, key: phrasesKey) }
    }
}

/// Une phrase complète le texte en cours. Seul le bouton d’envoi peut l’expédier.
struct PhraseButton: View {
    var box: Mailbox
    @Binding var text: String
    @State private var edits = false
    @State private var phrases: [String] = []
    var inserted: () -> Void = {}

    var body: some View {
        Menu {
            ForEach(phrases, id: \.self) { phrase in
                Button(phrase) {
                    if let last = text.last, !last.isWhitespace { text.append(" ") }
                    text.append(phrase)
                    inserted()
                }
            }
            Divider()
            Button("Personnaliser…", systemImage: "pencil") { edits = true }
        } label: {
            Image(systemName: "text.bubble").font(.system(size: 17, weight: .medium))
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .menuOrder(.fixed).accessibilityLabel("Réponses rapides")
        .onAppear { phrases = box.phrases }
        .sheet(isPresented: $edits, onDismiss: { phrases = box.phrases }) {
            NavigationStack { PhraseSettings(box: box).toolbar { CloseItem() } }.modifier(Dress())
        }
    }
}

struct PhraseSettings: View {
    var box: Mailbox
    @State private var phrases: [String] = []
    @State private var edit: Entry?
    private struct Entry: Identifiable {
        let id = UUID()
        var index: Int?
        var text: String
    }

    var body: some View {
        SettingsForm(title: "Réponses rapides") {
            Section {
                ForEach(Array(phrases.enumerated()), id: \.element) { index, text in
                    Button { edit = Entry(index: index, text: text) } label: {
                        HStack {
                            Text(text).multilineTextAlignment(.leading).foregroundStyle(Theme.foreground)
                            Spacer()
                            Image(systemName: "pencil").foregroundStyle(Theme.muted)
                        }
                    }
                }
                .onDelete { phrases.remove(atOffsets: $0); box.phrases = phrases }
                .onMove { phrases.move(fromOffsets: $0, toOffset: $1); box.phrases = phrases }
                Button("Ajouter une réponse", systemImage: "plus") { edit = Entry(text: "") }
            } footer: { Hint("Touche une phrase pour la modifier. Balaye vers la gauche pour la supprimer. Ces réponses restent sur cet iPhone.") }
        }
        .onAppear { phrases = box.phrases }
        .sheet(item: $edit) { entry in
            Editor(entry: entry, used: phrases) { text in
                if let index = entry.index { phrases[index] = text } else { phrases.append(text) }
                box.phrases = phrases
                edit = nil
            }
        }
    }

    private struct Editor: View {
        @Environment(\.dismiss) private var dismiss
        @State var entry: Entry
        var used: [String]
        var save: (String) -> Void
        @FocusState private var focused: Bool

        var body: some View {
            let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let duplicate = used.firstIndex(of: text).map { $0 != entry.index } ?? false
            NavigationStack {
                SettingsForm(title: "Réponse rapide") {
                    Section {
                        TextField("Ta réponse", text: $entry.text, axis: .vertical)
                            .font(.pli(16)).lineLimit(2...8).focused($focused)
                    } footer: { if duplicate { Hint("Cette réponse existe déjà.") } }
                }
                .toolbar {
                    CancelItem { dismiss() }
                    SaveItem(isOff: text.isEmpty || duplicate) { save(text) }
                }
            }
            .onAppear { focused = true }.presentationDetents([.medium, .large]).modifier(Dress())
        }
    }
}

/// Le menu natif départage le toucher bref et l’appui long. Fermer le menu
/// sans choisir une action n’exécute jamais l’envoi principal.
struct SendButton: View {
    var ready: Bool
    var archives = false
    var alternative = false
    var saveDraft: (() -> Void)?
    var send: (Bool) -> Void
    @State private var fired = false

    private var title: String { archives ? "Envoyer et archiver" : "Envoyer" }
    private var other: String { archives ? "Envoyer seulement" : "Envoyer et archiver" }

    var body: some View {
        Menu {
            if alternative {
                Button(other, systemImage: archives ? "paperplane" : "archivebox") { run(!archives) }
            } else if let saveDraft {
                Button("Garder en brouillon", systemImage: "doc", action: saveDraft)
            } else {
                Text("Aucune discussion à archiver")
            }
        } label: {
            Text(title)
                .font(.pli(15, 700)).lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 14).frame(minHeight: 40)
                .foregroundStyle(ready ? Theme.onSignal : Theme.muted)
                .background(ready ? Theme.signal : Theme.fill, in: .capsule)
                .frame(minHeight: 44).contentShape(.capsule)
        } primaryAction: { run(archives) }
        .menuIndicator(.hidden).menuOrder(.fixed).buttonStyle(.press)
        .disabled(!ready)
        .sensoryFeedback(.impact(weight: .light), trigger: fired)
        .accessibilityLabel(title)
        .accessibilityHint(alternative ? "Appui long pour \(other.lowercased())." : saveDraft == nil ? "" : "Appui long pour garder en brouillon.")
        .accessibilityActions {
            if alternative { Button(other) { run(!archives) } }
            else if let saveDraft { Button("Garder en brouillon", action: saveDraft) }
        }
    }

    private func run(_ archive: Bool) {
        guard ready, archive == archives || alternative else { return }
        fired.toggle()
        send(archive)
    }
}

/// Un engagement personnel ne dépend pas d’une réponse du destinataire.
/// La tâche est toujours créée explicitement, indépendamment de l’envoi.
struct PromiseHint: View {
    var box: Mailbox
    var text: String
    @State private var pending: String?
    @State private var saved: UUID?
    @State private var savedText: String?

    var body: some View {
        if let sentence = QuickPhrases.commitment(in: text) {
            let noted = savedText == sentence && box.todos.contains { $0.id == saved }
            let moment = TodoPhrase(sentence, now: box.now).moment
            Button { pending = sentence } label: {
                Label(noted ? "Rappel ajouté" : "Me le rappeler" + (moment.map { " " + Dates.moment($0, now: box.now) } ?? ""),
                      systemImage: noted ? "checkmark.circle.fill" : "clock.badge.checkmark")
                    .font(.pli(14, 600)).foregroundStyle(Theme.primary).frame(minHeight: 40)
            }
            .buttonStyle(.press).disabled(noted).padding(.horizontal, 8)
            .sheet(isPresented: Binding { pending != nil } set: { if !$0 { pending = nil } }) {
                if let sentence = pending {
                    ReminderEditor(box: box, sentence: sentence) { todo in
                        saved = todo.id
                        savedText = sentence
                        pending = nil
                    }
                }
            }
        }
    }
}

private struct ReminderEditor: View {
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    var save: (Todo) -> Void
    @State private var title: String
    @State private var date: Date

    init(box: Mailbox, sentence: String, save: @escaping (Todo) -> Void) {
        self.box = box
        self.save = save
        let phrase = TodoPhrase(sentence, now: box.now)
        _title = State(initialValue: phrase.title.isEmpty ? sentence : phrase.title)
        _date = State(initialValue: phrase.moment ?? ReminderTime.usual(now: box.now) ?? box.now)
    }

    var body: some View {
        NavigationStack {
            SettingsForm(title: "Ajouter un rappel") {
                Section {
                    TextField("À faire", text: $title, axis: .vertical).font(.pli(16))
                    DatePicker("Quand", selection: $date, in: box.now...)
                } footer: { Hint("Ce rappel apparaîtra dans Aujourd’hui, même si tu n’envoies pas le message.") }
                Button("Créer le rappel") {
                    if let todo = box.writeTodo(title: title, due: date) { save(todo) }
                }.disabled(title.allSatisfy(\.isWhitespace) || date < box.now)
            }.toolbar { CloseItem() }
        }.presentationDetents([.medium, .large]).modifier(Dress())
    }
}
