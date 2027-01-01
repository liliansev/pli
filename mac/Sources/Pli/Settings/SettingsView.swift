import PliKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        // Un changement de boîte ferme aussi les éditeurs et efface les saisies de l’ancienne.
        SettingsTabs().id(app.box.map(ObjectIdentifier.init))
    }
}

private struct SettingsTabs: View {
    @Environment(AppModel.self) private var app
    @Environment(\.controlActiveState) private var activity
    @State private var edits: MailEdits?
    @State private var error: String?
    @State private var attempt = 0
    /// Les règles se lisent à part : illisibles, elles ne ferment que leur onglet.
    @State private var rulesError: String?
    @State private var readsRules = false

    private var needsMail: Bool {
        [.signature, .vacation, .filters].contains(app.settingsTab)
    }

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.settingsTab) {
            GeneralSettings(preferences: app.session.preferences)
                .tabItem { Label("Général", systemImage: "gearshape") }.tag(SettingsTab.general)
            LookSettings()
                .tabItem { Label("Apparence", systemImage: "paintpalette") }.tag(SettingsTab.look)
            online { SignatureSettings(box: $0, edits: $1) }
                .tabItem { Label("Signature", systemImage: "signature") }.tag(SettingsTab.signature)
            online { VacationSettings(box: $0, edits: $1) }
                .tabItem { Label("Absence", systemImage: "airplane") }.tag(SettingsTab.vacation)
            online { box, edits in
                if readsRules { ProgressView("Chargement des règles…").controlSize(.small) }
                else if let rulesError { LoadError(message: rulesError) { rereadRules(box) } }
                else { RuleSettings(box: box, forwards: edits.forwards) }
            }
                .tabItem { Label("Règles", systemImage: "wand.and.stars") }.tag(SettingsTab.filters)
            Group { if let box = app.box { LabelSettings(box: box) } else { signedOut } }
                .tabItem { Label("Libellés", systemImage: "tag") }.tag(SettingsTab.labels)
            AccountSettings()
                .tabItem { Label("Compte", systemImage: "person.crop.circle") }.tag(SettingsTab.account)
        }
        .onChange(of: activity, initial: true) { app.settingsInFront = activity == .key }
        .onDisappear { app.settingsInFront = false }
        .frame(width: 580, height: 540)
        .background { Theme.background.ignoresSafeArea() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await catchUp() } }
        .task(id: needsMail ? attempt : nil) {
            guard needsMail, edits == nil, let box = app.box else { return }
            error = nil
            do {
                let settings = try await box.settings()
                try Task.checkCancellation()
                (edits, rulesError) = (MailEdits(settings), settings.rulesFailure.map(explain))
            } catch {
                if !Task.isCancelled { self.error = explain(error) }
            }
        }
    }

    /// L'absence a pu être coupée depuis Gmail entre-temps : on ne montre pas l'ancienne, et on ne la réenregistre pas.
    private func catchUp() async {
        guard needsMail, edits?.isUntouched == true, let box = app.box, let settings = try? await box.settings(), edits?.isUntouched == true else { return }
        let fresh = MailEdits(settings)
        if let at = edits?.selected, fresh.signatures.indices.contains(at) { fresh.selected = at }
        (edits, rulesError) = (fresh, settings.rulesFailure.map(explain))
    }
    private func rereadRules(_ box: Mailbox) {
        readsRules = true
        Task {
            do { try await box.loadRules(); rulesError = nil } catch { rulesError = explain(error) }
            readsRules = false
        }
    }

    private func online(@ViewBuilder _ content: (Mailbox, MailEdits) -> some View) -> some View {
        Group {
            if let box = app.box {
                if let edits { content(box, edits) }
                else if let error { LoadError(message: error) { attempt += 1 } }
                else { ProgressView("Chargement des réglages…").controlSize(.small) }
            } else { signedOut }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var signedOut: some View {
        EmptyState(title: "Aucune boîte ouverte", text: "Connecte Gmail ou ouvre la démo pour régler ta boîte.", seed: "pli")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct AccountSettings: View {
    @Environment(AppModel.self) private var app
    @State private var asks = false
    @State private var leaving = false

    var body: some View {
        if let me = app.box?.me {
            SettingsPage {
                SettingsGroup(title: me.demo ? "Boîte de démonstration" : "Compte Gmail") {
                    HStack(spacing: 14) {
                        Avatar(kind: .person, people: [Address(name: me.name, email: me.email)], size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(me.name.isEmpty ? me.email : me.name).font(.pli(15, 700))
                            if !me.name.isEmpty { Text(me.email).font(.pli(13)).foregroundStyle(Theme.muted) }
                        }.textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }.padding(.vertical, 16)
                    Divider()
                    Text(app.session.isPresentation ? "Aucun e-mail ne quitte cette app. Le menu Démo permet de recevoir un message ou de recommencer. La boîte repart de zéro à chaque lancement." : me.demo ? "Les personnes et les messages sont fictifs. Tu peux tout essayer sans modifier ta boîte Gmail." : "Pli se connecte directement à Gmail, sans passer par un autre serveur. Le Trousseau du Mac conserve ton accès.")
                        .settingsHint().padding(.vertical, 13)
                }
                if !app.session.isPresentation {
                    if !me.demo || showsFacesInDemo { FaceSettings(preferences: app.session.preferences, faces: app.session.faces) }
                    if let box = app.box { KeptMessages(box: box, preferences: app.session.preferences) }
                    HStack {
                        Spacer()
                        if leaving { ProgressView().controlSize(.small) }
                        if me.demo {
                            Button("Quitter la démo…") { asks = true }
                        } else {
                            Button("Se déconnecter…", role: .destructive) { asks = true }
                        }
                    }.buttonStyle(.pli).disabled(leaving)
                }
            }
            .alert(me.demo ? "Quitter la démo ?" : "Se déconnecter de Gmail ?", isPresented: $asks) {
                Button("Annuler", role: .cancel) {}
                Button(me.demo ? "Quitter la démo" : "Se déconnecter", role: .destructive, action: leave)
            } message: {
                Text(me.demo ? "Tes réponses, tes vues et tes tâches de démo sur ce Mac seront effacées. Tu pourras recommencer avec les exemples." : "Pli effacera de ce Mac l’accès à ton compte, la copie locale des messages, tes vues, ta liste « À faire » et tes réponses commencées. Rien ne sera supprimé dans Gmail."
                    + (app.box?.unsent.map { "\n\nPas encore envoyé à Gmail, et perdu si tu te déconnectes : \($0)." } ?? ""))
            }
        } else {
            EmptyState(title: "Aucune boîte ouverte", text: "Connecte Gmail ou ouvre la démo depuis la fenêtre principale.", seed: "pli")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func leave() {
        leaving = true
        // La question citait déjà ce que Gmail n'a pas : on part en le sachant.
        let losing = Set((app.box?.unsaved ?? []).map(\.id))
        Task { asks = !(await app.session.signOut(losing: losing)); leaving = false }
    }
}

#if DEBUG
/// Pendant les essais, la démo montre aussi ces réglages.
private let showsFacesInDemo = UserDefaults.standard.bool(forKey: "pilote")
#else
private let showsFacesInDemo = false
#endif

/// Les vraies images des avatars.
private struct FaceSettings: View {
    @Bindable var preferences: Preferences
    let faces: Faces

    var body: some View {
        SettingsGroup(title: "Avatars") {
            SettingsToggle(title: "Logos des entreprises", detail: "Pli prend le logo une fois sur le site de l’expéditeur, puis le garde sur ce Mac.", isOn: $preferences.showsLogos)
        }
        .onChange(of: preferences.showsLogos) { faces.refresh() }
    }

}

/// Les messages téléchargés d'avance, comme dans Mail : la période, l'avancement et la place prise.
private struct KeptMessages: View {
    let box: Mailbox
    let preferences: Preferences
    private var downloads: Downloads { box.downloads }

    var body: some View {
        SettingsGroup(title: "Messages sur ce Mac") {
            SettingsRow(title: "Garder les messages récents", detail: "Ils s’ouvrent et se retrouvent sans attendre Gmail, même hors connexion.") {
                PliMenu("Garder les messages récents", selection: Binding { preferences.offline } set: { box.keepOffline($0) }, Offline.allCases.map { ($0.title, $0) })
            }
            Divider()
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(progress)
                    Spacer(minLength: 12)
                    if downloads.weight > 0 { Text(Int64(downloads.weight).formatted(.byteCount(style: .file))) }
                }.monospacedDigit().settingsHint()
                if downloads.state == .running || (downloads.state == .waiting && downloads.total > 0) {
                    ProgressView(value: Double(downloads.count), total: Double(max(downloads.total, 1)))
                        .tint(Theme.primary).accessibilityLabel("Téléchargement des messages")
                }
            }.padding(.vertical, 12)
        }
    }

    private var progress: String {
        let (count, total) = (downloads.count.formatted(), downloads.total.formatted())
        return switch downloads.state {
        case .off: "Les autres messages se téléchargent quand tu les ouvres."
        case .preparing: "Comparaison avec Gmail…"
        case .running: "\(count) messages sur \(total). Tu peux continuer à utiliser Pli."
        case .waiting: "En pause. Le téléchargement reprendra avec une bonne connexion."
        case .done: downloads.total == 1 ? "À jour : 1 message." : "À jour : \(total) messages."
        }
    }
}
