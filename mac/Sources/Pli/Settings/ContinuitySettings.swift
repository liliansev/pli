import PliKit
import SwiftUI
import UniformTypeIdentifiers

private let transferType = UTType(exportedAs: "app.pli.v2.continuity", conformingTo: .data)
private let demoActivity = "app.pli.v2.reprendre"
private let mailActivity = "app.pli.reprendre"

/// Le transfert ne contient que l'état de la démo. Le texte saisi peut tout de même être personnel.
struct ContinuitySettings: View {
    var box: Mailbox
    @State private var status = ""
    @State private var pending: Data?
    @AppStorage private var enabled: Bool

    init(box: Mailbox) {
        self.box = box
        _enabled = AppStorage(wrappedValue: box.me.demo, box.preferenceScope + ".handoff")
    }
    var body: some View {
        SettingsGroup(title: box.me.demo ? "Continuité de la démo" : "Continuité") {
            SettingsToggle(title: "Reprendre sur un autre appareil", detail: box.me.demo
                ? "Avec Handoff et le même compte Apple, reprends la démo sur ton iPhone à proximité."
                : "Avec Handoff, reprends le tri et certains réglages sur l’iPhone avec les mêmes comptes Apple et Gmail. Les messages et les brouillons restent sur cet appareil.", isOn: $enabled)
            if box.me.demo {
                Divider()
                SettingsRow(title: "Transférer un fichier privé", detail: "Le fichier .pli2 contient tes filtres, tes vues, ta progression et le texte de tes réponses en cours. Il n’est pas chiffré. Garde-le privé.") {
                    HStack {
                        Button("Exporter…") { save() }.buttonStyle(.pli)
                        Button("Importer…") { load() }.buttonStyle(.pli)
                    }
                }
                if !status.isEmpty { Text(status).settingsHint().padding(.bottom, 10).textSelection(.enabled) }
            }
        }.alert("Reprendre cette démo ?", isPresented: Binding { pending != nil } set: { if !$0 { pending = nil } }, presenting: pending) { data in
            Button("Reprendre") {
                guard box.me.demo else { return }
                do { status = try box.resumeContinuity(data) }
                catch { status = error.localizedDescription }
            }
            Button("Annuler", role: .cancel) {}
        } message: { _ in Text("Les réglages, vues et réponses compatibles seront importés. Lance « Faire le tri » pour reprendre la progression transférée.") }
    }
    private func save() {
        guard box.me.demo else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [transferType]
        panel.nameFieldStringValue = "Démo Pli.pli2"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try box.continuityData().write(to: url, options: .atomic)
            status = "Fichier enregistré. Sur l’iPhone, importe-le dans les réglages de la démo de Pli."
        } catch { status = error.localizedDescription }
    }
    private func load() {
        guard box.me.demo else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [transferType]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let max = 2 * 1024 * 1024
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= max else {
                status = "Le fichier dépasse 2 Mo."; return
            }
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            guard let data = try file.read(upToCount: max + 1), data.count <= max else { status = "Fichier invalide."; return }
            pending = data
        } catch { status = error.localizedDescription }
    }
}

struct ResumeActivity: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @AppStorage private var enabled: Bool
    @State private var incoming: Transfer?
    @State private var outgoing: Transfer?
    @State private var confirmed = false
    private let account: Mailbox?
    private struct Transfer: Equatable {
        let demo: Bool
        let owner: ObjectIdentifier?
        let data: Data
    }

    init(account: Mailbox?) {
        self.account = account
        _enabled = AppStorage(wrappedValue: account?.me.demo == true, (account?.preferenceScope ?? "noAccount") + ".handoff")
    }

    private var box: Mailbox? { enabled && app.box === account ? account : nil }
    private var owner: ObjectIdentifier? { box.map(ObjectIdentifier.init) }
    private var isDemo: Bool { box?.me.demo == true }

    private var ready: Bool {
        guard let incoming, let box, confirmed, incoming.demo == isDemo,
              incoming.owner == owner else { return false }
        return phase == .active && !app.isCovered && app.question == nil && box.sorting == nil
    }

    func body(content: Content) -> some View {
        content
            .task(id: owner) {
                outgoing = nil
                confirmed = false
                guard let box else {
                    if case .starting = app.session.phase { return }
                    incoming = nil
                    return
                }
                if let pending = incoming {
                    if pending.demo != isDemo || (pending.owner != nil && pending.owner != owner) { incoming = nil }
                    else { incoming = Transfer(demo: pending.demo, owner: owner, data: pending.data) }
                }
                while !Task.isCancelled {
                    refresh(box)
                    do { try await Task.sleep(for: .seconds(4)) } catch { break }
                }
            }
            .onChange(of: phase) { if let box { refresh(box) } }
            .onChange(of: box?.sorting?.at) { if let box { refresh(box) } }
            .userActivity(demoActivity, element: payload(demo: true), publish)
            .userActivity(mailActivity, element: payload(demo: false), publish)
            .onContinueUserActivity(demoActivity) { receive($0, demo: true) }
            .onContinueUserActivity(mailActivity) { receive($0, demo: false) }
            .alert(isDemo ? "Reprendre la démo de l’iPhone ?" : "Reprendre le tri de l’iPhone ?",
                   isPresented: Binding { ready } set: { if !$0 { incoming = nil } },
                   presenting: incoming) { transfer in
                Button("Reprendre") {
                    guard let box, box.isConfirmed, isDemo == transfer.demo, owner == transfer.owner else { return }
                    do { box.say(try box.resumeContinuity(transfer.data)) } catch { box.say(error.localizedDescription) }
                }
                Button("Annuler", role: .cancel) {}
            } message: { _ in
                Text(isDemo ? "Importe les préférences et réponses de la démo. Pour continuer le tri, choisis « Faire le tri »."
                    : "Importe la progression du tri et les réglages compatibles de cette boîte. Aucun message ni brouillon n’est transféré.")
            }
    }

    private func receive(_ activity: NSUserActivity, demo: Bool) {
        guard let data = activity.userInfo?["pli2"] as? Data, (1...65536).contains(data.count) else { return }
        // Un lancement par Handoff précède parfois l’ouverture de la copie locale.
        if case .starting = app.session.phase {
            incoming = Transfer(demo: demo, owner: nil, data: data)
        } else if let box, demo == isDemo {
            incoming = Transfer(demo: demo, owner: owner, data: data)
            refresh(box)
        }
    }

    private func payload(demo: Bool) -> Data? {
        guard phase == .active, let outgoing, owner != nil, owner == outgoing.owner, outgoing.demo == demo else { return nil }
        return outgoing.data
    }

    private func publish(_ data: Data, _ activity: NSUserActivity) {
        activity.title = "Reprendre dans Pli"
        activity.isEligibleForSearch = false
        activity.isEligibleForPublicIndexing = false
        activity.isEligibleForHandoff = true
        activity.userInfo = ["pli2": data]
        activity.requiredUserInfoKeys = ["pli2"]
    }

    private func refresh(_ source: Mailbox) {
        guard source === box else { return }
        confirmed = source.isConfirmed
        guard phase == .active, confirmed, let data = try? source.continuityData(), data.count <= 65536 else { outgoing = nil; return }
        outgoing = Transfer(demo: source.me.demo, owner: owner, data: data)
    }
}
