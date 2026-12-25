import PliKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.settingsTab) {
            Group { GeneralSettings(preferences: app.session.preferences) }.tabItem { Label("Général", systemImage: "gearshape") }.tag(SettingsTab.general)
            LookSettings().tabItem { Label("Apparence", systemImage: "paintpalette") }.tag(SettingsTab.look)
            Group { online { SignatureSettings(box: $0, settings: $1) } }.tabItem { Label("Signature", systemImage: "signature") }.tag(SettingsTab.signature)
            Group { online { VacationSettings(box: $0, settings: $1) } }.tabItem { Label("Absence", systemImage: "airplane") }.tag(SettingsTab.vacation)
            Group { online { FilterSettings(box: $0, settings: $1) } }.tabItem { Label("Règles", systemImage: "wand.and.stars") }.tag(SettingsTab.filters)
            Group { if let box = app.box { LabelSettings(box: box) } else { signedOut } }.tabItem { Label("Libellés", systemImage: "tag") }.tag(SettingsTab.labels)
            Group { AccountSettings() }.tabItem { Label("Compte", systemImage: "person.crop.circle") }.tag(SettingsTab.account)
        }.frame(width: 580, height: 520)
    }
    @ViewBuilder private func online(@ViewBuilder _ content: @escaping (Mailbox, MailSettings) -> some View) -> some View {
        if let box = app.box { Online(box: box, content: content) } else { signedOut }
    }
    private var signedOut: some View { EmptyState(title: "Aucune boîte ouverte", text: "Connecte Gmail ou ouvre la démo pour régler ta boîte.", seed: "pli").frame(maxWidth: .infinity, maxHeight: .infinity) }
}

/// Lit les réglages chez Gmail avant de les montrer.
private struct Online<Content: View>: View {
    var box: Mailbox
    @ViewBuilder var content: (Mailbox, MailSettings) -> Content
    @State private var settings: MailSettings?
    @State private var error: String?
    @State private var attempt = 0
    var body: some View {
        Group {
            if let settings { content(box, settings) }
            else if let error { LoadError(message: error) { self.error = nil; attempt += 1 } }
            else { ProgressView().controlSize(.small) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: attempt) { do { settings = try await box.settings() } catch is CancellationError {} catch { self.error = explain(error) } }
    }
}

/// Un bouton qui enregistre, et dit ce qui s'est passé à côté.
private struct SaveRow: View {
    var title = "Enregistrer"
    var disabled: Bool
    var done: String
    var save: () async throws -> Void
    @State private var busy = false
    @State private var result: (text: String, isError: Bool)?
    var body: some View {
        HStack {
            Button(busy ? "Enregistrement…" : title) {
                (busy, result) = (true, nil)
                Task {
                    do { try await save(); result = (done, false) } catch { result = (explain(error), true) }
                    busy = false
                }
            }.disabled(disabled || busy)
            if let result { Text(result.text).font(.callout).foregroundStyle(result.isError ? Theme.destructive : Theme.muted) }
        }
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var app
    @Bindable var preferences: Preferences
    @State private var refused = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding { app.session.preferences.splitsInbox } set: { app.split($0) }) { Text("Séparer les personnes et les notifications"); Text("Newsletters, reçus et alertes vont à part. La pastille du Dock et les alertes du Mac ne signalent plus que les personnes.") }
                Picker(selection: Binding { preferences.grouping } set: { grouping in if let box = app.box { box.regroup(grouping) } else { preferences.grouping = grouping } }) {
                    Text("Par personne").tag(Grouping.person); Text("Par sujet").tag(Grouping.subject)
                } label: { Text("Regrouper les discussions"); Text("Par personne, comme une messagerie. Par sujet, comme Gmail.") }
            }
            Section {
                Picker("Délai pour annuler un envoi", selection: $preferences.undoSeconds) { Text("Aucun").tag(0); ForEach([5, 10, 30], id: \.self) { Text("\($0) secondes").tag($0) } }
                Toggle(isOn: $preferences.enterSends) { Text("Entrée envoie le message"); Text("Maj + Entrée passe à la ligne.") }
            }
            Section {
                Toggle(isOn: $preferences.blockImages) { Text("Bloquer les images distantes"); Text("Empêche les expéditeurs de savoir que tu as ouvert leur e-mail.") }
                Toggle(isOn: Binding(get: { preferences.notifications }, set: { setNotifications($0) })) { Text("Notifications"); Text("Tant que Pli est ouvert, même fenêtre fermée.") }
                if refused { Text("Les notifications de Pli sont refusées dans les Réglages Système, rubrique Notifications.").font(.callout).foregroundStyle(Theme.destructive) }
            }
        }.formStyle(.grouped)
    }
    private func setNotifications(_ on: Bool) {
        guard on else { preferences.notifications = false; refused = false; return }
        Task {
            let allowed = await (NSApp.delegate as? AppDelegate)?.allowNotifications() ?? false
            (preferences.notifications, refused) = (allowed, !allowed)
        }
    }
}

