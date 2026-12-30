import AppKit
import PliKit
import SwiftUI

struct RuleSettings: View {
    private struct Editing: Identifiable {
        let id = UUID()
        let draft: RuleDraft
        var rule: FilterRule?
    }

    private struct Row: Identifiable {
        let rule: FilterRule
        let condition: String
        let action: String
        var id: String { rule.id }

        init(_ rule: FilterRule, labels: [MailLabel]) {
            self.rule = rule
            let words = rule.words(labels)
            condition = words.when.capitalizedFirst
            action = words.then
        }

        func matches(_ query: String) -> Bool {
            query.isEmpty || condition.localizedStandardContains(query) || action.localizedStandardContains(query)
        }
    }

    @Environment(AppModel.self) private var app
    let box: Mailbox
    let forwards: [String]
    @State private var editing: Editing?
    @State private var search = ""
    @State private var reveal: String?

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let rows = box.rules.map { Row($0, labels: box.labels) }.filter { $0.matches(query) }
        SettingsList(rows: rows, search: $search, placeholder: "Rechercher une règle", addTitle: "Nouvelle règle",
                     emptyTitle: "Aucune règle", emptyHint: "Crée une règle pour classer les messages d’un expéditeur ou d’un projet.",
                     noResultHint: "Essaie un expéditeur, un mot de l’objet ou un libellé.",
                     explanation: box.me.demo ? "Ces règles s’appliquent aux messages de la démo. Aucun e-mail ne quitte l’app." : "Gmail applique ces règles aux nouveaux messages, même quand Pli est fermé.",
                     editing: editing != nil, reveal: reveal) { row in
            reveal = nil
            if let row { edit(row.rule) } else { editing = Editing(draft: RuleDraft()) }
        } accessibilityName: { "Modifier la règle, \($0.condition), \($0.action)" } content: { row in
            VStack(alignment: .leading, spacing: 4) {
                Text(row.condition).font(.pli(13.5, 600))
                Text(row.action).font(.pli(12.5)).foregroundStyle(Theme.muted)
            }
        }
        .sheet(item: $editing) { item in
            RuleForm(box: box, forwards: forwards, rule: item.rule, draft: item.draft) { saved in
                editing = nil
                guard let saved else { return }
                if !Row(saved, labels: box.labels).matches(query) { search = "" }
                reveal = saved.id
            }.inFront()
        }
        .onChange(of: app.ruleAsked, initial: true) { _, asked in
            guard let asked else { return }
            reveal = nil
            switch asked {
            case .sender(let email): editing = Editing(draft: RuleDraft(from: email))
            case .edit(let rule): edit(rule)
            }
            app.ruleAsked = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { try? await box.loadRules() }
        }
    }

    private func edit(_ rule: FilterRule) {
        editing = Editing(draft: RuleDraft(rule), rule: rule)
    }
}

private struct RuleForm: View {
    let box: Mailbox
    let forwards: [String]
    let rule: FilterRule?
    @State var draft: RuleDraft
    let close: (FilterRule?) -> Void

    @State private var deleting = false
    @State private var saving = SaveState()
    @State private var matches: (criteria: FilterCriteria, count: Int, more: Bool)?
    /// Pourquoi le décompte manque. La règle, elle, peut quand même s'enregistrer.
    @State private var failed: String?
    @State private var attempt = 0
    @State private var everywhere = false
    @State private var unfolded = false
    /// Les réglages rares restent repliés, sauf si la règle s'en sert déjà.
    private var showsRare: Bool { unfolded || draft.sparesSpam || draft.importance != RuleDraft().importance || !draft.category.isEmpty || !draft.forward.isEmpty }
    @FocusState private var fieldName: String?
    private struct Counting: Equatable { var criteria: FilterCriteria?; var attempt: Int }

    private var invalidSize: Bool {
        draft.isSized && (draft.size < 1 || draft.size > Int(Int32.max) / draft.unit.rawValue)
    }

    private var canApply: Bool {
        // Un résultat ou un accord donné pour l’ancien critère ne vaut jamais pour le nouveau.
        guard let matches, matches.criteria == draft.criteria, matches.count > 0 else { return false }
        let action = draft.action
        return action.addLabelIds?.isEmpty == false || action.removeLabelIds?.contains { $0 != "SPAM" } == true
    }

