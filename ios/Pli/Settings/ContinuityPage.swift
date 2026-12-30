import PliKit
import SwiftUI
import UniformTypeIdentifiers

private let demoType = UTType(exportedAs: "app.pli.v2.continuity", conformingTo: .data)
private let demoActivity = "app.pli.v2.reprendre"
private let accountActivity = "app.pli.reprendre"

extension Mailbox {
    var handoffKey: String { preferenceScope + ".handoff" }
}

private struct DemoFile: FileDocument {
    static let readableContentTypes = [demoType]
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }

    /// Une taille inconnue ou un fichier grossi pendant la lecture sont également refusés.
    static func read(_ url: URL) throws -> Data {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let limit = 2 * 1024 * 1024
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard url.pathExtension.lowercased() == "pli2", info.isRegularFile == true,
              let count = info.fileSize, (1...limit).contains(count) else { throw CocoaError(.fileReadTooLarge) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: limit + 1), data.count == count else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }
}

struct ContinuityPage: View {
    var box: Mailbox
    @Environment(AppModel.self) private var app
    @State private var document: DemoFile?
    @State private var saving = false
    @State private var importing = false
    @State private var incoming: Data?
    @State private var status = ""
    @State private var error = ""

    var body: some View {
        SettingsForm(title: "Continuité") {
            Section {
                Toggle("Reprendre sur le Mac", isOn: Binding {
                    app.sharesHandoff
                } set: { app.shareHandoff($0, for: box) })
            } header: { Text("Handoff") } footer: {
                Hint(box.me.demo
                     ? "Active Handoff sur tes deux appareils avec le même compte Apple. Le Mac te demandera confirmation avant de reprendre la démo."
                     : "Avec le même compte Apple et la même boîte dans Pli, Handoff permet de reprendre ton travail sur le Mac à proximité. Active l’option sur les deux appareils. Chaque reprise demande confirmation.")
            }
            if box.me.demo {
                demoOptions
            } else {
                Section {
                    Text("Le transfert inclut ta progression dans le tri et les vues, catégories et réglages compatibles. Les réponses en cours, les messages reçus et les pièces jointes restent sur leur appareil.")
                    Text("La reprise n’envoie rien. Ouvre Inbox et touche « Trier » pour poursuivre le tri.")
                } header: { Text("Ce que transfère Handoff") }
            }
        }
        .fileExporter(isPresented: $saving, document: document, contentType: demoType, defaultFilename: "Démo Pli") { result in
            defer { document = nil }
            switch result {
            case .success: status = "Fichier enregistré. Garde-le privé."
            case .failure(let issue): error = issue.localizedDescription
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [demoType]) { result in
            guard demoReady else { return }
            do { incoming = try DemoFile.read(result.get()) }
            catch CocoaError.fileReadTooLarge { error = "Choisis un fichier .pli2 de 2 Mio maximum." }
            catch { self.error = error.localizedDescription }
        }
        .alert("Importer cette démo ?", isPresented: Binding { incoming != nil } set: { if !$0 { incoming = nil } }, presenting: incoming) { data in
            Button("Importer") {
                guard demoReady else { return }
                do { status = try box.resumeContinuity(data) }
                catch { self.error = error.localizedDescription }
            }
            Button("Annuler", role: .cancel) {}
        } message: { _ in
            Text("Les réglages, vues et réponses compatibles seront repris sur cet iPhone. Pour continuer ta session, touche « Trier » dans Inbox.")
        }
    }

    private var demoReady: Bool { box.me.demo && app.box === box && box.isConfirmed }

    @ViewBuilder private var demoOptions: some View {
        Section {
            Button("Exporter un fichier .pli2", systemImage: "square.and.arrow.up") {
                guard demoReady else { return }
                status = ""
                error = ""
                do { document = DemoFile(try box.continuityData()); saving = true }
                catch { self.error = error.localizedDescription }
            }
            Button("Importer un fichier .pli2", systemImage: "square.and.arrow.down") {
                guard demoReady else { return }
                status = ""
                error = ""
                importing = true
            }
        } header: { Text("Transfert manuel") } footer: {
            Hint("Le fichier n’est pas chiffré. Garde-le privé. Tu peux le partager depuis Fichiers avec ton Mac, puis l’importer dans la démo de Pli. Taille maximale de 2 Mio.")
        }
        if !status.isEmpty { Section { Text(status) } }
        if !error.isEmpty { Section { Hint(error, isError: true) } }
        Section {
            Text("Tes vues et filtres, tes catégories, tes réglages de tri, tes « C’est bon », ta progression et le texte de tes réponses simples en cours.")
            Text("Les messages reçus et les pièces jointes restent sur leur appareil. Après l’import, touche « Trier » pour reprendre ta progression.")
        } header: { Text("Ce que transfère la démo") }
    }
}

struct PliHandoff: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase

