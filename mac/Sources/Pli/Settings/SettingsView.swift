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
        .frame(width: 580, height: 520)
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
                    Text(me.demo ? "Les personnes et les messages sont fictifs. Tu peux tout essayer sans modifier ta boîte Gmail." : "Pli se connecte directement à Gmail. Le Trousseau du Mac conserve ton accès et les messages déjà consultés sont copiés sur ce Mac.")
                        .settingsHint().padding(.vertical, 13)
                }
                HStack {
                    Spacer()
                    if leaving { ProgressView().controlSize(.small) }
                    if me.demo {
                        Button("Quitter la démo", action: leave)
                    } else {
                        Button("Se déconnecter…", role: .destructive) { asks = true }
                    }
                }.controlSize(.large).disabled(leaving)
            }
            .alert("Se déconnecter de Gmail ?", isPresented: $asks) {
                Button("Annuler", role: .cancel) {}
                Button("Se déconnecter", role: .destructive, action: leave)
            } message: {
                Text("Pli effacera de ce Mac l’accès à ton compte, la copie locale des messages et tes vues. Rien ne sera supprimé dans Gmail.")
            }
        } else {
            EmptyState(title: "Aucune boîte ouverte", text: "Connecte Gmail ou ouvre la démo depuis la fenêtre principale.", seed: "pli")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func leave() {
        leaving = true
        Task { await app.session.signOut(); leaving = false }
    }
}
