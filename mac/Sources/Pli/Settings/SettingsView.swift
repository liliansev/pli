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
    @State private var edits: MailEdits?
    @State private var error: String?
    @State private var attempt = 0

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
            online { RuleSettings(box: $0, forwards: $1.forwards) }
                .tabItem { Label("Règles", systemImage: "wand.and.stars") }.tag(SettingsTab.filters)
            Group { if let box = app.box { LabelSettings(box: box) } else { signedOut } }
                .tabItem { Label("Libellés", systemImage: "tag") }.tag(SettingsTab.labels)
            AccountSettings()
                .tabItem { Label("Compte", systemImage: "person.crop.circle") }.tag(SettingsTab.account)
        }
        .frame(width: 580, height: 540)
        .background { Theme.background.ignoresSafeArea() }
        .task(id: needsMail ? attempt : nil) {
            guard needsMail, edits == nil, let box = app.box else { return }
            error = nil
            do {
                let settings = try await box.settings()
                try Task.checkCancellation()
                edits = MailEdits(settings)
            } catch {
                if !Task.isCancelled { self.error = explain(error) }
            }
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
                    Text(me.demo ? "Les personnes et les messages sont fictifs. Tu peux tout essayer sans modifier ta boîte Gmail." : "Pli se connecte directement à Gmail, sans passer par un autre serveur. Le Trousseau du Mac conserve ton accès.")
                        .settingsHint().padding(.vertical, 13)
                }
                if !me.demo || showsFacesInDemo { FaceSettings(session: app.session, preferences: app.session.preferences, faces: app.session.faces) }
                if let box = app.box { KeptMessages(box: box, preferences: app.session.preferences) }
                HStack {
                    Spacer()
                    if leaving { ProgressView().controlSize(.small) }
                    if me.demo {
                        Button("Quitter la démo", action: leave)
                    } else {
                        Button("Se déconnecter…", role: .destructive) { asks = true }
                    }
                }.buttonStyle(.pli).disabled(leaving)
            }
            .alert("Se déconnecter de Gmail ?", isPresented: $asks) {
                Button("Annuler", role: .cancel) {}
                Button("Se déconnecter", role: .destructive, action: leave)
            } message: {
                Text("Pli effacera de ce Mac l’accès à ton compte, la copie locale des messages, tes vues, tes rappels, ta liste « À faire » et tes réponses commencées. Rien ne sera supprimé dans Gmail."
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

/// Les vraies images des avatars. Les photos demandent un accord de plus à Google ; les logos, rien.
private struct FaceSettings: View {
    @Environment(AppModel.self) private var app
    let session: Session
    @Bindable var preferences: Preferences
    let faces: Faces

    var body: some View {
        SettingsGroup(title: "Photos et logos") {
            SettingsRow(title: "Photos de profil", detail: "Celles de tes contacts Google et des gens à qui tu as déjà écrit.") {
                if preferences.allowsPhotos { Toggle("Photos de profil", isOn: $preferences.showsPhotos).toggleStyle(.switch) }
                else if session.isConnecting { ProgressView().controlSize(.small) }
                else { Button("Activer…") { Task { await app.allowPhotos() } }.buttonStyle(.pli) }
            }
            if let trouble {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(trouble).font(.pli(12.5)).foregroundStyle(Theme.destructive).fixedSize(horizontal: false, vertical: true)
                    if preferences.allowsPhotos { Button("Réessayer") { Task { await faces.readContacts() } }.buttonStyle(.pliWord).font(.pli(12.5, 600)).foregroundStyle(Theme.primary).fixedSize() }
                }.padding(.bottom, 10)
            } else if let news { Text(news).settingsHint().monospacedDigit().padding(.bottom, 10) }
            Divider()
            SettingsToggle(title: "Logos des entreprises", detail: "Pli prend le logo une fois sur le site de l’expéditeur, puis le garde sur ce Mac.", isOn: $preferences.showsLogos)
        }
        .onChange(of: preferences.showsPhotos) { faces.refresh(); Task { await faces.readContacts() } }
        .onChange(of: preferences.showsLogos) { faces.refresh() }
    }

    private var trouble: String? {
        if let error = session.photosError { return error }
        if case .failed(let reason) = faces.reading { return reason }
        return nil
    }
    private var news: String? {
        guard preferences.allowsPhotos else { return session.isConnecting ? "Suite dans ton navigateur…" : "Google te demandera d’abord si Pli peut lire tes contacts." }
        guard preferences.showsPhotos else { return nil }
        return switch faces.reading {
        case .running: "Recherche des photos…"
        case .ready(0): "Google n’a donné aucune photo."
        case .ready(1): "1 photo trouvée."
        case .ready(let count): "\(count) photos trouvées."
        default: nil
        }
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
