import PliKit
import SwiftUI

struct GeneralSettings: View {
    @Environment(AppModel.self) private var app
    @Bindable var preferences: Preferences
    @State private var refused = false
    @State private var asking = false
    @State private var forgets = false
    @State private var resets = false
    @State private var trouble: MirrorTrouble?
    @AppStorage("focusReading") private var focusReading = false
    @AppStorage(Sounds.key) private var sounds = true

    var body: some View {
        SettingsPage {
            if !app.session.isPresentation, let box = app.box { ContinuitySettings(box: box).id(box.preferenceScope) }
            SettingsGroup(title: "Inbox") {
                SettingsToggle(title: "Masquer les dossiers pendant la lecture", detail: "La barre latérale revient à la fermeture de la discussion.", isOn: $focusReading)
                Divider()
                SettingsChoice(title: "Regrouper", selection: Binding { preferences.grouping } set: { grouping in
                    if let box = app.box { box.regroup(grouping) } else { preferences.grouping = grouping }
                }, choices: [("Par personne", Grouping.person), ("Par sujet", .subject)])
                Divider()
                SettingsToggle(title: "Notifications dans la barre latérale",
                               detail: preferences.splitsInbox ? "Inbox réunit tous tes e-mails. Les alertes et la pastille du Dock ne concernent que les personnes." : "Tous tes e-mails sont dans Inbox, et chacun peut t’alerter.",
                               isOn: Binding { preferences.splitsInbox } set: { app.split($0) })
                    .disabled(app.box == nil)
                if preferences.splitsInbox {
                    Divider()
                    categories
                }
            }

            SettingsGroup(title: "Pièces jointes") {
                SettingsToggle(title: "Ignorer les invitations d’agenda",
                               detail: preferences.ignoresInvitations ? "Les fichiers .ics sont repliés en bas du volet Pièces jointes." : "Les fichiers .ics s’affichent avec les autres pièces jointes.",
                               isOn: Binding { preferences.ignoresInvitations } set: { on in
                    if let box = app.box { box.ignoreInvitations(on) } else { preferences.ignoresInvitations = on }
                })
            }

            SettingsGroup(title: "Envoi") {
                SettingsChoice(title: "Délai d’annulation", selection: $preferences.undoSeconds,
                               choices: [("Jamais", 0), ("5 s", 5), ("10 s", 10), ("30 s", 30)])
                Divider()
                SettingsToggle(title: "Envoyer avec Entrée",
                               detail: preferences.enterSends ? "Entrée envoie. ⌘ + Entrée archive aussi. Pendant le tri, ces deux gestes sont inversés. Maj + Entrée passe à la ligne." : "Entrée passe à la ligne. ⌘ + Entrée envoie. ⇧⌘ + Entrée archive aussi. Pendant le tri, ces deux envois sont inversés.",
                               isOn: $preferences.enterSends)
                if let box = app.box, box.me.aliases.count > 1 {
                    Divider()
                    SettingsRow(title: "Adresse par défaut", detail: "Pour tes nouveaux messages. Une réponse part de l’adresse qui a reçu l’e-mail.") {
                        PliMenu("Adresse par défaut", selection: Binding { box.writesFrom } set: { box.writesFrom = $0 }, box.me.aliases.map { ($0, $0) })
                    }
                }
            }

            SettingsGroup(title: "Faire le tri") {
                SettingsToggle(title: "Sons", detail: "Un petit son à chaque discussion réglée, un autre quand tout est traité.", isOn: $sounds)
                Divider()
                SettingsToggle(title: "Montrer mes chiffres", detail: "La courbe de tes mails et ta semaine, dans Aujourd’hui, sous « Statistiques ». Rien que des nombres, gardés sur ce Mac.", isOn: $preferences.countsWeek)
                if let box = app.box, !box.journal.isEmpty {
                    Button("Repartir de zéro…") { forgets = true }.buttonStyle(.pliWord).font(.pli(12.5, 600)).foregroundStyle(Theme.primary).padding(.bottom, 10)
                        .alert("Repartir de zéro ?", isPresented: $forgets) {
                            Button("Effacer", role: .destructive) { box.clearJournal() }
                            Button("Annuler", role: .cancel) {}
                        } message: { Text("Les nombres de ta semaine s’effacent. Tes e-mails ne changent pas.") }
                }
            }

            if !app.session.isPresentation {
                SettingsGroup(title: "À faire") {
                    SettingsToggle(title: "Synchroniser avec Rappels", detail: copyDetail,
                                   isOn: Binding { preferences.copiesTodos && app.canCopyTodos } set: { copyTodos($0) })
                        .disabled(asking || !app.canCopyTodos)
                    if let trouble = trouble ?? app.box?.mirrorTrouble { copyTrouble(trouble).padding(.bottom, 10) }
                }

                AISettings(preferences: preferences)

                SettingsGroup(title: "Confidentialité et alertes") {
                    SettingsToggle(title: "Bloquer les images distantes", detail: "Limite le suivi des ouvertures par les expéditeurs.", isOn: $preferences.blockImages)
                    Divider()
                    SettingsToggle(title: "Notifications du Mac", detail: "Pour les nouveaux messages, tant que Pli est ouvert, même sans fenêtre. Tes tâches datées s’annoncent toujours, même Pli fermé.",
                                   isOn: Binding { preferences.notifications } set: { setNotifications($0) })
                        .disabled(asking)
                    if refused {
                        NotificationsRefused().padding(.bottom, 10)
                    }
                }
            }

            SettingsGroup(title: "Réglages par défaut") {
                if let box = app.box, box.isRearranged {
                    SettingsRow(title: "Ordre de la barre latérale", detail: "Remet les lignes, les groupes et les libellés dans l’ordre de départ.") {
                        Button("Remettre") { box.resetOrder() }.buttonStyle(.pli)
                    }
                    Divider()
                }
                SettingsRow(title: "Tous les réglages", detail: "Général, Apparence et ordre de la barre latérale.") {
                    Button("Rétablir…") { resets = true }.buttonStyle(.pli)
                }
                .alert("Rétablir les réglages par défaut ?", isPresented: $resets) {
                    Button("Annuler", role: .cancel) {}
                    Button("Rétablir", role: .destructive) { app.resetSettings() }
                } message: {
                    Text("Général, Apparence et l’ordre de la barre latérale reviennent comme au premier jour.\n\nTes e-mails, tes tâches, tes vues, ta signature, tes règles et tes libellés ne changent pas. Les notifications du Mac et la synchronisation avec Rappels restent comme tu les as choisies.")
                }
            }
        }.task { await check() }
        // On revient peut-être de Réglages Système, où l'on vient de les autoriser.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await check() } }
    }

