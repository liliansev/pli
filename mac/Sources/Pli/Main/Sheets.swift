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
                            }.buttonStyle(.pliAction(7)).accessibilityValue(on ? "ajouté" : state.some ? "ajouté à certains sujets" : "non ajouté")
                        }
                        if canCreate {
                            Button { create(name, box) } label: {
                                Label("Créer « \(name) »", systemImage: "plus").font(.pli(13, 600)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9).frame(height: 30).background(picked == found.count ? Theme.accent : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
                            }.buttonStyle(.pliAction(7)).disabled(busy)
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
    @State private var query = ""
    var close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Raccourcis clavier").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text("Les touches visent la ligne sous ta souris ou l’e-mail ouvert. Dans un champ, les lettres restent du texte.").font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                CloseButton(close: close)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField("Chercher une action ou une touche", text: $query)
                    .textFieldStyle(.plain).focused($focused)
                if !query.isEmpty {
                    Button { query = ""; focused = true } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.pliAction(7, ink: Theme.muted)).accessibilityLabel("Effacer la recherche")
                }
            }
            .font(.pli(13)).padding(.horizontal, 10).frame(height: 32)
            .background(Theme.fill, in: .rect(cornerRadius: 8))
            .padding(.horizontal, 20).padding(.bottom, 14)
            .task { focused = true }
            Theme.border.frame(height: 1)
            GeometryReader { area in
                ScrollView {
                    Group {
                        if search.isEmpty && area.size.width >= 622 {
                            HStack(alignment: .top, spacing: 32) { column(leading); column(trailing) }
                        } else {
                            let results = matches
                            if results.isEmpty {
                                Text("Aucun raccourci trouvé").font(.pli(13)).foregroundStyle(Theme.muted)
                            } else { column(results) }
                        }
                    }
                    .padding(20).background { target.allowsHitTesting(false) }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: search) { target.move(y: -.infinity) }
            }
            .frame(maxHeight: 610)
        }
        .frame(maxWidth: 720)
        .onKeyPress(keys: [.upArrow, .downArrow, .pageUp, .pageDown], phases: [.down, .repeat]) { press in
            let step = press.key == .pageUp || press.key == .pageDown ? target.size.height - 30 : 75
            target.move(y: press.key == .upArrow || press.key == .pageUp ? -step : step)
            return .handled
        }
    }

    private typealias GroupRows = (title: String, rows: [(String, String)])
    private var search: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var matches: [GroupRows] {
        let sections = leading + trailing
        guard !search.isEmpty else { return sections }
        return sections.compactMap { title, rows in
            let found = rows.filter { key, action in
                let text = "\(title) \(action) \(key)"
                let names = text.replacingOccurrences(of: "⌘", with: " cmd commande ")
                    .replacingOccurrences(of: "⇧", with: " maj shift ")
                    .replacingOccurrences(of: "⌃", with: " ctrl contrôle ")
                    .replacingOccurrences(of: "⌥", with: " alt option ")
                return search.split(whereSeparator: { $0 == " " || $0 == "+" }).allSatisfy { text.localizedStandardContains(String($0)) || names.localizedStandardContains(String($0)) }
            }
            return found.isEmpty ? nil : (title, found)
        }
    }

    private func column(_ sections: [GroupRows]) -> some View {
        VStack(spacing: 20) {
            ForEach(sections, id: \.title) { group($0.title, $0.rows) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var leading: [GroupRows] {
        [
            ("Naviguer", [
                ("⌃Tab", "Onglet suivant"), ("⌃⇧Tab", "Onglet précédent"),
                ("⌘[ ou ⌘]", "Reculer ou avancer"), ("⌃⌘S", "Afficher ou masquer la barre latérale"),
                ("⇧⌘H", "Aujourd’hui"), ("⌘1", "Inbox"), ("⌘T", "À faire"),
                ("⌘2", "Favoris"), ("⌘3", "Envoyés"), ("⌘4", "Brouillons"), ("⌘5", "Archives"),
                ("⌘6", "Spam"), ("⌘7", "Corbeille")
            ] + (app.session.preferences.splitsInbox ? [("⌘8", "Notifications")] : []) + [("⌘9", "Contacts"), ("⌘,", "Réglages")]),
            ("Fenêtre de rédaction", [
                ("Échap ou ⌘W", "Fermer et garder le brouillon"), ("⇧⌘⌫", "Supprimer le brouillon après confirmation"),
                ("⇧⌘L", "Destinataires"), ("⇧⌘C", "Copie (Cc)"), ("⇧⌘B", "Copie cachée (Cci)"),
                ("⇧⌘O", "Objet"), ("⇧⌘E", "Corps du message"), ("⇧⌘A", "Joindre des fichiers"),
                ("⌘↩", "Envoyer"), ("Échap", "Fermer les suggestions d’adresses")
            ]),
            ("Écrire et répondre", [
                ("N ou ⌘N", "Nouveau message, ou tâche dans À faire"),
                ("⌃⌘N", "Nouvelle tâche, ou message dans À faire"),
                ("R ou ↩", "Répondre"), ("⇧⌘A", "Joindre un fichier à la réponse"), ("⌥⌘R", "Écrire dans un nouveau sujet"), ("⇧⌘F", "Transférer le dernier message"),
                (app.session.preferences.enterSends ? "↩" : "⌘↩", "Envoyer la réponse et archiver en tri"),
                (app.session.preferences.enterSends ? "⌘↩" : "⇧⌘↩", "Envoyer et archiver, sauf en tri"),
                ("⇧↩", "Aller à la ligne"), ("Échap", "Quitter la réponse")
            ]),
            ("Mettre en forme", [Format.bold, .italic, .strike, .title, .bullets, .numbers, .quote, .link, .code].map { ($0.keys, $0.title) })
        ]
    }

    private var trailing: [GroupRows] {
        [
            ("Parcourir la boîte", [
                ("↓ ou J", "Discussion suivante"), ("↑ ou K", "Discussion précédente"),
                ("⌘K", "Rechercher ou agir"), ("/ ou ⌘F", "Rechercher"), ("⌥⌘F", "Filtres"), ("⌥⌘N", "Nouvelle vue…"),
                ("Espace", "Voir un message en grand"), ("⌘P", "Imprimer ou enregistrer en PDF"), ("⌘I", "Infos de la discussion"), ("⇧⌘I", "Pièces jointes de la discussion"), ("⇧⌘N", "Relever le courrier"), ("? ou ⌘/", "Raccourcis clavier")
            ]),
            ("Sélectionner", [
                ("⇧ ↑ ou ⇧ ↓", "Étendre la sélection"), ("⌘ clic", "Ajouter ou retirer une ligne"),
                ("⌘A", "Tout sélectionner dans la liste"), ("Échap", "Refermer la discussion")
            ]),
            ("Trier une ou plusieurs discussions", [
                ("E ou ⌃⌘A", "Archiver"), ("T ou ⌃⌘T", "À faire"), ("B ou ⌃⌘R", "Faire revenir l’e-mail plus tard"), ("⌘Z", "Annuler la dernière action"),
                ("M", "Basculer entre lu et non lu"), ("U", "Marquer comme non lu"),
                ("L ou ⌘L", "Libellés"), ("⌫", "Mettre à la corbeille"), ("⇧⌘J", "Signaler comme spam")
            ]),
            ("Faire le tri, une discussion à la fois", [
                ("⇧⌘T", "Commencer ou quitter"), ("E", "Archiver, ou cocher la tâche déjà notée"), ("T", "À faire, ou décider de la tâche déjà notée"), ("J ou →", "Laisser dans Inbox et passer"), ("K ou ←", "Revenir à la précédente"),
                ("2", "Se donner 2 minutes, ou arrêter")
            ]),
            ("Sur la carte « À faire »", [("↩", "Enregistrer et archiver l’e-mail"), ("⌘↩", "Enregistrer, l’e-mail reste dans Inbox"), ("↑ ou ↓", "Changer la date")]),
            ("Sur une tâche déjà notée", [("↑ ou ↓", "Choisir un jour"), ("↩", "Remettre à ce jour-là"), ("E", "C’est fait"), ("⌫", "Supprimer la tâche")])
        ]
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
