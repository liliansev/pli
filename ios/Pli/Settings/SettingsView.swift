import PliKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox

    var body: some View {
        @Bindable var look = Look.shared
        @Bindable var preferences = box.preferences
        NavigationStack {
            Form {
                Section("Apparence") {
                    Picker("Mode", selection: $look.appearance) { ForEach(Look.Appearance.allCases) { Text($0.title).tag($0) } }
                    Picker("Couleurs", selection: $look.theme) { ForEach(ThemeChoice.allCases) { Text($0.title).tag($0) } }
                    Toggle("Assombrir les e-mails en mode sombre", isOn: $look.darkensMail)
                }
                Section("Envoyer") {
                    Picker("Temps pour annuler un envoi", selection: $preferences.undoSeconds) { ForEach([5, 10, 20, 30], id: \.self) { Text("\($0) s").tag($0) } }
                    Toggle("Signature dans les réponses", isOn: $preferences.signReplies)
                }
                Section { Toggle("Bloquer les images distantes", isOn: $preferences.blockImages); Toggle("Logos des entreprises", isOn: $preferences.showsLogos) } header: { Text("Lire") } footer: { Text("Une image distante prévient l’expéditeur que tu as ouvert son e-mail.").font(.pli(14)).foregroundStyle(Theme.muted) }
                Section { Text(box.me.email).foregroundStyle(Theme.muted); Button(box.me.demo ? "Quitter la démo" : "Se déconnecter", role: .destructive, action: leave) } header: { Text("Compte") }
            }
            .font(.pli(17)).scrollContentBackground(.hidden).background(Theme.chat).tint(Theme.primary)
            .navigationTitle("Réglages").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer", systemImage: "xmark") { dismiss() } } }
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
