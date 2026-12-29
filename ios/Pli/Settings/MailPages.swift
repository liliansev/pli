import PliKit
import SwiftUI

/// Une page de réglages : le fond, la police et les cartes, les mêmes partout.
struct SettingsForm<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        Form { content.listRowInsets(.vertical, 8) }.font(.pli(15)).environment(\.defaultMinListRowHeight, 44).listSectionSpacing(18).contentMargins(.top, 10, for: .scrollContent).scrollContentBackground(.hidden).background(Theme.chat).tint(Theme.primary).scrollDismissesKeyboard(.interactively)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
/// Une page commencée ne se quitte pas par mégarde : on enregistre, ou on annule.
private struct Unsaved: ViewModifier {
    var isOn: Bool
    /// Rien d'enregistrable pour l'instant.
    var isBlocked = false
    /// Gmail enregistre : annuler maintenant ferait croire que rien n'a changé.
    var isSaving: Bool
    var save: () -> Void
    var cancel: () -> Void
    func body(content: Content) -> some View {
        content.navigationBarBackButtonHidden(isOn).modifier(Holds(isOn: isOn)).toolbar { if isOn {
            CancelItem(isOff: isSaving, run: cancel)
            SaveItem(isOff: isBlocked || isSaving, run: save)
        } }
    }
}

/// Une croix à gauche, une coche à droite : écrits en toutes lettres, « Annuler » et « Enregistrer » coupaient le titre.
struct CancelItem: ToolbarContent {
    var isOff = false
    var run: () -> Void
    var body: some ToolbarContent { ToolbarItem(placement: .cancellationAction) { Button(action: run) { TopIcon("Annuler", "xmark").opacity(isOff ? 0.3 : 1) }.disabled(isOff) } }
}
/// La coche qui enregistre, en haut à droite. Éteinte, elle pâlit : celle du système vire au gris foncé, et se voit plus qu'allumée.
struct SaveItem: ToolbarContent {
    var title = "Enregistrer"
    var isOff: Bool
    var run: () -> Void
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if isOff { Button(action: run) { TopIcon(title, "checkmark").opacity(0.3) }.disabled(true) }
            else { Button(title, systemImage: "checkmark", action: run).buttonStyle(.glassProminent).tint(Theme.primary) }
        }
    }
}

/// Une action dans une carte : elle a la couleur de ce qui se touche.
struct FormAction: View {
    var title: String
    var isDanger = false
    var run: () -> Void
    init(_ title: String, isDanger: Bool = false, _ run: @escaping () -> Void) { (self.title, self.isDanger, self.run) = (title, isDanger, run) }
    var body: some View { Button(action: run) { Text(title).foregroundStyle(isDanger ? Theme.destructive : Theme.primary) } }
}
/// Un choix dans une carte : son nom, et ce qui est pris. Le menu du système l'écrirait dans une autre police.
struct FormPicker<Value: Hashable>: View {
    @Environment(\.dynamicTypeSize) private var size
    var title: String
    @Binding var value: Value
    var choices: [(value: Value, title: String)]
    init(_ title: String, _ value: Binding<Value>, _ choices: [(Value, String)]) { (self.title, self._value, self.choices) = (title, value, choices.map { ($0.0, $0.1) }) }
    var body: some View {
        let now = choices.first { $0.value == value }?.title ?? "", layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(title).foregroundStyle(Theme.foreground)
            if !size.isAccessibilitySize { Spacer(minLength: 0) }
            HStack(spacing: 6) { Text(now).multilineTextAlignment(.trailing).lineLimit(2); Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)) }.foregroundStyle(Theme.primary)
        }.font(.pli(15)).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .opensMenu(title, value: now) { Picker(title, selection: $value) { ForEach(choices, id: \.value) { Text($0.title).tag($0.value) } }.pickerStyle(.inline).labelsHidden() }
            .listRowInsets(.vertical, 0)
    }
}
/// Une explication sous une carte.
struct Hint: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.pli(13)).foregroundStyle(Theme.muted) }
}

