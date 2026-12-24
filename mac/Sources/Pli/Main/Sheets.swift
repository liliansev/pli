import PliKit
import SwiftUI

/// Cocher, décocher ou créer un libellé : chaque geste s'applique tout de suite.
struct LabelPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var threads: [ThreadSummary]
    @State private var search = ""
    @State private var changed: [String: Bool] = [:]
    @State private var busy = false
    @State private var picked = 0
    @State private var error: String?
    @FocusState private var typing: Bool

    var body: some View {
        if let box = app.box {
            let own = box.labels.filter(\.isUser)
            let name = search.trimmingCharacters(in: .whitespaces)
            let found = own.filter { name.isEmpty || $0.name.localizedStandardContains(name) }
            let canCreate = !name.isEmpty && !own.contains { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Libellés").font(.pli(15, 700))
                    Text(threads.count > 1 ? "Pour \(threads.count) sujets" : "Pour ce sujet").font(.pli(12.5)).foregroundStyle(Theme.muted)
                }
                TextField("Chercher ou créer un libellé", text: $search).textFieldStyle(.roundedBorder).focused($typing)
                    .onKeyPress(.downArrow) { picked = min(picked + 1, found.count + (canCreate ? 0 : -1)); return .handled }
                    .onKeyPress(.upArrow) { picked = max(picked - 1, 0); return .handled }
                    .onSubmit { if found.indices.contains(picked) { toggle(found[picked], box) } else if canCreate { create(name, box) } }
                    .onChange(of: search) { picked = 0 }
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(Array(found.enumerated()), id: \.element.id) { i, label in
                            let state = box.coverage(label, threads)
                            let on = changed[label.id] ?? state.all
                            Button { toggle(label, box) } label: {
                                HStack(spacing: 9) {
                                    LabelDot(label: label, size: 10)
                                    Text(label.name).font(.pli(13)).lineLimit(1)
                                    Spacer()
                                    Image(systemName: on ? "checkmark.square.fill" : state.some && changed[label.id] == nil ? "minus.square.fill" : "square").font(.system(size: 15)).foregroundStyle(on || state.some ? Theme.primary : Theme.muted)
                                }.padding(.horizontal, 9).frame(height: 30).background(i == picked ? Theme.accent : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
                            }.buttonStyle(.plain).accessibilityValue(on ? "ajouté" : state.some ? "ajouté à certains sujets" : "non ajouté")
                        }
                        if canCreate {
                            Button { create(name, box) } label: {
                                Label("Créer « \(name) »", systemImage: "plus").font(.pli(13, 600)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9).frame(height: 30).background(picked == found.count ? Theme.accent : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
                            }.buttonStyle(.plain).disabled(busy)
                        }
                        if found.isEmpty, name.isEmpty { Text("Tape un nom pour créer ton premier libellé.").font(.pli(12.5)).foregroundStyle(Theme.muted).padding(12) }
                    }
                }.frame(height: 230)
                if let error { Text(error).font(.pli(12)).foregroundStyle(Theme.destructive) }
                HStack { Spacer(); Button("Terminé") { dismiss() }.keyboardShortcut(.cancelAction) }
            }
            .padding(18).frame(width: 340).onAppear { typing = true }
        }
    }

    private func toggle(_ label: MailLabel, _ box: Mailbox) {
        let on = !(changed[label.id] ?? box.coverage(label, threads).all)
        changed[label.id] = on
        box.change(threads: threads, add: on ? [label.id] : [], remove: on ? [] : [label.id])
    }
    private func create(_ name: String, _ box: Mailbox) {
        busy = true
        Task {
            do {
                let label = try await box.createLabel(name, LabelColors.automatic(name))
                (search, error) = ("", nil)
                toggle(label, box)
            } catch { self.error = explain(error) }
            busy = false
        }
    }
}

struct ShortcutsView: View {
    @Environment(\.dismiss) private var dismiss
    private let groups: [(String, [(String, String)])] = [
        ("Dans la liste", [("↑ ↓", "Discussion précédente, suivante"), ("E", "Archiver"), ("L", "Libellés"), ("U", "Marquer comme non lue"), ("⌫", "Mettre à la corbeille"), ("R ou ↩", "Répondre"), ("/", "Rechercher")]),
        ("Partout", [("⌘N", "Nouveau message"), ("⌘F", "Rechercher"), ("⌘Z", "Revenir sur la dernière action"), ("⌘1 à ⌘7", "Changer de dossier"), ("⌘I", "Infos de la discussion"), ("⌘R", "Répondre"), ("⇧⌘N", "Relever le courrier")]),
        ("Pendant l'écriture", [("↩", "Envoyer"), ("⇧↩", "Aller à la ligne"), ("Échap", "Revenir à la liste")]),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Raccourcis clavier").font(.pli(16, 700))
            ForEach(groups, id: \.0) { title, keys in
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.pli(12)).foregroundStyle(Theme.muted)
                    ForEach(keys, id: \.1) { key, action in
                        HStack { Text(action).font(.pli(13)); Spacer(); Text(key).font(.pli(12, 600)).padding(.horizontal, 7).frame(minWidth: 24, minHeight: 22).background(Theme.secondary, in: .rect(cornerRadius: 6)) }.accessibilityElement(children: .combine)
                    }
                }
            }
            HStack { Spacer(); Button("Fermer") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(20).frame(width: 370)
    }
}