    private var changed: Bool {
        guard let rule else { return true }
        let original = RuleDraft(rule)
        return original.criteria != draft.criteria || original.action != draft.action
    }
    private var canSave: Bool { draft.isReady && !invalidSize && (changed || (canApply && everywhere)) && !saving.busy }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(rule == nil ? "Nouvelle règle" : "Modifier la règle").font(.pli(17, 700)).fixedSize().accessibilityAddTraits(.isHeader)
                Spacer()
                if let error = saving.error {
                    Text(error).font(.pli(12)).foregroundStyle(Theme.destructive).multilineTextAlignment(.trailing)
                } else if let failed {
                    HStack(spacing: 10) {
                        Text(failed).settingsHint()
                        Button("Réessayer") { attempt += 1 }.buttonStyle(.pliWord).font(.pli(12.5, 600)).foregroundStyle(Theme.primary).fixedSize()
                    }
                } else {
                    Text(found).settingsHint()
                }
            }.frame(minHeight: 30)
            conditions
            actions
            Toggle("Appliquer aussi aux e-mails déjà reçus", isOn: $everywhere)
                .toggleStyle(.pli).disabled(!canApply)
            HStack(spacing: 8) {
                if rule != nil {
                    Button("Supprimer…", role: .destructive) { deleting = true }
                        .buttonStyle(.pliQuiet).padding(.leading, -10)
                }
                Spacer()
                if saving.busy { ProgressView().controlSize(.small) }
                Button("Annuler") { close(nil) }.buttonStyle(.pli).keyboardShortcut(.cancelAction)
                Button(rule == nil ? "Créer la règle" : "Enregistrer", action: save)
                    .buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).disabled(!canSave)
            }.padding(.top, 4)
        }
        .padding(.horizontal, 20).padding(.vertical, 18).frame(width: 548).presentationBackground(Theme.background)
        .disabled(saving.busy).interactiveDismissDisabled(saving.busy)
        .onAppear { fieldName = "De" }
        .onChange(of: draft) { saving.clear() }
        .onChange(of: draft.action) { everywhere = false }
        .onChange(of: canApply) { if !canApply { everywhere = false } }
        .task(id: Counting(criteria: invalidSize ? nil : draft.criteria, attempt: attempt)) { await count() }
        .announces(saving.error)
        .alert("Supprimer cette règle ?", isPresented: $deleting, presenting: rule) { rule in
            Button("Annuler", role: .cancel) {}
            Button("Supprimer la règle", role: .destructive) {
                saving.run("") { try await box.deleteRule(rule); close(nil) }
            }
        } message: { rule in
            Text("La règle ne s’appliquera plus aux prochains messages (\(rule.words(box.labels).when)). Les messages déjà classés resteront à leur place.")
        }
    }

    private var conditions: some View {
        SettingsGroup {
            field("De", $draft.from, "nom@exemple.fr")
            Divider()
            field("À", $draft.to, "moi+achats@exemple.fr")
            Divider()
            field("Objet", $draft.subject, "facture")
            Divider()
            field("Contient les mots", $draft.words, "livraison")
            Divider()
            field("Ne contient pas", $draft.without, "urgent")
            Divider()
            HStack(spacing: 8) {
                Toggle("Avec pièce jointe", isOn: $draft.hasFile).frame(width: 160, alignment: .leading)
                Toggle("Taille", isOn: $draft.isSized)
                Spacer(minLength: 0)
                if draft.isSized {
                    PliMenu("Comparaison", selection: $draft.isLarger, [("Plus de", true), ("Moins de", false)])
                    TextField("Taille", text: Binding {
                        draft.size == 0 ? "" : String(draft.size)
                    } set: { draft.size = Int($0) ?? 0 })
                        .labelsHidden().accessibilityLabel("Taille").textFieldStyle(.plain).multilineTextAlignment(.trailing).padding(.horizontal, 8).frame(width: 56, height: 28).focused($fieldName, equals: "Taille")
                        .background { FieldBox(focused: fieldName == "Taille") }
                    PliMenu("Unité", selection: $draft.unit, RuleDraft.Unit.allCases.reversed().map { ($0.title, $0) })
                }
            }.toggleStyle(.pli).frame(height: 42)
        }
    }

    private func field(_ title: String, _ text: Binding<String>, _ prompt: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.pli(13, 550)).frame(width: 116, alignment: .leading)
            TextField("", text: text)
                .textFieldStyle(.plain).accessibilityLabel(title).autocorrectionDisabled().focused($fieldName, equals: title)
                .prompt("Ex. \(prompt)", when: text.wrappedValue.isEmpty)
                .padding(.horizontal, 9).frame(height: 28).background { FieldBox(focused: fieldName == title) }
        }.frame(height: 38)
    }
    /// Un champ posé dans une carte : son contour dit qu'on peut y écrire.
    private struct FieldBox: View {
        var focused: Bool
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            shape.fill(Theme.background).overlay { shape.strokeBorder(focused ? Theme.primary.opacity(0.6) : Theme.border) }
        }
    }

    private var actions: some View {
        SettingsGroup(title: "Actions") {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Archiver", isOn: $draft.archives)
                    Toggle("Marquer comme lu", isOn: $draft.reads)
                    Toggle("Ajouter aux favoris", isOn: $draft.stars)
                    Toggle("Mettre à la corbeille", isOn: $draft.trashes)
                    if showsRare { Toggle("Jamais en spam", isOn: $draft.sparesSpam) }
                }.toggleStyle(.pli).fixedSize()
                Divider().frame(height: showsRare ? 146 : 116)
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    option("Libellé") {
                        PliMenu("Ajouter un libellé", selection: $draft.label, fills: true, labels)
                    }
                    if showsRare { option("Importance") {
                        PliMenu("Importance", selection: $draft.importance, fills: true, RuleDraft.Importance.allCases.map { ($0.title, $0) })
                    }
                    option("Catégorie") {
                        PliMenu("Catégorie Gmail", selection: $draft.category, fills: true, [("Laisser Gmail décider", "")] + RuleDraft.categories.map { ($0.1, $0.0) })
                    }
                    option("Transférer à") { forwarding }
                    } else {
                        Button { unfolded = true } label: { Label("Plus d’options", systemImage: "chevron.down").font(.pli(13, 600)).foregroundStyle(Theme.primary).frame(height: 24) }
                            .buttonStyle(.pliWord).padding(.top, 6).tip("Importance, catégorie Gmail, transfert et spam")
                    }
                }
            }.padding(.vertical, 10)
        }
    }

    private var labels: [(name: String, value: String)] {
        let own = box.labels.filter(\.isUser).map { (name: $0.name, value: $0.id) }
        let lost = draft.label.isEmpty || box.labels.contains { $0.id == draft.label } ? [] : [(name: "Libellé supprimé", value: draft.label)]
        return [("Aucun", "")] + own + lost
    }

    private func option(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        GridRow {
            Text(title).font(.pli(12.5, 550)).fixedSize()
            control().labelsHidden().lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var forwarding: some View {
        let known = forwards + (draft.forward.isEmpty || forwards.contains(draft.forward) ? [] : [draft.forward])
        if known.isEmpty && Start.isPresentation {
            Text("Aucune adresse de transfert").settingsHint()
        } else if known.isEmpty {
            Link("Ajouter dans Gmail…", destination: URL(string: "https://mail.google.com/mail/#settings/fwdandpop")!)
                .tip("Google demande de valider l’adresse sur le site de Gmail.")
        } else {
            PliMenu("Transférer à", selection: $draft.forward, fills: true, [("Personne", "")] + known.map { ($0, $0) })
        }
    }

    private var found: String {
        if invalidSize { return "Indique une taille valide." }
        guard draft.hasCriteria else { return "Indique au moins un critère." }
        guard let matches, matches.criteria == draft.criteria else { return "Recherche…" }
        switch matches.count {
        case 0: return "Aucun e-mail reçu ne correspond."
        case 1: return "1 e-mail correspond."
        default: return "\(matches.count)\(matches.more ? "+" : "") e-mails correspondent."
        }
    }

    private func count() async {
        let criteria = draft.criteria
        matches = nil
        everywhere = false
        failed = nil
        guard draft.hasCriteria, !invalidSize else { return }
        do {
            try await Task.sleep(for: .milliseconds(500))
            let result = try await box.countMatches(criteria)
            guard !Task.isCancelled, criteria == draft.criteria else { return }
            matches = (criteria, result.count, result.more)
        } catch { if !Task.isCancelled { failed = explain(error) } }
    }

    private func save() {
        guard canSave else { return }
        let value = draft
        let apply = canApply && everywhere
        saving.run("") {
            try await box.saveRule(value, replacing: rule, everywhere: apply)
            let saved = box.rules.first { $0.criteria == value.criteria && $0.action == value.action }
            close(saved)
        }
    }
}