    private var copyDetail: String {
        app.canCopyTodos || app.box == nil ? "Tes tâches sont dans la liste « Pli » de l’app Rappels, sur tous tes appareils connectés à iCloud. Cochées sur l’un, elles le sont partout." : "Disponible avec ta boîte Gmail."
    }
    private func copyTodos(_ on: Bool) {
        (asking, trouble) = (true, nil)
        Task { trouble = await app.copyTodos(on); asking = false }
    }
    @ViewBuilder private func copyTrouble(_ trouble: MirrorTrouble) -> some View {
        switch trouble {
        case .noAccess: AccessRefused(text: "Ce Mac refuse à Pli l’accès à Rappels : tes tâches restent ici.", page: "com.apple.settings.PrivacySecurity.extension?Privacy_Reminders")
        case .noList: Text("La liste « Pli » a été effacée dans Rappels. Tes tâches sont toujours ici.").settingsHint()
        case .unwritable: Text("Rappels ne répond pas bien. Pli réessaiera au prochain changement.").font(.pli(12.5)).foregroundStyle(Theme.destructive).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Refusées par le Mac : ni les nouveaux messages ni les tâches datées ne s'annonceront.
    private func check() async { refused = await AppDelegate.shared?.notificationsAreRefused() == true }

    private var categories: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Afficher aussi").font(.pli(13.5, 550))
            Text("Les catégories décochées restent dans Notifications.").settingsHint()
            HStack(spacing: 20) {
                ForEach(Shelf.optional, id: \.self) { shelf in
                    Toggle(shelf.title, isOn: Binding { preferences.extraShelves.contains(shelf) } set: {
                        app.box?.separate(shelf, $0)
                    }).toggleStyle(.pli).fixedSize()
                }
            }.padding(.top, 5).padding(.leading, -2)
        }
        .padding(.vertical, 10).disabled(app.box == nil)
    }

    private func setNotifications(_ on: Bool) {
        guard on else { preferences.notifications = false; refused = false; return }
        asking = true
        Task {
            let allowed = await AppDelegate.shared?.allowNotifications() ?? false
            (preferences.notifications, refused, asking) = (allowed, !allowed, false)
        }
    }
}

/// Sans l'accord du Mac, rien ne s'annonce. On le dit là où ça compte, avec de quoi y remédier.
struct NotificationsRefused: View {
    var body: some View { AccessRefused(text: "Ce Mac refuse les notifications de Pli : rien ne s’annoncera.", page: "com.apple.Notifications-Settings.extension") }
}

/// Un accès refusé par le Mac, et la page de ses réglages où le rendre.
struct AccessRefused: View {
    var text: String
    var page: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text).font(.pli(12.5)).foregroundStyle(Theme.destructive).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Autoriser…") { if let url = URL(string: "x-apple.systempreferences:\(page)") { NSWorkspace.shared.open(url) } }
                .buttonStyle(.pliWord).font(.pli(12.5, 600)).foregroundStyle(Theme.primary).fixedSize()
        }
    }
}