    private struct Transfer: Equatable {
        let demo: Bool
        let owner: ObjectIdentifier?
        let data: Data
    }

    @State private var incoming: Transfer?
    @State private var outgoing: Transfer?
    @State private var confirmed = false
    private var box: Mailbox? { app.sharesHandoff ? app.box : nil }
    private var ready: Bool {
        guard let incoming, let box, matches(incoming, box), confirmed else { return false }
        return phase == .active && !app.showsSettings && !app.isSorting &&
            app.composing == nil && app.planning == nil && app.panel == nil && app.question == nil && app.reading == nil
    }

    private func matches(_ item: Transfer, _ box: Mailbox) -> Bool {
        item.demo == box.me.demo && (item.owner == nil || item.owner == ObjectIdentifier(box))
    }

    func body(content: Content) -> some View {
        content
            .task(id: box.map(ObjectIdentifier.init)) {
                outgoing = nil
                confirmed = false
                guard let box else {
                    if case .starting = app.session.phase { return }
                    incoming = nil
                    return
                }
                if let incoming, !matches(incoming, box) { self.incoming = nil }
                while !Task.isCancelled {
                    if phase == .active { refresh() }
                    do { try await Task.sleep(for: .seconds(4)) } catch { return }
                }
            }
            .onChange(of: app.box.map(ObjectIdentifier.init)) {
                if box == nil { incoming = nil }
            }
            .onChange(of: phase) { refresh() }
            .onChange(of: box?.sorting?.at) { refresh() }
            .onChange(of: app.opened) { refresh() }
            .userActivity(demoActivity, element: payload(demo: true), publish)
            .userActivity(accountActivity, element: payload(demo: false), publish)
            .onContinueUserActivity(demoActivity) { receive($0, demo: true) }
            .onContinueUserActivity(accountActivity) { receive($0, demo: false) }
            .alert(incoming?.demo == true ? "Reprendre la démo du Mac ?" : "Reprendre depuis le Mac ?",
                   isPresented: Binding { ready } set: { if !$0 { incoming = nil } }, presenting: incoming) { item in
                Button("Reprendre") {
                    guard let box, matches(item, box), box.isConfirmed else { return }
                    do { box.say(try box.resumeContinuity(item.data)) }
                    catch { box.say(error.localizedDescription) }
                }
                Button("Annuler", role: .cancel) {}
            } message: { item in
                Text(item.demo
                     ? "Les réglages, vues et réponses compatibles de la démo seront repris ici. Touche « Trier » dans Inbox pour continuer le tri."
                     : "Seuls la progression du tri et les vues, catégories et réglages compatibles seront repris ici. Aucun message ni brouillon ne sera transféré. Touche « Trier » dans Inbox pour continuer le tri.")
            }
    }

    private func payload(demo: Bool) -> Data? {
        guard phase == .active, let box, box.me.demo == demo, let outgoing, matches(outgoing, box) else { return nil }
        return outgoing.data
    }

    private func publish(_ data: Data, _ activity: NSUserActivity) {
        activity.title = "Reprendre dans Pli"
        activity.userInfo = ["pli2": data]
        activity.requiredUserInfoKeys = ["pli2"]
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        activity.isEligibleForPublicIndexing = false
    }

    private func receive(_ activity: NSUserActivity, demo: Bool) {
        guard let data = activity.userInfo?["pli2"] as? Data, (1...65_536).contains(data.count) else { return }
        if case .starting = app.session.phase {
            incoming = Transfer(demo: demo, owner: nil, data: data)
        } else if let box, box.me.demo == demo {
            incoming = Transfer(demo: demo, owner: ObjectIdentifier(box), data: data)
            refresh()
        }
    }

    private func refresh() {
        confirmed = box?.isConfirmed == true
        guard phase == .active, let box, confirmed, let data = try? box.continuityData(),
              data.count <= 65_536 else { outgoing = nil; return }
        outgoing = Transfer(demo: box.me.demo, owner: ObjectIdentifier(box), data: data)
    }
}
