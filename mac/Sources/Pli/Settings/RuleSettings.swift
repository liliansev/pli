import AppKit
import PliKit
import SwiftUI

/// Les règles du compte Gmail : les voir, en créer, les modifier, les supprimer.
struct RuleSettings: View {
    private struct Editing: Identifiable { let id = UUID(); var draft: RuleDraft; var rule: FilterRule? }

    @Environment(AppModel.self) private var app
    var box: Mailbox
    var forwards: [String]
    @State private var editing: Editing?
    @State private var deleting: FilterRule?
    @State private var error: String?

    var body: some View {
        Group {
            if let editing { RuleForm(box: box, forwards: forwards, rule: editing.rule, draft: editing.draft) { self.editing = nil }.id(editing.id) } else { list }
        }
        .onChange(of: app.ruleAsked, initial: true) { _, asked in
            guard let asked else { return }
            switch asked {
            case .sender(let email): editing = Editing(draft: RuleDraft(from: email))
            case .edit(let rule): editing = Editing(draft: RuleDraft(rule), rule: rule)
            }
            app.ruleAsked = nil
        }
        // Une règle changée sur le site de Gmail apparaît dès qu'on revient ici.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { try? await box.loadRules() } }
        .confirmationDialog("Supprimer cette règle ?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { rule in
            Button("Supprimer la règle", role: .destructive) { Task { do { try await box.deleteRule(rule); error = nil } catch { self.error = explain(error) } } }
        } message: { Text("Elle disparaît aussi de Gmail. Les prochains messages (\($0.words(box.labels).when)) ne seront plus rangés tout seuls. Ceux déjà rangés ne bougent pas.") }
    }

    private var list: some View {
        Form {
            Section { Button("Nouvelle règle", systemImage: "plus") { editing = Editing(draft: RuleDraft()) } } footer: {
                Text("Ce sont les filtres de ton compte Gmail. Ils rangent les nouveaux messages dès leur arrivée, même quand Pli est fermé, et se retrouvent sur le site de Gmail.").foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let error { Text(error).foregroundStyle(Theme.destructive) }
            if box.rules.isEmpty { Text("Aucune règle pour l'instant.").foregroundStyle(.secondary) } else {
                Section("Tes règles") {
                    ForEach(box.rules) { rule in
                        let text = rule.words(box.labels)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) { Text(text.when.prefix(1).uppercased() + text.when.dropFirst()); Label(text.then, systemImage: "arrow.right").font(.callout).foregroundStyle(.secondary) }
                            Spacer()
                            Button("Modifier", systemImage: "pencil") { editing = Editing(draft: RuleDraft(rule), rule: rule) }.rowIcon().accessibilityLabel("Modifier la règle \(text.when)")
                            Button("Supprimer", systemImage: "trash") { deleting = rule }.rowIcon().accessibilityLabel("Supprimer la règle \(text.when)")
                        }
                    }
                }
            }
        }.formStyle(.grouped)
    }
}

private struct RuleForm: View {
    var box: Mailbox
    var forwards: [String]
    var rule: FilterRule?
    @State var draft: RuleDraft
    var close: () -> Void
    @State private var everywhere = false
    /// Les e-mails déjà reçus qui répondent aux critères. Rien tant que Gmail n'a pas répondu.
    @State private var matches: (count: Int, more: Bool)?

    var body: some View {
        Form {
            Section {
                TextField("De", text: $draft.from, prompt: Text("nom@exemple.fr"))
                TextField("À", text: $draft.to, prompt: Text("moi+achats@exemple.fr"))
                TextField("Objet", text: $draft.subject, prompt: Text("facture"))
                TextField("Contient les mots", text: $draft.words, prompt: Text("livraison"))
                TextField("Ne contient pas", text: $draft.without, prompt: Text("urgent"))
                Toggle("Avec une pièce jointe", isOn: $draft.hasFile).toggleStyle(.checkbox)
                HStack {
                    Toggle("Selon la taille", isOn: $draft.isSized).toggleStyle(.checkbox)
                    Spacer()
                    if draft.isSized {
                        Picker("Comparaison", selection: $draft.isLarger) { Text("plus de").tag(true); Text("moins de").tag(false) }.labelsHidden().fixedSize()
                        TextField("Taille", value: $draft.size, format: .number).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 64)
                        Picker("Unité", selection: $draft.unit) { ForEach(RuleDraft.Unit.allCases.reversed(), id: \.self) { Text($0.title).tag($0) } }.labelsHidden().fixedSize()
                    }
                }
            } header: { Text("Quand un message arrive") }
            Section("Faire ceci") {
                Toggle("Archiver directement", isOn: $draft.archives)
                Toggle("Marquer comme lu", isOn: $draft.reads)
                Toggle("Ajouter aux favoris", isOn: $draft.stars)
                Toggle("Mettre à la corbeille", isOn: $draft.trashes)
                Toggle("Ne jamais classer en spam", isOn: $draft.sparesSpam)
                Picker("Ajouter un libellé", selection: $draft.label) {
                    Text("Aucun").tag("")
                    ForEach(box.labels.filter(\.isUser)) { Text($0.name).tag($0.id) }
                    if !draft.label.isEmpty, !box.labels.contains(where: { $0.id == draft.label }) { Text("Libellé supprimé").tag(draft.label) }
                }
                Picker("Important", selection: $draft.importance) { ForEach(RuleDraft.Importance.allCases, id: \.self) { Text($0.title).tag($0) } }
                Picker("Catégorie Gmail", selection: $draft.category) { Text("Laisser Gmail décider").tag(""); ForEach(RuleDraft.categories, id: \.0) { Text($0.1).tag($0.0) } }
                forwarding
            }.toggleStyle(.checkbox)
            Section {
                Toggle(isOn: $everywhere) { Text("Ranger aussi les e-mails déjà reçus"); Text(found) }.toggleStyle(.checkbox).disabled(matches?.count ?? 0 == 0)
                HStack {
                    SaveRow(title: rule == nil ? "Créer la règle" : "Enregistrer", disabled: !draft.isReady, done: "") {
                        try await box.saveRule(draft, replacing: rule, everywhere: everywhere)
                        close()
                    }
                    Button("Annuler", action: close)
                }
            }
        }
        .formStyle(.grouped)
        .task(id: draft.criteria) {
            matches = nil
            guard draft.hasCriteria else { everywhere = false; return }
            // Le temps de finir de taper.
            do { try await Task.sleep(for: .seconds(0.5)); matches = try await box.countMatches(draft.criteria) } catch {}
            if matches?.count == 0 { everywhere = false }
        }
    }

    private var found: String {
        guard draft.hasCriteria else { return "Remplis d'abord un critère." }
        guard let matches else { return "Recherche…" }
        return switch matches.count {
        case 0: "Aucun e-mail reçu ne correspond."
        case 1: "1 e-mail correspond."
        default: "\(matches.more ? "Plus de " : "")\(matches.count) e-mails correspondent."
        }
    }

    @ViewBuilder private var forwarding: some View {
        let known = forwards + (draft.forward.isEmpty || forwards.contains(draft.forward) ? [] : [draft.forward])
        if known.isEmpty {
            LabeledContent { Link("Ajouter une adresse…", destination: URL(string: "https://mail.google.com/mail/#settings/fwdandpop")!) } label: { Text("Transférer à"); Text("Google demande de valider l'adresse sur le site de Gmail.") }
        } else {
            Picker("Transférer à", selection: $draft.forward) { Text("Personne").tag(""); ForEach(known, id: \.self) { Text($0).tag($0) } }
        }
    }
}