private struct SignatureSettings: View {
    var box: Mailbox
    var settings: MailSettings
    @State private var email = ""
    @State private var text = ""
    @State private var saved = ""
    @State private var isReplaced = false

    private var current: String { settings.sendAs.first { $0.sendAsEmail == email }?.signature ?? "" }
    private var isStyled: Bool { current.range(of: #"<(img|table|a|b|strong|span|font)\b"#, options: [.regularExpression, .caseInsensitive]) != nil }

    var body: some View {
        @Bindable var preferences = box.preferences
        Form {
            Section {
                if settings.sendAs.count > 1 { Picker("Adresse", selection: $email) { ForEach(settings.sendAs, id: \.sendAsEmail) { Text($0.sendAsEmail).tag($0.sendAsEmail) } } }
                TextEditor(text: $text).longText(110).accessibilityLabel("Signature")
                if isStyled && !isReplaced { Text("Ta signature actuelle contient une mise en forme. L'enregistrer ici la remplace par du texte simple.").font(.callout).foregroundStyle(.secondary) }
                SaveRow(disabled: text == saved, done: "Signature enregistrée dans Gmail") {
                    try await box.saveSignature(email, escapeHtml(text.trimmingCharacters(in: .whitespacesAndNewlines)).replacingOccurrences(of: "\n", with: "<br>"))
                    (saved, isReplaced) = (text, true)
                }
            }
            Section { Toggle(isOn: $preferences.signReplies) { Text("Signer aussi les réponses"); Text("Un nouveau sujet est toujours signé. Dans une discussion, la signature alourdit chaque bulle.") } }
        }
        .formStyle(.grouped)
        .onAppear { email = (settings.sendAs.first { $0.isDefault == true } ?? settings.sendAs.first)?.sendAsEmail ?? "" }
        .onChange(of: email) { saved = Reader.plainSignature(current); text = saved; isReplaced = false }
    }
}

private struct VacationSettings: View {
    var box: Mailbox
    @State private var vacation: Vacation
    @State private var hasStart: Bool
    @State private var hasEnd: Bool
    @State private var start: Date
    @State private var end: Date

    init(box: Mailbox, settings: MailSettings) {
        self.box = box
        func date(_ value: String?) -> Date? { value.flatMap(Double.init).map { Date(timeIntervalSince1970: $0 / 1000) } }
        let (from, until) = (date(settings.vacation.startTime), date(settings.vacation.endTime))
        _vacation = State(initialValue: settings.vacation)
        _hasStart = State(initialValue: from != nil)
        _hasEnd = State(initialValue: until != nil)
        _start = State(initialValue: from ?? Date())
        // Gmail s'arrête au début du jour indiqué ; on affiche le dernier jour d'absence, plus parlant.
        _end = State(initialValue: until?.addingTimeInterval(-43_200) ?? Date().addingTimeInterval(7 * 86_400))
    }

    private var day: Calendar { .current }
    private var isWrong: Bool { hasStart && hasEnd && day.startOfDay(for: end) < day.startOfDay(for: start) }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $vacation.enableAutoReply) { Text("Répondre automatiquement"); Text("Gmail répond une fois par personne, tous les 4 jours au plus.") }
                HStack { Toggle("Premier jour", isOn: $hasStart); Spacer(); DatePicker("Premier jour", selection: $start, displayedComponents: .date).labelsHidden().disabled(!hasStart) }
                HStack { Toggle("Dernier jour", isOn: $hasEnd); Spacer(); DatePicker("Dernier jour", selection: $end, displayedComponents: .date).labelsHidden().disabled(!hasEnd) }
                if isWrong { Text("Le dernier jour doit suivre le premier.").font(.callout).foregroundStyle(Theme.destructive) }
            }
            Section("Message envoyé") {
                TextField("Objet", text: $vacation.responseSubject, prompt: Text("Absence jusqu'à lundi"))
                TextEditor(text: $vacation.responseBodyPlainText).longText(90).accessibilityLabel("Message d'absence")
                Toggle("Répondre seulement à mes contacts", isOn: $vacation.restrictToContacts)
                SaveRow(disabled: isWrong || (vacation.enableAutoReply && (vacation.responseBodyPlainText + vacation.responseSubject).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty), done: vacation.enableAutoReply ? "Réponse d'absence activée" : "Réponse d'absence désactivée") {
                    let day = day
                    func stamp(_ date: Date) -> String { String(Int(day.startOfDay(for: date).timeIntervalSince1970 * 1000)) }
                    vacation.startTime = hasStart ? stamp(start) : nil
                    vacation.endTime = hasEnd ? stamp(day.date(byAdding: .day, value: 1, to: end) ?? end) : nil
                    try await box.save(vacation)
                }
            }
        }.formStyle(.grouped)
    }
}