/// Ce que Gmail garde lui-même se lit d'abord, et se redemande si Gmail se tait.
private struct FromGmail<Content: View>: View {
    var box: Mailbox
    /// Les règles se lisent à part : illisibles, elles ne ferment que leur page.
    var needsRules = false
    @ViewBuilder var content: (MailSettings) -> Content
    @State private var settings: MailSettings?
    @State private var failure: String?
    @State private var attempt = 0
    var body: some View {
        Group {
            if let settings { content(settings) }
            else if let failure { EmptyState(title: "Cette page ne s’ouvre pas", text: failure, action: "Réessayer") { attempt += 1 }.frame(maxHeight: .infinity) }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background(Theme.chat).task(id: attempt) { failure = nil; do { let read = try await box.settings(); if needsRules, let error = read.rulesFailure { throw error }; settings = read } catch { if !Task.isCancelled { failure = explain(error) } } }
    }
}

/* --- Signature --- */

struct SignaturePage: View {
    var box: Mailbox
    var body: some View { FromGmail(box: box) { Signatures(box: box, drafts: $0.sendAs.map(SignatureDraft.init), first: $0.sendAs.firstIndex { $0.sendAsEmail == box.writesFrom } ?? 0) }.navigationTitle("Signature").navigationBarTitleDisplayMode(.inline) }
}
private struct Signatures: View {
    var box: Mailbox
    @State var drafts: [SignatureDraft]
    @State var first: Int
    @State private var busy = false
    @State private var error: String?
    @State private var asksReplace = false

    var body: some View {
        @Bindable var preferences = box.preferences
        SettingsForm(title: "Signature") {
            if drafts.indices.contains(first) {
                let draft = drafts[first]
                if drafts.count > 1 { Section { address } header: { Text("Adresse") } }
                Section {
                    if draft.canEdit { TextField("Signature", text: $drafts[first].text, prompt: Text("Écris ta signature").foregroundStyle(Theme.muted), axis: .vertical).lineLimit(4...12).id(draft.id) }
                    else { Text(draft.text.isEmpty ? "Aucune signature" : draft.text).foregroundStyle(draft.text.isEmpty ? Theme.muted : Theme.foreground); Link("Ouvrir dans Gmail", destination: URL(string: "https://mail.google.com/mail/#settings/general")!) }
                } footer: {
                    if let error { Text(error).font(.pli(13)).foregroundStyle(Theme.destructive) }
                    else if !draft.canEdit { Hint("Gmail ne laisse changer la signature de cette adresse que sur son site.") }
                    else if draft.formatted { Hint("Ta signature Gmail est mise en forme. Si tu la changes ici, elle sera enregistrée en texte simple.") }
                }
            }
            Section { Toggle("Signer aussi les réponses", isOn: $preferences.signReplies) }
        }
        .disabled(busy)
        .modifier(Unsaved(isOn: drafts.contains(where: \.changed), isSaving: busy) {
            // L'adresse qu'on regarde d'abord, puis celle qu'on a laissée en route.
            if !drafts[first].changed, let other = drafts.firstIndex(where: \.changed) { first = other }
            if drafts[first].formatted { asksReplace = true } else { save() }
        } cancel: { for index in drafts.indices { drafts[index].reset() }; error = nil })
        .alert("Remplacer la signature mise en forme ?", isPresented: $asksReplace) { Button("Remplacer", role: .destructive, action: save); Button("Annuler", role: .cancel) {} } message: { Text("Les images, les liens et la mise en forme de ta signature actuelle seront perdus.") }
    }
    /// Un menu à nous : celui du système décale l'adresse par rapport au reste de la page.
    private var address: some View {
        HStack(spacing: 8) {
            Text(drafts[first].id).foregroundStyle(Theme.foreground).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down").font(.pli(12)).foregroundStyle(Theme.muted)
        }.padding(.vertical, 8).frame(minHeight: 44).opensMenu("Adresse", value: drafts[first].id) { Picker("Adresse", selection: $first) { ForEach(drafts.indices, id: \.self) { Text(drafts[$0].id).tag($0) } }.pickerStyle(.inline).labelsHidden() }
            .listRowInsets(.vertical, 0)
    }
    private func save() {
        let index = first, draft = drafts[index]
        (busy, error) = (true, nil)
        Task { do { try await box.saveSignature(draft.id, draft.html); drafts[index].markSaved(); box.say("Signature enregistrée") } catch { self.error = explain(error) }; busy = false }
    }
}

/* --- Réponse d'absence --- */

struct VacationPage: View {
    var box: Mailbox
    var body: some View { FromGmail(box: box) { Absence(box: box, draft: VacationDraft($0.vacation)) }.navigationTitle("Réponse d’absence").navigationBarTitleDisplayMode(.inline) }
}
private struct Absence: View {
    var box: Mailbox
    @State var draft: VacationDraft
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        let isOn = draft.reply.enableAutoReply
        SettingsForm(title: "Réponse d’absence") {
            Section { Toggle("Répondre automatiquement", isOn: $draft.reply.enableAutoReply) } footer: { if !isOn, let error { Text(error).font(.pli(13)).foregroundStyle(Theme.destructive) } else { Hint(state) } }
            // Éteinte, elle n'a rien à régler.
            if isOn {
                Section {
                    Toggle("Premier jour", isOn: $draft.hasStart)
                    if draft.hasStart { DatePicker("Commence le", selection: $draft.start, displayedComponents: .date) }
                    Toggle("Dernier jour", isOn: $draft.hasEnd)
                    if draft.hasEnd { DatePicker("Finit le", selection: $draft.end, displayedComponents: .date) }
                }.environment(\.locale, Locale(identifier: "fr_FR"))
                Section {
                    TextField("Objet", text: $draft.reply.responseSubject, prompt: Text("Objet").foregroundStyle(Theme.muted))
                    TextField("Message", text: $draft.reply.responseBodyPlainText, prompt: Text("Indique quand tu seras de retour").foregroundStyle(Theme.muted), axis: .vertical).lineLimit(4...12)
                } footer: {
                    // Rien n'est encore écrit : c'est une indication, pas une erreur.
                    let isBlank = draft.reply.responseSubject.allSatisfy(\.isWhitespace) && draft.reply.responseBodyPlainText.allSatisfy(\.isWhitespace)
                    if let problem = error ?? draft.problem { Text(problem).font(.pli(13)).foregroundStyle(error == nil && isBlank ? Theme.muted : Theme.destructive) }
                }
                Section { Toggle("Seulement à mes contacts", isOn: $draft.reply.restrictToContacts) }
            }
        }
        .disabled(busy).motion(.snappy(duration: 0.2), value: [isOn, draft.hasStart, draft.hasEnd])
        .modifier(Unsaved(isOn: draft.changed, isBlocked: draft.problem != nil, isSaving: busy, save: save) { draft.reset(); error = nil })
    }
    /// L'interrupteur seul ne suffit pas : rien ne change dans Gmail avant l'enregistrement.
    private var state: String {
        switch (draft.reply.enableAutoReply, draft.isActive) {
        case (true, false): "Elle commencera une fois enregistrée."
        case (false, true): "Encore active. Elle s’arrêtera une fois enregistrée."
        default: "Gmail répond au plus une fois tous les quatre jours par personne, même iPhone éteint."
        }
    }
    private func save() {
        (busy, error) = (true, nil)
        Task { do { try await box.save(draft.value); draft.markSaved(); box.say(draft.isActive ? "Réponse automatique activée" : "Réponse automatique désactivée") } catch { self.error = explain(error) }; busy = false }
    }
}

