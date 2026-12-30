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
                    page("Apparence", "circle.lefthalf.filled", 285) { LookPage() }
                    page("Inbox", "tray.fill", 255) { inbox }
                    if !app.session.isPresentation { page("Notifications", "bell.fill", 25) { notifications } }
                }
                Section {
                    page("Écrire et envoyer", "paperplane.fill", 235) { sending }
                    page("Réponses rapides", "text.bubble.fill", 225) { PhraseSettings(box: box) }
                    if !app.session.isPresentation { page("Signature", "signature", 200) { SignaturePage(box: box) } }
                    if !app.session.isPresentation { page("Réponse d’absence", "beach.umbrella.fill", 60) { VacationPage(box: box) } }
                }
                Section {
                    page("Libellés", "tag.fill", 150) { LabelsPage(box: box, drag: drag) }
                    page("Règles", "arrow.triangle.branch", 175) { RulesPage(box: box) }
                }
                Section {
                    if app.canShareTodos { page("Rappels", "checklist", 40) { todos } }
                    page("Mes chiffres", "chart.bar.fill", 320) { figures }
                    #if !PLI_PRESENTATION
                    page("Continuité", "iphone.and.arrow.right.inward", 205) { ContinuityPage(box: box) }
                    #endif
                    if !app.session.isPresentation { page("Confidentialité", "hand.raised.fill", 260) { privacy } }
                }
                Section { FormAction("Rétablir tous les réglages…", reset) }
                #if !PLI_PRESENTATION
                Section { Text(box.me.email).foregroundStyle(Theme.muted); FormAction(box.me.demo ? "Quitter la démo" : "Se déconnecter", isDanger: true, leave) } header: { Text("Compte") }
                #endif
            }
            .task(id: phase) { guard !app.session.isPresentation else { return }; isAsleep = UIApplication.shared.backgroundRefreshStatus != .available; isRefused = await app.alerts.isRefused() }
            .toolbar { CloseItem() }
        }
        .overlay(alignment: .bottom) { NoticeBar(box: box).padding(.bottom, 12) }
        .modifier(Holding(drag: drag))
    }

    /// Une rubrique : sa pastille de couleur, son nom, et sa page.
    private func page(_ title: String, _ symbol: String, _ hue: Double, @ViewBuilder _ content: @escaping () -> some View) -> some View {
        NavigationLink(destination: content) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.onBand(hue)).frame(width: 28, height: 28).background(Theme.band(hue), in: .circle).accessibilityHidden(true)
                // Plus grand, « Notifications » se coupait au milieu.
                Text(title).dynamicTypeSize(...DynamicTypeSize.accessibility3)
            }
        }
    }

    /* --- Les pages --- */

    private var inbox: some View {
        @Bindable var preferences = box.preferences
        @Bindable var swipes = app.inboxSwipes
        let actions = InboxSwipes.Action.allCases.map { ($0, $0.title) }
        return SettingsForm(title: "Inbox") {
            Section { FormPicker("Regrouper", Binding { preferences.grouping } set: { box.regroup($0) }, [(.person, "Par personne"), (.subject, "Par sujet")]) }
            Section {
                FormPicker("Vers la droite", $swipes.right, actions)
                FormPicker("Vers la gauche", $swipes.left, actions)
            } header: { Text("Balayage des discussions") } footer: {
                Hint("Glisse jusqu’au bout pour lancer l’action. Un geste plus court affiche les boutons.")
            }
            Section {
                Toggle("Prioriser des catégories", isOn: Binding { preferences.splitsInbox } set: { box.split($0) })
                if preferences.splitsInbox { ForEach(Shelf.optional, id: \.self) { side in Toggle(side.title, isOn: Binding { preferences.extraShelves.contains(side) } set: { box.separate(side, $0) }) } }
            } header: { Text("Menu « \(Criteria.Kind.automatic.title) »") } footer: { Hint("Les catégories choisies apparaissent en premier dans le menu. « \(Criteria.Kind.automatic.title) » regroupe les notifications, les réseaux sociaux, les publicités et les newsletters.") }
            Section { Toggle("Ignorer les invitations d’agenda", isOn: Binding { preferences.ignoresInvitations } set: { box.ignoreInvitations($0) }) } footer: { Hint("Dans la liste des pièces jointes, elles sont repliées en bas.") }
            if !app.session.isPresentation {
                Section { FormPicker("Garder hors connexion", Binding { preferences.offline } set: { box.keepOffline($0) }, Offline.allCases.map { ($0, $0.title) }) } footer: { Hint("Les e-mails gardés sur cet iPhone s’ouvrent sans réseau, et sans attendre.") }
            }
            if box.isRearranged { Section { FormAction("Remettre les dossiers en ordre") { withMotion { box.resetOrder() } } } }
        }
    }

    private var sending: some View {
        @Bindable var preferences = box.preferences
        return SettingsForm(title: "Écrire et envoyer") {
            if box.me.aliases.count > 1 {
                Section { Picker("Adresse par défaut", selection: Binding { box.writesFrom } set: { box.writesFrom = $0 }) { ForEach(box.me.aliases, id: \.self) { Text($0).tag($0) } }.pickerStyle(.inline).labelsHidden() } header: { Text("Adresse par défaut") } footer: { Hint("Pour tes nouveaux messages. Une réponse part de l’adresse qui a reçu l’e-mail.") }
            }
            Section { FormPicker("Temps pour annuler", $preferences.undoSeconds, [(0, "Jamais")] + [5, 10, 20, 30].map { ($0, "\($0) secondes") }) } footer: { Hint("Le message part une fois ce temps passé.") }
        }
    }

    private var notifications: some View {
        SettingsForm(title: "Notifications") {
            Section {
                Toggle("Nouveaux messages", isOn: Binding { box.preferences.notifications && !isRefused } set: { announce($0) }).disabled(isAsking)
                if box.preferences.notifications, !isRefused, isAsleep { FormAction("Laisser Pli s’actualiser en arrière-plan") { UIApplication.shared.openSettings() } }
                if isRefused { FormAction("Autoriser dans Réglages") { UIApplication.shared.openSettings(UIApplication.openNotificationSettingsURLString) } }
            } footer: {
                Hint(isRefused ? "Les notifications de Pli sont coupées sur cet iPhone. Tes tâches datées ne s’annoncent pas non plus." : isAsleep && box.preferences.notifications ? "L’actualisation en arrière-plan est coupée : Pli ne peut pas relever le courrier quand il est fermé. Active-la dans Réglages." : "Seulement les messages de personnes. L’iPhone choisit quand Pli relève le courrier : l’avis peut arriver bien après le message. Tes tâches datées s’annoncent toujours à l’heure.")
            }
        }
    }

    private var todos: some View {
        SettingsForm(title: "Rappels") {
            Section {
                Toggle("Synchroniser avec Rappels", isOn: Binding { box.preferences.copiesTodos && refusal != .noAccess } set: { share($0) }).disabled(isLinking)
                if refusal == .noAccess { FormAction("Autoriser dans Réglages") { UIApplication.shared.openSettings() } }
            } footer: { Hint(sharing) }
        }
    }

    private var figures: some View {
        @Bindable var preferences = box.preferences
        return SettingsForm(title: "Mes chiffres") {
            Section { Toggle("Montrer mes chiffres", isOn: $preferences.countsWeek) } footer: { Hint("La courbe de tes mails et ta semaine, dans l’onglet Aujourd’hui. Rien que des nombres, gardés sur cet iPhone.") }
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
        case .unwritable: box.preferences.copiesTodos ? "Rappels ne répond pas bien. Pli réessaiera au prochain changement." : "Rappels ne répond pas bien. Réessaie dans un instant."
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
        let details = app.session.isPresentation
            ? "L’apparence et les réglages de la démo reviennent comme au premier jour. Tes messages et tes tâches ne changent pas."
            : "L’apparence, l’adresse par défaut, le temps pour annuler un envoi, les images, les logos, tes chiffres, les gestes de balayage, le rangement d’Inbox et l’ordre des dossiers reviennent comme au premier jour.\n\nTes e-mails, tes tâches, tes libellés, tes règles, tes vues, ta signature, les notifications et ce que tu gardes hors connexion ne changent pas."
        app.ask("Rétablir les réglages par défaut ?", details, "Rétablir") {
            box.resetSettings()
            app.inboxSwipes.reset()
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
            // Ce qui attendait part d'abord : cela peut prendre quelques secondes.
            if box.hasUnsent { box.say("Déconnexion…") }
            Task { if await !app.signOut(losing: losing) { box.say("Un message vient d’être gardé : recommence pour partir quand même.") } }
        }
    }
}