private struct FilterStep: Identifiable, Hashable {
    var id: String { title }
    var title: String
    var add: String?
    var remove: String?
    static let all = [
        FilterStep(title: "Ne pas afficher dans la boîte de réception", remove: "INBOX"), FilterStep(title: "Marquer comme lu", remove: "UNREAD"), FilterStep(title: "Ajouter aux favoris", add: "STARRED"),
        FilterStep(title: "Mettre à la corbeille", add: "TRASH"), FilterStep(title: "Ne jamais classer en spam", remove: "SPAM"),
    ]
}

private struct FilterSettings: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @State private var rules: [FilterRule]
    @State private var creating = false
    @State private var deleting: FilterRule?
    @State private var error: String?
    @State private var from = ""
    @State private var subject = ""
    @State private var words = ""
    @State private var hasFile = false
    @State private var steps: Set<FilterStep> = []
    @State private var label = ""

    init(box: Mailbox, settings: MailSettings) { self.box = box; _rules = State(initialValue: settings.filters) }

    private func clean(_ text: String) -> String? { let text = text.trimmingCharacters(in: .whitespaces); return text.isEmpty ? nil : text }
    private var isReady: Bool { (clean(from) != nil || clean(subject) != nil || clean(words) != nil || hasFile) && (!steps.isEmpty || !label.isEmpty) }

    var body: some View {
        Form {
            if creating { form } else {
                Section { Button("Nouvelle règle", systemImage: "plus") { creating = true } } footer: { note }
            }
            if let error { Text(error).foregroundStyle(Theme.destructive) }
            if !rules.isEmpty {
                Section("Tes règles") {
                    ForEach(rules) { rule in
                        let text = describe(rule)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) { Text(text.when.prefix(1).uppercased() + text.when.dropFirst()); Label(text.then, systemImage: "arrow.right").font(.callout).foregroundStyle(.secondary) }
                            Spacer()
                            Button("Supprimer", systemImage: "trash") { deleting = rule }.rowIcon().accessibilityLabel("Supprimer la règle \(text.when)")
                        }
                    }
                }
            } else if !creating { Text("Aucune règle pour l'instant.").foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
        .onChange(of: app.filterFrom, initial: true) { _, sender in if let sender { (from, creating, app.filterFrom) = (sender, true, nil) } }
        .confirmationDialog("Supprimer cette règle ?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { rule in
            Button("Supprimer la règle", role: .destructive) { Task { do { try await box.deleteFilter(rule); rules.removeAll { $0.id == rule.id } } catch { self.error = explain(error) } } }
        } message: { Text("Les prochains messages (\(describe($0).when)) ne seront plus rangés tout seuls. Ceux déjà rangés ne bougent pas.") }
    }

    private var note: some View {
        Text("Une règle range les nouveaux messages dès leur arrivée, même quand Pli est fermé. Ce sont les filtres de ton compte Gmail.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var form: some View {
        Section("Quand un message arrive") {
            TextField("De", text: $from, prompt: Text("nom@exemple.fr"))
            TextField("Objet", text: $subject, prompt: Text("facture"))
            TextField("Contient les mots", text: $words, prompt: Text("livraison"))
            Toggle("Avec une pièce jointe", isOn: $hasFile).toggleStyle(.checkbox)
        }
        Section {
            ForEach(FilterStep.all) { step in Toggle(step.title, isOn: Binding { steps.contains(step) } set: { if $0 { steps.insert(step) } else { steps.remove(step) } }).toggleStyle(.checkbox) }
            Picker("Ajouter un libellé", selection: $label) { Text("Aucun").tag(""); ForEach(box.labels.filter(\.isUser)) { Text($0.name).tag($0.id) } }
            actions
        } header: { Text("Faire ceci") } footer: { note }
    }

    private var actions: some View {
        HStack {
            SaveRow(title: "Créer la règle", disabled: !isReady, done: "") {
                let (add, remove) = (steps.compactMap(\.add) + (label.isEmpty ? [] : [label]), steps.compactMap(\.remove))
                try await box.createFilter(FilterCriteria(from: clean(from), subject: clean(subject), query: clean(words), hasAttachment: hasFile ? true : nil), FilterAction(addLabelIds: add.isEmpty ? nil : add, removeLabelIds: remove.isEmpty ? nil : remove))
                rules = try await box.settings().filters
                (creating, from, subject, words, hasFile, steps, label) = (false, "", "", "", false, [], "")
            }
            Button("Annuler") { creating = false }
        }
    }

    private func describe(_ rule: FilterRule) -> (when: String, then: String) {
        let c = rule.criteria
        let when = [c.from.map { "de \($0)" }, c.to.map { "à \($0)" }, c.subject.map { "objet « \($0) »" }, c.query.map { "contient « \($0) »" }, c.hasAttachment == true ? "avec pièce jointe" : nil].compactMap { $0 }
        let steps = FilterStep.all.filter { step in step.add.map { rule.action.addLabelIds?.contains($0) == true } ?? step.remove.map { rule.action.removeLabelIds?.contains($0) == true } ?? false }.map { $0.title.lowercased() }
        let names = (rule.action.addLabelIds ?? []).compactMap { id in box.labels.first { $0.id == id && $0.isUser }.map { "libellé « \($0.name) »" } }
        return (when.isEmpty ? "Critère créé dans Gmail" : when.joined(separator: ", "), (steps + names).isEmpty ? "Action créée dans Gmail" : (steps + names).joined(separator: ", "))
    }
}