/* --- Libellés --- */

/// Toucher modifie ; appuyer longuement prend le libellé pour le ranger ailleurs, comme dans la barre latérale.
/// La carte est faite ici : un formulaire sait changer l'ordre de ses lignes, pas en ranger une dans une autre.
struct LabelsPage: View {
    var box: Mailbox
    /// Tenue par la feuille des réglages : le nom pris passe aussi par-dessus la barre du titre.
    var drag: Drag
    @State private var editing: LabelDraft?
    /// Du bord de l'écran à la carte, puis de la carte à ses lignes.
    private static let edge: CGFloat = 16, inset: CGFloat = 20

    var body: some View {
        let rows = box.labelRows(matching: "")
        MovableList(box: box, drag: drag, margin: Self.edge + Self.inset) { box.labelRows(matching: "") } content: {
            VStack(alignment: .leading, spacing: 8) {
                VStack(spacing: 0) {
                    if rows.isEmpty { Text("Aucun libellé pour l’instant.").foregroundStyle(Theme.muted).padding(.horizontal, Self.inset).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                    ForEach(rows) { row in line(row, isLast: row.id == rows.last?.id) }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground)).clipShape(.rect(cornerRadius: 26, style: .continuous))
                if !rows.isEmpty { Hint(rows.count > 1 ? "Appuie longuement sur un libellé pour le déplacer. Posé sur un autre, il se range dedans, dans Gmail aussi." : "Touche un libellé pour le modifier.").padding(.horizontal, Self.inset) }
            }
            .padding(.horizontal, Self.edge).padding(.top, 10).padding(.bottom, 24)
        }
        .font(.pli(15)).background(Theme.chat).navigationTitle("Libellés").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { editing = LabelDraft() } label: { TopIcon("Nouveau libellé", "plus") } } }
        .sheet(item: $editing) { LabelEditor(box: box, draft: $0).modifier(Dress()) }
    }

    private func line(_ row: LabelRow, isLast: Bool) -> some View {
        let item = SideItem(.label, row.id), indent = CGFloat(min(row.depth, 6)) * Drag.indent
        return Button {
            // Le doigt qui vient de poser un libellé ne l'ouvre pas.
            if drag.isFree { editing = LabelDraft(row) }
        } label: {
            HStack(spacing: 14) { LabelDot(label: row.label); Text(row.title).foregroundStyle(Theme.foreground).multilineTextAlignment(.leading); Spacer(minLength: 0); Chevron() }
                .padding(.vertical, 8).frame(minHeight: 44).padding(.leading, Self.inset + indent).padding(.trailing, Self.inset)
        }
        .buttonStyle(.row)
        .accessibilityAction(named: "Monter") { box.nudge(item, down: false) }
        .accessibilityAction(named: "Descendre") { box.nudge(item, down: true) }
        .overlay(alignment: .bottom) { if !isLast { Divider().padding(.leading, Self.inset + indent + 26).padding(.trailing, Self.inset) } }
        .modifier(Movable(drag: drag, item: item, title: row.title, margin: Self.inset))
    }
}
struct Chevron: View { var body: some View { Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted.opacity(0.7)).accessibilityHidden(true) } }

