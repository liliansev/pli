import PliKit
import SwiftUI

/// Cocher, décocher ou créer un libellé : chaque geste s'applique tout de suite.
struct LabelPicker: View {
    @Environment(AppModel.self) private var app
    var threads: [ThreadSummary]
    var close: () -> Void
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
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Libellés").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                        Text(threads.count > 1 ? "Pour \(threads.count) sujets" : threads.first.map { "Pour « \(subjectOf($0)) »" } ?? "").font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 12)
                    CloseButton(close: close)
                }.padding(.bottom, 2)
                TextField("Rechercher ou créer un libellé", text: $search, prompt: Text("")).textFieldStyle(.plain).labelsHidden().accessibilityLabel("Rechercher ou créer un libellé").focused($typing)
                    .prompt("Rechercher ou créer un libellé", when: search.isEmpty).fieldFrame(focused: typing)
                    .onKeyPress(.downArrow) { picked = min(picked + 1, found.count + (canCreate ? 0 : -1)); return .handled }
                    .onKeyPress(.upArrow) { picked = max(picked - 1, 0); return .handled }
                    .onSubmit { if found.indices.contains(picked) { toggle(found[picked], box) } else if canCreate { create(name, box) } }
                    .onChange(of: search) { picked = 0 }
                ScrollViewReader { reader in ScrollView {
                    VStack(spacing: 1) {
                        ForEach(Array(found.enumerated()), id: \.element.id) { i, label in
                            let state = box.coverage(label, threads)
                            let on = changed[label.id] ?? state.all
                            Button { toggle(label, box) } label: {
                                HStack(spacing: 9) {
                                    LabelDot(label: label, size: 11)
                                    Text(label.name).font(.pli(13)).lineLimit(1)
                                    Spacer()
                                    Tick(on: on, partly: !on && state.some && changed[label.id] == nil)
                                }.padding(.horizontal, 9).frame(height: 30).background(i == picked ? Theme.accent : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
                            }.buttonStyle(.pliTouch(7)).accessibilityValue(on ? "ajouté" : state.some ? "ajouté à certains sujets" : "non ajouté")
                        }
                        if canCreate {
                            Button { create(name, box) } label: {
                                Label("Créer « \(name) »", systemImage: "plus").font(.pli(13, 600)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9).frame(height: 30).background(picked == found.count ? Theme.accent : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
                            }.buttonStyle(.pliTouch(7)).disabled(busy)
                        }
                        if found.isEmpty, name.isEmpty { Text("Tape un nom pour créer ton premier libellé.").font(.pli(12.5)).foregroundStyle(Theme.muted).padding(12) }
                    }
                }.onChange(of: picked) {
                    if found.indices.contains(picked) { reader.scrollTo(found[picked].id); announce(found[picked].name) } else if canCreate { announce("Créer « \(name) »") }
                } }.frame(height: 230)
                if let error { Text(error).font(.pli(12)).foregroundStyle(Theme.destructive) }
                HStack { Spacer(); Button("Terminé", action: close).buttonStyle(.pliPrimary) }
            }
            .announces(error).padding(20).frame(width: 340).task { typing = true }
            .onDisappear {
                Task {
                    if !app.isCovered, !(NSApp.keyWindow?.firstResponder is NSText) { app.focusList += 1 }
                }
            }
        }
    }

    private func toggle(_ label: MailLabel, _ box: Mailbox) {
        let on = !(changed[label.id] ?? box.coverage(label, threads).all)
        changed[label.id] = on
        box.change(threads: threads, add: on ? [label.id] : [], remove: on ? [] : [label.id])
    }
    private func create(_ name: String, _ box: Mailbox) {
        guard !busy else { return }
        busy = true
        Task {
            do {
                let label = try await box.createLabel(name)
                (search, error) = ("", nil)
                toggle(label, box)
            } catch { self.error = explain(error) }
            busy = false
        }
    }
}

struct KeyHint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.pli(11.5, 600)).foregroundStyle(Theme.muted)
            .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 20)
            .background(Theme.fill, in: .rect(cornerRadius: 5)).overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.border) }.fixedSize()
    }
}