private struct LabelSettings: View {
    var box: Mailbox
    @State private var editing: String?
    @State private var deleting: MailLabel?
    @State private var error: String?

    var body: some View {
        let own = box.labels.filter(\.isUser)
        Form {
            Section("Nouveau libellé") { LabelForm(box: box).id(own.count) }
            if let error { Text(error).foregroundStyle(Theme.destructive) }
            if own.isEmpty { Text("Crée ton premier libellé : un client, un projet, « À payer »…").foregroundStyle(.secondary) } else {
                Section("Tes libellés") {
                    ForEach(own) { label in
                        if editing == label.id { LabelForm(box: box, label: label) { editing = nil } } else {
                            HStack {
                                LabelDot(label: label, size: 11)
                                Text(label.name)
                                Spacer()
                                Button("Modifier", systemImage: "pencil") { editing = label.id }.rowIcon().accessibilityLabel("Modifier \(label.name)")
                                Button("Supprimer", systemImage: "trash") { deleting = label }.rowIcon().accessibilityLabel("Supprimer \(label.name)")
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Supprimer « \(deleting?.name ?? "") » ?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { label in
            Button("Supprimer le libellé", role: .destructive) { Task { do { try await box.deleteLabel(label) } catch { self.error = explain(error) } } }
        } message: { _ in Text("Le libellé disparaît de Gmail et de tous les messages. Les messages, eux, restent.") }
    }
}

private struct LabelForm: View {
    var box: Mailbox
    var label: MailLabel?
    var done: () -> Void = {}
    @State private var name = ""
    @State private var color = LabelColors.all[5].color
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Nom", text: $name, prompt: Text("Clients")).onSubmit(save)
            HStack(spacing: 7) {
                ForEach(LabelColors.all, id: \.name) { choice in
                    let on = choice.color == color
                    Button { color = choice.color } label: {
                        Circle().fill(Color(nsColor: NSColor(hex: choice.color.backgroundColor) ?? .gray)).frame(width: 20, height: 20)
                            .overlay { if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color(nsColor: NSColor(hex: choice.color.textColor) ?? .white)) } }
                    }.buttonStyle(.plain).help(choice.name).accessibilityLabel(choice.name).accessibilityAddTraits(on ? .isSelected : [])
                }
                Spacer()
                if label != nil { Button("Annuler", action: done) }
                Button(label == nil ? "Créer" : "Enregistrer", action: save).disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let error { Text(error).font(.callout).foregroundStyle(Theme.destructive) }
        }.onAppear { if let label { (name, color) = (label.name, label.shownColor) } }
    }
    private func save() {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !busy else { return }
        busy = true
        Task {
            do { if let label { try await box.updateLabel(label, name: name, color: color) } else { _ = try await box.createLabel(name, color); self.name = "" }; error = nil; done() }
            catch { self.error = explain(error) }
            busy = false
        }
    }
}

private struct AccountSettings: View {
    @Environment(AppModel.self) private var app
    @State private var asks = false
    var body: some View {
        Form {
            if let box = app.box {
                Section {
                    HStack(spacing: 12) {
                        Avatar(kind: .person, people: [Address(name: box.me.name, email: box.me.email)], size: 44)
                        VStack(alignment: .leading) { Text(box.me.name.isEmpty ? box.me.email : box.me.name).font(.headline); if !box.me.name.isEmpty { Text(box.me.email).foregroundStyle(.secondary) } }
                    }
                } footer: { Text(box.me.demo ? "Boîte de démonstration : personnes et messages sont inventés, rien ne quitte ce Mac." : "Pli parle directement à Gmail. L'accès est dans le Trousseau, et les messages déjà lus sont gardés sur ce Mac seulement.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                Section { Button(box.me.demo ? "Quitter la démo" : "Se déconnecter…", role: .destructive) { if box.me.demo { leave() } else { asks = true } } }
            } else { Text("Aucune boîte ouverte.").foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
        .confirmationDialog("Se déconnecter de Gmail ?", isPresented: $asks) { Button("Se déconnecter", role: .destructive, action: leave) } message: { Text("L'accès et la copie locale des messages sont effacés de ce Mac. Rien n'est supprimé dans Gmail.") }
    }
    private func leave() { Task { await app.session.signOut() } }
}

private extension TextEditor {
    func longText(_ height: CGFloat) -> some View {
        font(.body).scrollContentBackground(.hidden).frame(minHeight: height).padding(.vertical, 7).padding(.leading, 4)
            .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.separator) }
    }
}

private extension Button {
    /// Petite icône en bout de ligne, avec une vraie surface pour la viser.
    func rowIcon() -> some View { labelStyle(BigIcon()).buttonStyle(.borderless) }
}
private struct BigIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.icon.frame(width: 24, height: 24).contentShape(.rect) }
}
