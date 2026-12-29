import PliKit
import SwiftUI

/// Laisser une IA lire Pli, puis l'y brancher. Tout est éteint au départ.
struct AISettings: View {
    @Bindable var preferences: Preferences
    @State private var isCopied = false
    @State private var failure: String?
    private static let claude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")

    var body: some View {
        SettingsGroup(title: "Mon IA") {
            SettingsToggle(title: "Laisser mon IA lire Pli",
                           detail: "Claude, Codex et d’autres peuvent chercher et lire tes e-mails et tes tâches quand tu leur parles. Ce qu’ils lisent est envoyé à l’entreprise qui les fait.",
                           isOn: Binding { preferences.opensToAI } set: { on in withAnimation(.snappy(duration: 0.2)) { preferences.opensToAI = on; failure = nil } })
            if preferences.opensToAI {
                Divider()
                SettingsToggle(title: "La laisser préparer et ranger", detail: "Elle écrit des brouillons, note des tâches et archive. Elle ne peut ni envoyer, ni supprimer.", isOn: $preferences.letsAIPrepare)
                if Self.claude != nil {
                    Divider()
                    SettingsRow(title: "Brancher l’app Claude", detail: "Claude s’ouvre et te demande d’installer l’extension Pli.") {
                        Button("Installer…") { install() }.buttonStyle(.pli)
                    }
                }
                Divider()
                SettingsRow(title: Self.claude == nil ? "Brancher mon IA" : "Brancher une autre IA", detail: "Colle ces consignes dans Claude Code, Codex ou une autre : elle s’occupe du reste.") {
                    Button(isCopied ? "Copié" : "Copier les consignes") { copy() }.buttonStyle(.pli)
                }
                if let failure { Text(failure).font(.pli(12.5)).foregroundStyle(Theme.destructive).padding(.bottom, 10) }
                else if let visit = preferences.aiVisit { Text("Dernière visite : \(visit.name), \(Dates.moment(visit.date).lowercased()).").settingsHint().padding(.bottom, 10) }
            }
        }
    }

    private var setup: AISetup { AISetup(program: Bundle.main.executablePath ?? "", code: preferences.aiCode) }
    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(setup.text, forType: .string)
        isCopied = true
        Task { try? await Task.sleep(for: .seconds(2)); isCopied = false }
    }
    /// Dans Téléchargements : le seul dossier où Pli peut écrire et où Claude peut lire sans rien demander.
    private func install() {
        guard let claude = Self.claude else { return }
        let file = URL.downloadsDirectory.appending(path: "Pli pour Claude.mcpb")
        do { try setup.bundle(version: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0").write(to: file, options: .atomic) }
        catch { failure = "L’extension n’a pas pu être enregistrée dans Téléchargements."; return }
        failure = nil
        NSWorkspace.shared.open([file], withApplicationAt: claude, configuration: .init()) { _, error in
            if error != nil { Task { @MainActor in failure = "Claude ne s’est pas ouvert. Ouvre « Pli pour Claude » depuis Téléchargements." } }
        }
    }
}
