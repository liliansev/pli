import PliKit
import SwiftUI

/// La sélection est propre au désabonnement. Cocher une archive ne vaut jamais consentement.
struct Subscriptions: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var candidates: [Conversation]
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [Choice] = []
    @State private var selected = Set<String>()
    @State private var loading = true
    @State private var review = false
    @State private var sending = false
    @State private var reports: [String: String] = [:]
    @State private var failed = 0
    @State private var offset = 0
    @State private var page = 0
    private var lists: [Conversation] { candidates.filter { $0.last.mailingList ?? $0.last.bulk } }

    private struct Choice: Identifiable {
        let title, mailto, address, subject, body: String
        let from: String?
        var id: String { address + "\n" + (from ?? "") }
    }
    private var ready: [Choice] { choices.filter { selected.contains($0.id) && reports[$0.id] == nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(review ? "Confirmer les demandes" : "Se désabonner").font(.pli(18, 700))
                Spacer()
                if loading || sending { ProgressView().controlSize(.small) }
                CloseButton { dismiss() }.disabled(sending)
            }
            Text(box.me.demo ? "Démo • Les demandes sont simulées, aucun e-mail réel ne part." : "Uniquement les listes qui acceptent une demande par e-mail. Pour les autres, utilise la cloche à côté du nom.")
                .settingsHint()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if choices.isEmpty && !loading && offset >= lists.count { Text("Aucune demande groupée disponible.").foregroundStyle(Theme.muted) }
                    ForEach(review ? ready : choices) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            if review { Text(item.title).fontWeight(.semibold) }
                            else {
                                Toggle(item.title, isOn: Binding { selected.contains(item.id) } set: { on in
                                    if on { selected.insert(item.id) } else { selected.remove(item.id) }
                                }).disabled(reports[item.id] != nil)
                            }
                            if let report = reports[item.id] { Text(report).foregroundStyle(Theme.primary) }
                            else if review {
                                Text("De \(item.from ?? box.me.email) à \(item.address)").textSelection(.enabled)
                                Text(item.subject).fontWeight(.medium)
                                Text(item.body).textSelection(.enabled)
                            } else { Text(item.address).foregroundStyle(Theme.muted).padding(.leading, 22) }
                        }.fixedSize(horizontal: false, vertical: true)
                        Divider()
                    }
                    if !review && !loading && offset < lists.count {
                        Button("Vérifier d’autres listes…") { loading = true; page += 1 }
                            .buttonStyle(.pli).disabled(sending)
                    }
                    if failed > 0 { Text(failed == 1 ? "Lecture impossible pour une liste." : "Lecture impossible pour \(failed) listes.").settingsHint() }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                if review { Button("Retour") { review = false }.buttonStyle(.pli) }
                Spacer()
                Button(review ? (box.me.demo ? "Simuler les demandes" : "Envoyer les demandes") : "Vérifier la sélection (\(ready.count))") {
                    if review { submit(ready) } else { review = true }
                }.disabled(loading || ready.isEmpty || (!box.me.demo && box.isOffline)).buttonStyle(.pliPrimary)
            }.disabled(sending)
        }.padding(20).frame(width: 410, height: 385).font(.pli(13)).background(Theme.background)
            .interactiveDismissDisabled(sending).task(id: page) { await load() }
    }

    private func load() async {
        defer { loading = false }
        var seen = Set(choices.map(\.id))
        // La première ouverture ne doit pas télécharger les lettres de toute la boîte.
        for row in lists.dropFirst(offset).prefix(12) {
            if Task.isCancelled || app.box !== box { return }
            offset += 1
            do {
                guard let link = try await box.unsubscribing(from: row)?.mailto,
                      let mail = Mailbox.unsubscribing(link), let address = mail.to.first?.email else { continue }
                let item = Choice(title: row.title, mailto: link, address: address, subject: mail.subject, body: mail.text, from: box.sender(of: row.last))
                if box.me.demo && (!address.hasSuffix(".example") || app.simulatedLeaves.contains(address)) { continue }
                if seen.insert(item.id).inserted { choices.append(item) }
            } catch { failed += 1 }
        }
    }

    private func submit(_ batch: [Choice]) {
        guard !sending else { return }
        sending = true
        Task {
            for item in batch {
                guard app.box === box else { break }
                let sent = await box.unsubscribe(mailto: item.mailto, from: item.from)
                if sent && box.me.demo && app.box === box { app.simulatedLeaves.insert(item.address) }
                reports[item.id] = sent ? (box.me.demo ? "Demande simulée" : "Demande envoyée") : "Envoi non confirmé"
                selected.remove(item.id)
            }
            sending = false
            review = false
        }
    }
}
