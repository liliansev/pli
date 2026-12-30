import PliKit
import SwiftUI

/// Dans un groupe, laisser choisir l’expéditeur. Depuis une bulle, on le connaît déjà.
struct RuleMenu: View {
    @Environment(AppModel.self) private var app
    let people: [Address]

    var body: some View {
        if people.count > 1 {
            Menu("Créer une règle…", systemImage: "arrow.triangle.branch") {
                ForEach(people, id: \.email) { person in
                    Button { app.panel = .rule(person) } label: {
                        Text(displayName(person))
                        if !person.name.isEmpty { Text(verbatim: person.email) }
                    }
                }
            }
        } else if let sender = people.first {
            Button("Créer une règle…", systemImage: "arrow.triangle.branch") { app.panel = .rule(sender) }
        }
    }
}

struct RulesPage: View {
    private struct Editing: Identifiable { let id = UUID(); var draft: RuleDraft; var rule: FilterRule? }
    var box: Mailbox
    @State private var editing: Editing?
    var body: some View {
        FromGmail(box: box, needsRules: true) { settings in
            SettingsForm(title: "Règles") {
                if box.rules.isEmpty { Text("Aucune règle pour l’instant.").foregroundStyle(Theme.muted) }
                Section { ForEach(box.rules) { rule in
                    let words = rule.words(box.labels)
                    Button { editing = Editing(draft: RuleDraft(rule), rule: rule) } label: {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 3) { Text(words.when.capitalizedFirst).font(.pli(15, 550)).foregroundStyle(Theme.foreground); Text(words.then.capitalizedFirst).font(.pli(14)).foregroundStyle(Theme.muted) }.multilineTextAlignment(.leading)
                            Spacer(minLength: 0); Chevron()
                        }.contentShape(.rect)
                    }
                } } footer: {
                    Hint(box.me.demo ? "Ces règles restent dans la démo. Elles s’appliquent aux messages fictifs." : "Gmail applique ces règles aux nouveaux messages, même quand Pli est fermé.")
                }
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { editing = Editing(draft: RuleDraft()) } label: { TopIcon("Nouvelle règle", "plus") } } }
            .sheet(item: $editing) { item in NavigationStack { RuleForm(box: box, draft: item.draft, rule: item.rule, forwards: settings.forwards) }.overlay(alignment: .bottom) { NoticeBar(box: box).padding(.bottom, 12) }.modifier(Dress()) }
        }
        .navigationTitle("Règles").navigationBarTitleDisplayMode(.inline)
    }
}

/// Ce que Gmail fera tout seul des prochains messages.
struct RuleForm: View {
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    @State var draft: RuleDraft
    var rule: FilterRule?
    var forwards: [String] = []
    @State private var matches: (criteria: FilterCriteria, count: Int, more: Bool)?
    @State private var failure: String?
    @State private var attempt = 0
    @State private var everywhere = false
    @State private var showsMore = false
    @State private var saving = Saving()
    @State private var isDeleting = false
    @State private var isTouched = false

    /// Un résultat trouvé pour l'ancien critère ne vaut jamais pour le nouveau.
    private var found: (count: Int, more: Bool)? { matches.flatMap { $0.criteria == draft.criteria ? ($0.count, $0.more) : nil } }
    private var canApply: Bool { (found?.count ?? 0) > 0 && (draft.action.addLabelIds?.isEmpty == false || draft.action.removeLabelIds?.contains { $0 != "SPAM" } == true) }
    private var changed: Bool { rule.map { RuleDraft($0).criteria != draft.criteria || RuleDraft($0).action != draft.action } ?? true }
    /// Un réglage rare déjà en place se voit.
    private var hasMore: Bool { showsMore || !draft.to.isEmpty || !draft.words.isEmpty || !draft.without.isEmpty || draft.hasFile || draft.isSized || draft.sparesSpam || draft.importance != .auto || !draft.category.isEmpty || !draft.forward.isEmpty }

