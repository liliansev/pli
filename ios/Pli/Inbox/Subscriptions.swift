import PliKit
import SwiftUI

enum SubscriptionState {
    case sending, sent, unconfirmed

    func label(demo: Bool) -> String {
        switch self {
        case .sending: "En cours…"
        case .sent: demo ? "Demande simulée" : "Demande envoyée"
        case .unconfirmed: "Envoi non confirmé. Vérifie les messages envoyés."
        }
    }
}

/// Ces champs proviennent d’un expéditeur externe. Montrer exactement ce que
/// le moteur enverra et ignorer une commande ambiguë ou tronquée.
struct SubscriptionRequest: Identifiable {
    let title: String
    let mailto: String
    let from: String
    let id: String
    let subject: String
    let text: String

    @MainActor init?(_ link: String, title: String, from sender: String?, box: Mailbox) {
        let from = sender ?? box.me.usual ?? box.me.email
        guard box.mine.contains(from), Self.valid(from),
              let mail = Self.read(link), let address = mail.to.first?.email,
              !box.mine.contains(address), box.me.demo == address.hasSuffix(".example") else { return nil }
        self.title = title
        self.from = from
        id = address
        subject = mail.subject
        text = mail.text
        mailto = link
    }

    private static func valid(_ address: String) -> Bool {
        guard address.utf8.count <= 254, isEmail(address), !address.contains(".."),
              let separator = address.firstIndex(of: "@") else { return false }
        let name = address[..<separator], domain = address[address.index(after: separator)...]
        return name.utf8.count <= 64 && !name.hasPrefix(".") && !name.hasSuffix(".") &&
            name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._+-=!#$%&'*^{}|~".contains($0)) } &&
            domain.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { part in
                (1...63).contains(part.count) && !part.hasPrefix("-") && !part.hasSuffix("-") &&
                    part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            }
    }

    static func read(_ link: String) -> Outgoing? {
        guard link.utf8.count <= 4096,
              let parts = URLComponents(string: link, encodingInvalidCharacters: false),
              parts.scheme?.lowercased() == "mailto", parts.host == nil, parts.fragment == nil,
              valid(parts.path), let mail = Mailbox.unsubscribing(link), mail.to.count == 1,
              mail.to.first?.email == parts.path.lowercased() else { return nil }
        var seen = Set<String>()
        for item in parts.queryItems ?? [] {
            let name = item.name.lowercased()
            guard seen.insert(name).inserted, let value = item.value,
                  (name == "subject" && value == mail.subject || name == "body" && value == mail.text),
                  !value.unicodeScalars.contains(where: {
                      CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .format ||
                      CharacterSet.newlines.contains($0)
                  }) else { return nil }
        }
        return mail
    }
}

extension AppModel {
    /// Toute réponse ambiguë bloque une nouvelle tentative dans cette boîte.
    /// Pas de file d’attente locale ni de relance au retour du réseau.
    func submitSubscription(_ request: SubscriptionRequest, in box: Mailbox) async -> SubscriptionState? {
        guard self.box === box, isFront, box.isConfirmed, !box.isOffline,
              subscriptions[request.id] == nil, box.mine.contains(request.from) else { return nil }
        subscriptions[request.id] = .sending
        let sent = await box.unsubscribe(mailto: request.mailto, from: request.from)
        guard self.box === box else { return nil }
        let result: SubscriptionState = sent ? .sent : .unconfirmed
        subscriptions[request.id] = result
        return result
    }
}