struct ShortcutsView: View {
    @Environment(AppModel.self) private var app
    @FocusState private var focused: Bool
    @State private var target = ScrollTarget()
    @State private var tall: CGFloat = 542
    var close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Raccourcis clavier").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text("Les touches visent la ligne sous ta souris, sinon l’e-mail ouvert. Pendant que tu écris, les lettres seules sont du texte.").font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                CloseButton(close: close)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
            Theme.border.frame(height: 1)
            GeometryReader { area in
                ScrollView {
                    let layout = area.size.width >= 622
                        ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                        : AnyLayout(VStackLayout(spacing: 22))
                    layout { selection; other }.padding(20)
                        .background { target.allowsHitTesting(false) }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .focusable().focusEffectDisabled().focused($focused)
                .task { focused = true }
                .onKeyPress(keys: [.upArrow, .downArrow, .pageUp, .pageDown], phases: [.down, .repeat]) { press in
                    let step = press.key == .pageUp || press.key == .pageDown ? target.size.height - 30 : 75
                    target.move(y: press.key == .upArrow || press.key == .pageUp ? -step : step)
                    return .handled
                }
            }.frame(maxHeight: tall)
        }.frame(maxWidth: 690)
    }

    private var selection: some View {
        VStack(spacing: 22) {
            group("Sélectionner", [
                ("⇧ ↑ ou ⇧ ↓", "Étendre la sélection"), ("⌘ clic", "Ajouter ou retirer une ligne"),
                ("⌘A", "Tout sélectionner dans la liste"), ("Échap", "Refermer la discussion")
            ])
            group("Trier une ou plusieurs discussions", [
                ("E ou ⌃⌘A", "Archiver"), ("T ou ⌃⌘T", "À faire"), ("B ou ⌃⌘R", "À faire plus tard : l’e-mail revient"), ("⌘Z", "Annuler la dernière action"),
                ("M", "Basculer entre lu et non lu"), ("U", "Marquer comme non lu"),
                ("L ou ⌘L", "Libellés"), ("⌫", "Mettre à la corbeille"), ("⇧⌘J", "Signaler comme spam")
            ])
            group("Faire le tri, une discussion à la fois", [
                ("⇧⌘T", "Commencer ou quitter"), ("E", "Archiver, ou cocher la tâche déjà notée"), ("T", "À faire, ou décider de la tâche déjà notée"), ("J ou →", "Laisser dans Inbox et passer"), ("K ou ←", "Revenir à la précédente"),
                ("2", "Se donner 2 minutes, ou arrêter")
            ])
            group("Écrire", [
                ("R ou ↩", "Répondre"), ("N ou ⌘N", "Nouveau message, ou nouvelle tâche dans À faire"),
                (app.session.preferences.enterSends ? "↩" : "⌘↩", "Envoyer (et archiver en tri)"), (app.session.preferences.enterSends ? "⌘↩" : "⇧⌘↩", "Envoyer et archiver (sans archiver en tri)"),
                ("⇧↩", "Aller à la ligne"), ("Échap", "Revenir à la liste")
            ])
        }
    }

    private var other: some View {
        VStack(spacing: 22) {
            group("Parcourir la boîte", [
                ("↓ ou J", "Discussion suivante"), ("↑ ou K", "Discussion précédente"),
                ("Bouton retour", "Revenir en arrière, à la souris"), ("⌘K", "Rechercher ou agir"), ("/ ou ⌘F", "Rechercher"), ("⌥⌘F", "Filtres"), ("⌥⌘N", "Nouvelle vue…"),
                ("Espace", "Voir un message en grand"), ("⌘P", "Imprimer l’e-mail, ou l’enregistrer en PDF"), ("⌘I", "Infos de la discussion"), ("⇧⌘I", "Pièces jointes de la discussion"), ("⇧⌘N", "Relever le courrier"), ("? ou ⌘/", "Raccourcis clavier")
            ])
            group("Sur la carte « À faire »", [("↩", "Enregistrer et archiver l’e-mail"), ("⌘↩", "Enregistrer, l’e-mail reste dans Inbox"), ("↑ ou ↓", "Changer la date")])
            group("Sur une tâche déjà notée", [("↑ ou ↓", "Choisir un jour"), ("↩", "Remettre à ce jour-là"), ("E", "C’est fait"), ("⌫", "Supprimer la tâche")])
            group("Mettre en forme", [Format.bold, .italic, .strike, .title, .bullets, .numbers, .quote, .link, .code].map { ($0.keys, $0.title) })
        }
    }

    private func group(_ title: String, _ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.pli(12, 600)).foregroundStyle(Theme.muted).padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            ForEach(rows, id: \.1) { key, action in
                HStack(spacing: 8) {
                    Text(action).font(.pli(13)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    KeyHint(key)
                }.accessibilityElement(children: .combine)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