    var body: some View {
        let own = box.labels.filter(\.isUser)
        SettingsForm(title: rule == nil ? "Nouvelle règle" : "Règle") {
            Section {
                field("De", $draft.from, "ex. nom@exemple.fr", isAddress: true)
                field("Objet", $draft.subject, "ex. facture")
                if hasMore {
                    field("À", $draft.to, "ex. moi@exemple.fr", isAddress: true)
                    field("Contient", $draft.words, "ex. livraison")
                    field("Sans", $draft.without, "ex. urgent")
                    Toggle("Avec pièce jointe", isOn: $draft.hasFile)
                    if draft.isSized { LabeledContent("Taille", value: "\(draft.isLarger ? "plus" : "moins") de \(draft.size) \(draft.unit.title)") }
                }
            } header: { Text("Quand un message arrive") } footer: { if let failure, found == nil, draft.hasCriteria { VStack(alignment: .leading, spacing: 4) { Hint("Impossible de compter les e-mails concernés. \(failure)"); Button("Réessayer") { attempt += 1 }.buttonStyle(.word).font(.pli(14, 650)).foregroundStyle(Theme.primary) } } else { Hint(status) } }
            Section(box.me.demo ? "Actions dans la démo" : "Actions dans Gmail") {
                Toggle("L’archiver", isOn: $draft.archives)
                Toggle("Le marquer comme lu", isOn: $draft.reads)
                Toggle("L’ajouter aux favoris", isOn: $draft.stars)
                Toggle("Le mettre à la corbeille", isOn: $draft.trashes)
                FormPicker("Libellé", $draft.label, [("", "Aucun")] + own.map { ($0.id, $0.name) } + (draft.label.isEmpty || own.contains { $0.id == draft.label } ? [] : [(draft.label, "Libellé supprimé")]))
                if hasMore {
                    Toggle("Ne jamais le mettre en spam", isOn: $draft.sparesSpam)
                    FormPicker("Important", $draft.importance, RuleDraft.Importance.allCases.map { ($0, $0 == .auto ? "Automatique" : $0.title) })
                    FormPicker("Catégorie", $draft.category, [("", "Automatique")] + RuleDraft.categories.map { ($0.0, $0.1) })
                    let known = forwards + (draft.forward.isEmpty || forwards.contains(draft.forward) ? [] : [draft.forward])
                    if !box.me.demo, !known.isEmpty { FormPicker("Transférer à", $draft.forward, [("", "Personne")] + known.map { ($0, $0) }) }
                }
            }
            if !hasMore { Section { FormAction("Plus d’options") { withMotion { showsMore = true } } } }
            Section { Toggle("Appliquer aux e-mails déjà reçus", isOn: $everywhere).disabled(!canApply) } footer: { if let error = saving.error { Hint(error, isError: true) } }
            if rule != nil { Section { FormAction("Supprimer la règle…", isDanger: true) { isDeleting = true } } }
        }
        .navigationBarBackButtonHidden()
        .disabled(saving.isOn).modifier(Holds(isOn: saving.isOn || isTouched)).onChange(of: draft) { isTouched = true }
        .toolbar {
            CancelItem(isOff: saving.isOn) { dismiss() }
            SaveItem(title: rule == nil ? "Créer" : "Enregistrer", isOff: saving.isOn || !draft.isReady || !(changed || everywhere && canApply)) { let (draft, all) = (draft, everywhere && canApply); saving.run(closing: dismiss) { try await box.saveRule(draft, replacing: rule, everywhere: all) } }
        }
        .onChange(of: draft.criteria) { everywhere = false }.onChange(of: draft.action) { everywhere = false }
        .task(id: draft.criteria) { await count() }.onChange(of: attempt) { Task { await count() } }
        .alert("Supprimer cette règle ?", isPresented: $isDeleting) { Button("Supprimer", role: .destructive) { if let rule { saving.run(closing: dismiss) { try await box.deleteRule(rule) } } }; Button("Annuler", role: .cancel) {} } message: { Text("La règle ne s’appliquera plus aux prochains messages. Ceux déjà classés restent à leur place.") }
    }
    private func count() async {
        let criteria = draft.criteria
        failure = nil
        guard draft.hasCriteria else { return }
        do {
            try await Task.sleep(for: .milliseconds(600))
            let result = try await box.countMatches(criteria)
            if !Task.isCancelled, criteria == draft.criteria { matches = (criteria, result.count, result.more) }
        } catch { if !Task.isCancelled, criteria == draft.criteria { failure = explain(error) } }
    }
    private var status: String {
        guard draft.hasCriteria else { return "Indique au moins un critère." }
        guard let found else { return "Recherche des e-mails concernés…" }
        return found.count == 0 ? "Aucun e-mail déjà reçu ne correspond." : found.count == 1 ? "1 e-mail déjà reçu correspond." : "\(found.count)\(found.more ? "+" : "") e-mails déjà reçus correspondent."
    }
    private func field(_ title: String, _ text: Binding<String>, _ hint: String, isAddress: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(title).frame(minWidth: hasMore ? 63 : 44, alignment: .leading).accessibilityHidden(true)
            TextField(title, text: text, prompt: Text(hint).foregroundStyle(Theme.muted)).keyboardType(isAddress ? .emailAddress : .default).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done)
        }
    }
}