/// La sélection des demandes est indépendante de la sélection d’archivage.
struct Subscriptions: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    var box: Mailbox

    @State private var options: [SubscriptionRequest] = []
    @State private var selected = Set<String>()
    @State private var loading = true
    @State private var busy = false
    @State private var review: Review?
    @State private var result = ""
    @State private var stop = false
    private struct Review: Identifiable {
        let id = UUID()
        let list: [SubscriptionRequest]
    }

    var body: some View {
        let available = options.filter { app.subscriptions[$0.id] == nil }
        let chosen = available.filter { selected.contains($0.id) }
        NavigationStack {
            SettingsForm(title: "Désabonnement groupé") {
                if loading {
                    ReadingProgress(label: "Vérification des newsletters…").frame(maxWidth: .infinity).padding(.top, 60).plainRow()
                }
                else if options.isEmpty { Text("Aucune newsletter vérifiée ne propose un désabonnement par e-mail compatible.") }
                if !result.isEmpty { Section { Text(result) } }
                if !loading && !options.isEmpty {
                    Section {
                        if !available.isEmpty {
                            Button(chosen.count == available.count ? "Tout décocher" : "Tout sélectionner") {
                                selected = chosen.count == available.count ? [] : Set(available.map(\.id))
                            }.disabled(busy)
                        }
                        ForEach(options) { option in
                            let state = app.subscriptions[option.id]
                            Button {
                                selected.formSymmetricDifference([option.id])
                            } label: {
                                HStack(spacing: 10) {
                                    PickMark(isOn: selected.contains(option.id) || state == .sent, size: 32)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(option.title).font(.pli(15, 650))
                                        Text(verbatim: option.id).font(.pli(13)).foregroundStyle(Theme.muted)
                                        if let state { Text(state.label(demo: box.me.demo)).font(.pli(13, 600)) }
                                    }
                                }.contentShape(.rect)
                            }.disabled(state != nil || busy)
                            .accessibilityValue(state?.label(demo: box.me.demo) ?? (selected.contains(option.id) ? "Cochée" : "Décochée"))
                        }
                    } footer: {
                        Hint(box.me.demo ? "La démo simule les demandes sans archiver tes messages." : "Uniquement les listes qui proposent un désabonnement par e-mail. Vérifie chaque demande avant l’envoi. Aucun message ne sera archivé.")
                    }
                }
            }
            .toolbar { if !busy { CloseItem() } }
            .safeAreaInset(edge: .bottom) {
                if !loading && (!available.isEmpty || busy) {
                    Button(busy ? "En cours…" : "Vérifier les demandes (\(chosen.count))") { review = Review(list: chosen) }
                        .buttonStyle(.pli(.strong, wide: true)).disabled(chosen.isEmpty || busy || box.isOffline).padding(16)
                }
            }
            .sheet(item: $review) { batch in
                NavigationStack {
                    SettingsForm(title: "Confirmer les demandes") {
                        Text(box.me.demo ? "Aucune demande réelle ne sera envoyée." : "Chaque demande envoie immédiatement un e-mail. Une liste peut ainsi confirmer que ton adresse est active. L’arrêt des envois dépend de l’expéditeur.")
                        ForEach(batch.list) { request in
                            Section {
                                detail("De", request.from)
                                detail("À", request.id)
                                detail("Objet", request.subject)
                                detail("Texte", request.text)
                            } header: { Text(verbatim: request.title) }
                        }
                        Section {
                            Button((box.me.demo ? "Simuler " : "Envoyer ") + plural(batch.list.count, "demande"), role: .destructive) {
                                guard review?.id == batch.id else { return }
                                review = nil
                                submit(batch.list)
                            }.disabled(busy || box.isOffline || phase != .active)
                        }
                    }.toolbar { CancelItem { review = nil } }
                }.modifier(Dress())
            }
        }
        .interactiveDismissDisabled(busy)
        .onChange(of: phase) { if phase != .active { stop = true } }
        .onDisappear { stop = true }
        .task { await load() }
    }

    private func detail(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.pli(13, 600)).foregroundStyle(Theme.muted)
            Text(verbatim: value.isEmpty ? "(vide)" : value).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func load() async {
        defer { loading = false }
        let lists = box.clutter.groups.filter { $0.shelf == .newsletters || $0.shelf == .promotions }
        var seen = Set<String>()
        for row in lists.flatMap(\.rows) where row.last.mailingList ?? row.last.bulk {
            guard !Task.isCancelled, app.box === box, !box.isOffline else { break }
            do {
                guard let link = try await box.unsubscribing(from: row)?.mailto,
                      let request = SubscriptionRequest(link, title: row.title, from: box.sender(of: row.last), box: box),
                      seen.insert(request.id).inserted else { continue }
                options.append(request)
            } catch { result = "Certaines listes n’ont pas pu être vérifiées." }
        }
        if box.isOffline { result = "Hors connexion. Aucune demande ne partira." }
    }

    private func submit(_ chosen: [SubscriptionRequest]) {
        guard !busy, !chosen.isEmpty, phase == .active else { return }
        busy = true
        stop = false
        Task {
            var sent = 0
            for option in chosen {
                guard !stop, !Task.isCancelled, phase == .active,
                      let outcome = await app.submitSubscription(option, in: box) else { break }
                selected.remove(option.id)
                guard outcome == .sent else { break }
                sent += 1
            }
            let count = box.me.demo ? plural(sent, "demande simulée", "demandes simulées") : plural(sent, "demande envoyée", "demandes envoyées")
            result = count + (sent < chosen.count ? ". Opération interrompue. Vérifie l’état des demandes avant de continuer." : ".")
            busy = false
        }
    }
}