private struct LabelEditor: View {
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    @State var draft: LabelDraft
    @State private var busy = false
    @State private var isDeleting = false
    @State private var error: String?
    @FocusState private var isNaming: Bool

    var body: some View {
        let problem = draft.problem(in: box.labels), parents = draft.parents(in: box.labels)
        var colors = LabelColors.all.map { ($0.name, $0.color) }
        if let own = draft.original?.shownColor, !colors.contains(where: { $0.1 == own }) { colors.append(("Couleur actuelle", own)) }
        return NavigationStack {
            SettingsForm(title: draft.original == nil ? "Nouveau libellé" : "Libellé") {
                Section { TextField("Nom", text: $draft.name, prompt: Text("ex. Factures").foregroundStyle(Theme.muted)).focused($isNaming).autocorrectionDisabled().submitLabel(.done) } header: { Text("Nom") } footer: { if let text = error ?? problem { Text(text).font(.pli(13)).foregroundStyle(Theme.destructive) } }
                Section("Couleur") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 6) {
                        ForEach(colors, id: \.0) { name, color in
                            Button { draft.color = color } label: {
                                Circle().fill(Color(uiColor: UIColor(hex: color.backgroundColor) ?? .systemGray)).frame(width: 36, height: 36).padding(4).overlay { if draft.color == color { Circle().strokeBorder(Theme.foreground, lineWidth: 2.5) } }.frame(maxWidth: .infinity, minHeight: 52).contentShape(.rect)
                            }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(draft.color == color ? .isSelected : [])
                        }
                    }
                }
                if !parents.isEmpty { Section { FormPicker("Rangé dans", $draft.parent, [("", "Aucun")] + parents.map { ($0.name, $0.name) }) } }
                if draft.original != nil { Section { FormAction("Supprimer le libellé…", isDanger: true) { isDeleting = true } } }
            }
            .disabled(busy).sensoryFeedback(.selection, trigger: draft.color)
            .task { if draft.original == nil { isNaming = true } }
            .toolbar {
                CancelItem(isOff: busy) { dismiss() }
                SaveItem(title: draft.original == nil ? "Créer" : "Enregistrer", isOff: busy || !draft.changed || problem != nil) { run { if let old = draft.original { try await box.updateLabel(old, name: draft.path, color: draft.color) } else { _ = try await box.createLabel(draft.path, draft.color) } } }
            }
            .alert("Supprimer « \(draft.original?.name ?? "") » ?", isPresented: $isDeleting) { Button("Supprimer", role: .destructive) { run { if let old = draft.original { try await box.deleteLabel(old) } } }; Button("Annuler", role: .cancel) {} } message: { Text("Le libellé sera retiré de Gmail. Tu gardes tous les messages.") }
        }.modifier(Holds(isOn: busy || draft.changed)).overlay(alignment: .bottom) { NoticeBar(box: box).padding(.bottom, 12) }
    }
    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        (busy, error) = (true, nil)
        Task { do { try await action(); dismiss() } catch { self.error = explain(error); busy = false } }
    }
}

