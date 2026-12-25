import PliKit
import SwiftUI

struct GeneralSettings: View {
    @Environment(AppModel.self) private var app
    @Bindable var preferences: Preferences
    @State private var refused = false
    @State private var asking = false

    var body: some View {
        SettingsPage {
            SettingsGroup(title: "Boîte de réception") {
                SettingsRow(title: "Regrouper les discussions") {
                    Picker("Regrouper les discussions", selection: Binding { preferences.grouping } set: { grouping in
                        if let box = app.box { box.regroup(grouping) } else { preferences.grouping = grouping }
                    }) {
                        Text("Par personne").tag(Grouping.person)
                        Text("Par sujet").tag(Grouping.subject)
                    }.pickerStyle(.segmented).frame(width: 232)
                }
                Divider()
                SettingsToggle(title: "Séparer Contacts et Notifications",
                               detail: preferences.splitsInbox ? "Les alertes et la pastille du Dock concernent uniquement les contacts." : "Tous les messages arrivent dans la même liste.",
                               isOn: Binding { preferences.splitsInbox } set: { app.split($0) })
                    .disabled(app.box == nil)
                if preferences.splitsInbox {
                    Divider()
                    categories
                }
            }

            SettingsGroup(title: "Envoi") {
                SettingsRow(title: "Délai pour annuler un envoi") {
                    Picker("Délai pour annuler un envoi", selection: $preferences.undoSeconds) {
                        Text("Aucun").tag(0)
                        ForEach([5, 10, 30], id: \.self) { Text("\($0) s").tag($0).accessibilityLabel("\($0) secondes") }
                    }.pickerStyle(.segmented).frame(width: 232)
                }
                Divider()
                SettingsToggle(title: "Envoyer avec Entrée",
                               detail: preferences.enterSends ? "Maj + Entrée passe à la ligne." : "Entrée passe à la ligne. ⌘ + Entrée envoie le message.",
                               isOn: $preferences.enterSends)
            }

            SettingsGroup(title: "Confidentialité et alertes") {
                SettingsToggle(title: "Bloquer les images distantes", detail: "Limite le suivi des ouvertures par les expéditeurs.", isOn: $preferences.blockImages)
                Divider()
                SettingsToggle(title: "Notifications du Mac", detail: "Tant que Pli est ouvert, même si sa fenêtre est fermée.",
                               isOn: Binding { preferences.notifications } set: { setNotifications($0) })
                    .disabled(asking)
                if refused {
                    Text("Autorise les notifications de Pli dans Réglages Système > Notifications.")
                        .font(.callout).foregroundStyle(Theme.destructive).padding(.bottom, 10)
                }
            }
        }
    }

    private var categories: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                Text("Afficher séparément").font(.pli(13, 550))
                Spacer(minLength: 0)
                ForEach(Shelf.optional, id: \.self) { shelf in
                    Toggle(shelf.title, isOn: Binding { preferences.extraShelves.contains(shelf) } set: {
                        app.box?.separate(shelf, $0)
                    }).toggleStyle(.checkbox)
                }
            }
            Text("Les catégories décochées restent dans Notifications.").settingsHint()
        }
        .padding(.vertical, 10).disabled(app.box == nil)
    }

    private func setNotifications(_ on: Bool) {
        guard on else { preferences.notifications = false; refused = false; return }
        asking = true
        Task {
            let allowed = await (NSApp.delegate as? AppDelegate)?.allowNotifications() ?? false
            (preferences.notifications, refused, asking) = (allowed, !allowed, false)
        }
    }
}
