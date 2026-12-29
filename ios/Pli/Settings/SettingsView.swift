import PliKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    var box: Mailbox
    /// L'iPhone refuse à Pli de prévenir : seul l'écran Réglages du système peut le changer.
    @State private var isRefused = false
    /// L'iPhone ne laisse pas Pli relever le courrier quand il est fermé.
    @State private var isAsleep = false
    @State private var isAsking = false
    /// Rappels a refusé, ou ne répond pas.
    @State private var trouble: MirrorTrouble?
    @State private var isLinking = false
    /// Le libellé qu'on déplace, dans la page Libellés.
    @State private var drag = Drag()

    var body: some View {
        NavigationStack {
            SettingsForm(title: "Réglages") {
                Section {
                    page("Apparence", "circle.lefthalf.filled", 285) { looks }
                    page("Inbox", "tray.fill", 255) { inbox }
                    page("Notifications", "bell.fill", 25) { notifications }
                }
                Section {
                    page("Écrire et envoyer", "paperplane.fill", 235) { sending }
                    page("Signature", "signature", 200) { SignaturePage(box: box) }
                    page("Réponse d’absence", "beach.umbrella.fill", 60) { VacationPage(box: box) }
                }
                Section {
                    page("Libellés", "tag.fill", 150) { LabelsPage(box: box, drag: drag) }
                    page("Règles", "arrow.triangle.branch", 175) { RulesPage(box: box) }
                }
                Section {
                    if app.canShareTodos { page("Rappels", "checklist", 40) { todos } }
                    page("Mes chiffres", "chart.bar.fill", 320) { figures }
                    page("Confidentialité", "hand.raised.fill", 260) { privacy }
                }
                Section { FormAction("Rétablir tous les réglages…", reset) }
                Section { Text(box.me.email).foregroundStyle(Theme.muted); FormAction(box.me.demo ? "Quitter la démo" : "Se déconnecter", isDanger: true, leave) } header: { Text("Compte") }
            }
            .task(id: phase) { isAsleep = UIApplication.shared.backgroundRefreshStatus != .available; isRefused = await app.alerts.isRefused() }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer", systemImage: "xmark") { dismiss() } } }
        }
        .overlay(alignment: .bottom) { NoticeBar(box: box).padding(.bottom, 12) }
        .modifier(Holding(drag: drag))
    }

    /// Une rubrique : son carré de couleur, son nom, et sa page.
    private func page(_ title: String, _ symbol: String, _ hue: Double, @ViewBuilder _ content: @escaping () -> some View) -> some View {
        NavigationLink(destination: content) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.onBand(hue)).frame(width: 28, height: 28).background(Theme.band(hue), in: .rect(cornerRadius: 8, style: .continuous)).accessibilityHidden(true)
                // Plus grand, « Notifications » se coupait au milieu.
                Text(title).dynamicTypeSize(...DynamicTypeSize.accessibility3)
            }
        }
    }

    /* --- Les pages --- */

    private var looks: some View {
        @Bindable var look = Look.shared
        return SettingsForm(title: "Apparence") {
            Section {
                Picker("Mode", selection: $look.appearance) { ForEach(Look.Appearance.allCases) { Text($0.title).tag($0) } }.id(look.theme)
                Picker("Couleurs", selection: $look.theme) { ForEach(ThemeChoice.allCases) { Text($0.title).tag($0) } }.id(look.theme)
            }
            Section { Toggle("Assombrir les e-mails en mode sombre", isOn: $look.darkensMail) }
        }
    }

    private var inbox: some View {
        @Bindable var preferences = box.preferences
        return SettingsForm(title: "Inbox") {
            Section { Picker("Regrouper", selection: Binding { preferences.grouping } set: { box.regroup($0) }) { Text("Par personne").tag(Grouping.person); Text("Par sujet").tag(Grouping.subject) } }
            Section {
                Toggle(Shelf.news.title, isOn: Binding { preferences.splitsInbox } set: { box.split($0) })
                if preferences.splitsInbox { ForEach(Shelf.optional, id: \.self) { side in Toggle(side.title, isOn: Binding { preferences.extraShelves.contains(side) } set: { box.separate(side, $0) }) } }
            } header: { Text("Boutons au-dessus de la liste") } footer: { Hint(preferences.splitsInbox ? "« Tous les mails » montre toujours tout. Une catégorie sans bouton se range dans Notifications." : "Seulement « Tous les mails ».") }
            Section { Toggle("Ignorer les invitations d’agenda", isOn: Binding { preferences.ignoresInvitations } set: { box.ignoreInvitations($0) }) } footer: { Hint("Dans la liste des pièces jointes, elles sont repliées en bas.") }
            Section { Picker("Garder hors connexion", selection: Binding { preferences.offline } set: { box.keepOffline($0) }) { ForEach(Offline.allCases) { Text($0.title).tag($0) } } } footer: { Hint("Les e-mails gardés sur cet iPhone s’ouvrent sans réseau, et sans attendre.") }
            if box.isRearranged { Section { FormAction("Remettre les dossiers en ordre") { withAnimation { box.resetOrder() } } } }
        }
    }

    private var sending: some View {
        @Bindable var preferences = box.preferences
        return SettingsForm(title: "Écrire et envoyer") {
            if box.me.aliases.count > 1 {
                Section { Picker("Adresse par défaut", selection: Binding { box.writesFrom } set: { box.writesFrom = $0 }) { ForEach(box.me.aliases, id: \.self) { Text($0).tag($0) } }.pickerStyle(.inline).labelsHidden() } header: { Text("Adresse par défaut") } footer: { Hint("Pour tes nouveaux messages. Une réponse part de l’adresse qui a reçu l’e-mail.") }
            }
            Section { Picker("Temps pour annuler", selection: $preferences.undoSeconds) { Text("Jamais").tag(0); ForEach([5, 10, 20, 30], id: \.self) { Text("\($0) s").tag($0) } } } footer: { Hint("Le message part une fois ce temps passé.") }
        }
    }

    private var notifications: some View {
        SettingsForm(title: "Notifications") {
            Section {
                Toggle("Nouveaux messages", isOn: Binding { box.preferences.notifications && !isRefused } set: { announce($0) }).disabled(isAsking)
                if box.preferences.notifications, !isRefused, isAsleep { FormAction("Laisser Pli s’actualiser en arrière-plan") { if let page = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(page) } } }
                if isRefused { FormAction("Autoriser dans Réglages") { if let page = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(page) } } }
            } footer: {
                Hint(isRefused ? "Les notifications de Pli sont coupées sur cet iPhone. Tes tâches datées ne s’annoncent pas non plus." : isAsleep && box.preferences.notifications ? "L’actualisation en arrière-plan est coupée : Pli ne peut pas relever le courrier quand il est fermé. Active-la dans Réglages." : "Seulement les messages de personnes. L’iPhone choisit quand Pli relève le courrier : l’avis peut arriver bien après le message. Tes tâches datées s’annoncent toujours à l’heure.")
            }
        }
    }

    private var todos: some View {
        SettingsForm(title: "Rappels") {
            Section {
                Toggle("Synchroniser avec Rappels", isOn: Binding { box.preferences.copiesTodos && refusal != .noAccess } set: { share($0) }).disabled(isLinking)
                if refusal == .noAccess { FormAction("Autoriser dans Réglages") { if let page = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(page) } } }
            } footer: { Hint(sharing) }
        }
    }

    private var figures: some View {
        @Bindable var preferences = box.preferences
        return SettingsForm(title: "Mes chiffres") {
            Section { Toggle("Montrer mes chiffres", isOn: $preferences.countsWeek) } footer: { Hint("La courbe de tes mails et ta semaine, en bas de l’Accueil. Rien que des nombres, gardés sur cet iPhone.") }
            if !box.journal.isEmpty { Section { FormAction("Repartir de zéro…") { app.ask("Repartir de zéro ?", "Les nombres de ta semaine s’effacent. Tes e-mails ne changent pas.", "Effacer") { box.clearJournal() } } } }
        }
    }

    private var privacy: some View {
        @Bindable var preferences = box.preferences
        return SettingsForm(title: "Confidentialité") {
            Section { Toggle("Bloquer les images distantes", isOn: $preferences.blockImages) } footer: { Hint("Une image distante prévient l’expéditeur que tu as ouvert son e-mail.") }
            Section { Toggle("Logos des entreprises", isOn: $preferences.showsLogos) }
        }
    }

    private var refusal: MirrorTrouble? { trouble ?? box.mirrorTrouble }
    private var sharing: String {
        switch refusal {
        case .noAccess: "Pli n’a pas accès à Rappels sur cet iPhone : tes tâches restent ici."
        case .noList: "La liste « Pli » a été effacée dans Rappels. Tes tâches sont toujours ici."
        case .unwritable: "Rappels ne répond pas bien. Pli réessaiera au prochain changement."
        case nil where !box.preferences.copiesTodos: "Tes tâches restent dans Pli. Synchronisées, elles seraient aussi dans la liste « Pli » de l’app Rappels, sur tous tes appareils connectés à iCloud."
        case nil: "Tes tâches sont dans la liste « Pli » de l’app Rappels, sur tous tes appareils connectés à iCloud. Cochées sur l’un, elles le sont partout. Un rappel que tu écris dans cette liste arrive aussi dans Pli."
        }
    }
    private func share(_ on: Bool) {
        (isLinking, trouble) = (true, nil)
        Task { trouble = await app.shareTodos(on); isLinking = false }
    }
    private func announce(_ on: Bool) {
        guard on else { return box.preferences.notifications = false }
        isAsking = true
        Task {
            box.preferences.notifications = await app.alerts.allow()
            isRefused = await app.alerts.isRefused()
            isAsking = false
        }
    }
    private func reset() {
        app.ask("Rétablir les réglages par défaut ?", "L’apparence, le temps pour annuler un envoi, les images, les logos, tes chiffres, le rangement d’Inbox et l’ordre des dossiers reviennent comme au premier jour.\n\nTes e-mails, tes tâches, tes libellés, tes règles, tes vues, ta signature et les notifications ne changent pas.", "Rétablir") {
            box.resetSettings()
            box.preferences.showsLogos = true
            Look.shared.reset()
        }
    }
    /// La question cite ce que Gmail n'a pas encore : on part en le sachant.
    private func leave() {
        let text = box.me.demo ? "La démo repartira de zéro la prochaine fois." : box.unsent.map { "Gmail n’a pas encore reçu \($0). Ce serait perdu." } ?? "La copie de tes e-mails gardée sur cet iPhone sera effacée. Rien ne change dans Gmail."
        app.ask(box.me.demo ? "Quitter la démo ?" : "Se déconnecter ?", text, box.me.demo ? "Quitter" : "Se déconnecter") {
            app.showsSettings = false
            let losing = Set(box.unsaved.map(\.id))
            Task { if await !app.session.signOut(losing: losing) { box.say("Un message vient d’être gardé : recommence pour partir quand même.") } }
        }
    }
}