/* --- Règles --- */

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
                            VStack(alignment: .leading, spacing: 3) { Text(words.when.prefix(1).uppercased() + words.when.dropFirst()).font(.pli(15, 550)).foregroundStyle(Theme.foreground); Text(words.then.prefix(1).uppercased() + words.then.dropFirst()).font(.pli(14)).foregroundStyle(Theme.muted) }.multilineTextAlignment(.leading)
                            Spacer(minLength: 0); Chevron()
                        }.contentShape(.rect)
                    }
                } } footer: { Hint("Gmail applique ces règles aux nouveaux messages, même quand Pli est fermé.") }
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
    @State private var busy = false
    @State private var isDeleting = false
    @State private var isTouched = false
    @State private var error: String?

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
            Section("Pli demande à Gmail de") {
                Toggle("L’archiver", isOn: $draft.archives)
                Toggle("Le marquer comme lu", isOn: $draft.reads)
                Toggle("L’ajouter aux favoris", isOn: $draft.stars)
                Toggle("Le mettre à la corbeille", isOn: $draft.trashes)
                FormPicker("Libellé", $draft.label, [("", "Aucun")] + own.map { ($0.id, $0.name) } + (draft.label.isEmpty || own.contains { $0.id == draft.label } ? [] : [(draft.label, "Libellé supprimé")]))
                if hasMore {
                    Toggle("Ne jamais le mettre en spam", isOn: $draft.sparesSpam)
                    FormPicker("Important", $draft.importance, RuleDraft.Importance.allCases.map { ($0, $0.title) })
                    FormPicker("Catégorie Gmail", $draft.category, [("", "Laisser Gmail décider")] + RuleDraft.categories.map { ($0.0, $0.1) })
                    let known = forwards + (draft.forward.isEmpty || forwards.contains(draft.forward) ? [] : [draft.forward])
                    if !known.isEmpty { FormPicker("Transférer à", $draft.forward, [("", "Personne")] + known.map { ($0, $0) }) }
                }
            }
            if !hasMore { Section { FormAction("Plus d’options") { withMotion { showsMore = true } } } }
            Section { Toggle("Aussi pour les e-mails déjà reçus", isOn: $everywhere).disabled(!canApply) } footer: { if let error { Text(error).font(.pli(13)).foregroundStyle(Theme.destructive) } }
            if rule != nil { Section { FormAction("Supprimer la règle…", isDanger: true) { isDeleting = true } } }
        }
        .disabled(busy).modifier(Holds(isOn: busy || isTouched)).onChange(of: draft) { isTouched = true }
        .toolbar {
            CancelItem(isOff: busy) { dismiss() }
            SaveItem(title: rule == nil ? "Créer" : "Enregistrer", isOff: busy || !draft.isReady || !(changed || everywhere && canApply)) { let (draft, all) = (draft, everywhere && canApply); run { try await box.saveRule(draft, replacing: rule, everywhere: all) } }
        }
        .onChange(of: draft.criteria) { everywhere = false }.onChange(of: draft.action) { everywhere = false }
        .task(id: draft.criteria) { await count() }.onChange(of: attempt) { Task { await count() } }
        .alert("Supprimer cette règle ?", isPresented: $isDeleting) { Button("Supprimer", role: .destructive) { if let rule { run { try await box.deleteRule(rule) } } }; Button("Annuler", role: .cancel) {} } message: { Text("Gmail ne l’appliquera plus aux prochains messages. Ceux déjà classés restent à leur place.") }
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
            Text(title).frame(minWidth: 76, alignment: .leading).accessibilityHidden(true)
            TextField(title, text: text, prompt: Text(hint).foregroundStyle(Theme.muted)).keyboardType(isAddress ? .emailAddress : .default).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done)
        }
    }
    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        (busy, error) = (true, nil)
        Task { do { try await action(); dismiss() } catch { self.error = explain(error); busy = false } }
    }
}
