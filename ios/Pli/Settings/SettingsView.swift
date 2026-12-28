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

    var body: some View {
        @Bindable var look = Look.shared
        @Bindable var preferences = box.preferences
        NavigationStack {
            Form {
                Section("Apparence") {
                    Picker("Mode", selection: $look.appearance) { ForEach(Look.Appearance.allCases) { Text($0.title).tag($0) } }.id(look.theme)
                    Picker("Couleurs", selection: $look.theme) { ForEach(ThemeChoice.allCases) { Text($0.title).tag($0) } }.id(look.theme)
                    Toggle("Assombrir les e-mails en mode sombre", isOn: $look.darkensMail)
                }
                Section("Envoyer") {
                    Picker("Temps pour annuler un envoi", selection: $preferences.undoSeconds) { ForEach([5, 10, 20, 30], id: \.self) { Text("\($0) s").tag($0) } }.id(look.theme)
                    Toggle("Signature dans les réponses", isOn: $preferences.signReplies)
                }
                Section { Toggle("Bloquer les images distantes", isOn: $preferences.blockImages); Toggle("Logos des entreprises", isOn: $preferences.showsLogos) } header: { Text("Lire") } footer: { Text("Une image distante prévient l’expéditeur que tu as ouvert son e-mail.").font(.pli(14)).foregroundStyle(Theme.muted) }
                Section {
                    Toggle("Nouveaux messages", isOn: Binding { box.preferences.notifications && !isRefused } set: { announce($0) }).disabled(isAsking)
                    if box.preferences.notifications, !isRefused, isAsleep { Button("Laisser Pli s’actualiser en arrière-plan") { if let page = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(page) } } }
                    if isRefused { Button("Autoriser dans Réglages") { if let page = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(page) } } }
                } header: { Text("Notifications") } footer: {
                    Text(isRefused ? "Les notifications de Pli sont coupées sur cet iPhone. Tes tâches datées ne s’annoncent pas non plus." : isAsleep && box.preferences.notifications ? "L’actualisation en arrière-plan est coupée : Pli ne peut pas relever le courrier quand il est fermé. Active-la dans Réglages." : "Seulement les messages de personnes. L’iPhone choisit quand Pli relève le courrier : l’avis peut arriver bien après le message. Tes tâches datées s’annoncent toujours à l’heure.").font(.pli(14)).foregroundStyle(Theme.muted)
                }
                if app.canShareTodos {
                    Section {
                        Toggle("Partager avec mon Mac", isOn: Binding { box.preferences.copiesTodos && refusal != .noAccess } set: { share($0) }).disabled(isLinking)
                        if refusal == .noAccess { Button("Autoriser dans Réglages") { if let page = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(page) } } }
                    } header: { Text("À faire") } footer: { Text(sharing).font(.pli(14)).foregroundStyle(Theme.muted) }
                }
                Section {
                    if box.isRearranged { Button("Remettre les dossiers dans l’ordre de départ") { withAnimation { box.resetOrder() } } }
                    Button("Rétablir tous les réglages…", action: reset)
                } header: { Text("Réglages par défaut") }
                Section { Text(box.me.email).foregroundStyle(Theme.muted); Button(box.me.demo ? "Quitter la démo" : "Se déconnecter", role: .destructive, action: leave) } header: { Text("Compte") }
            }
            .font(.pli(17)).scrollContentBackground(.hidden).background(Theme.chat).tint(Theme.primary)
            .task(id: phase) { isAsleep = UIApplication.shared.backgroundRefreshStatus != .available; isRefused = await app.alerts.isRefused() }
            .navigationTitle("Réglages").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer", systemImage: "xmark") { dismiss() } } }
        }
    }
    private var refusal: MirrorTrouble? { trouble ?? box.mirrorTrouble }
    private var sharing: String {
        switch refusal {
        case .noAccess: "Pli n’a pas accès à Rappels sur cet iPhone : tes tâches restent ici."
        case .noList: "La liste « Pli » a été effacée dans Rappels. Tes tâches sont toujours ici."
        case .unwritable: "Rappels ne répond pas bien. Pli réessaiera au prochain changement."
        case nil: "Tes tâches passent par une liste « Pli » de l’app Rappels, avec iCloud. Active aussi la copie dans Rappels sur le Mac : ce que tu notes, coches ou supprimes d’un côté suit de l’autre."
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
        app.ask("Rétablir les réglages par défaut ?", "L’apparence, le temps pour annuler un envoi, les images, les logos et l’ordre des dossiers reviennent comme au premier jour.\n\nTes e-mails, tes tâches, tes libellés, ta signature et les notifications ne changent pas.", "Rétablir") {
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
