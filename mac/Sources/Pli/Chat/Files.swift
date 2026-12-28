import AppKit
import PliKit
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static func of(_ mime: String, _ name: String) -> UTType { UTType(filenameExtension: (name as NSString).pathExtension) ?? UTType(mimeType: mime) ?? .data }
}

extension LocalFile {
    /// Lit un fichier choisi, déposé ou collé. Un dossier n'est pas une pièce jointe.
    static func read(_ urls: [URL]) -> [LocalFile] {
        urls.compactMap { url in
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true, let data = try? Data(contentsOf: url) else { return nil }
            return LocalFile(name: url.lastPathComponent, mime: UTType.of("", url.lastPathComponent).preferredMIMEType ?? "application/octet-stream", data: data)
        }
    }
    static let refused = "Ce fichier ne peut pas être joint. Un dossier doit d’abord être compressé."
    /// Ce que contient le presse-papiers : des fichiers copiés, ou une image. `nil` : du texte, ou rien.
    static func pasted(_ board: NSPasteboard) -> [LocalFile]? {
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { return read(urls) }
        guard board.string(forType: .string) == nil, let image = NSImage(pasteboard: board), let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        return [LocalFile(name: "Image collée.png", mime: "image/png", data: png)]
    }
    /// Les fichiers choisis, et ce qu'il faut dire si l'un d'eux n'a pas pu être lu.
    @MainActor static func choose() async -> (files: [LocalFile], problem: String?) {
        let panel = NSOpenPanel()
        (panel.allowsMultipleSelection, panel.canChooseDirectories, panel.prompt) = (true, false, "Joindre")
        guard await panel.ask() else { return ([], nil) }
        let files = read(panel.urls), missing = panel.urls.count - files.count
        return (files, missing == 0 ? nil : "\(plural(missing, "fichier n’a pas pu être lu : il ne sera", "fichiers n’ont pas pu être lus : ils ne seront")) pas dans le message.")
    }
    @MainActor static func choosePhoto() async -> URL? {
        let panel = NSOpenPanel()
        (panel.allowedContentTypes, panel.canChooseDirectories, panel.prompt) = ([.image], false, "Choisir")
        panel.directoryURL = .picturesDirectory
        return await panel.ask() ? panel.url : nil
    }
}

extension NSSavePanel {
    /// Attaché à la fenêtre, sans bloquer le reste de l'app : le courrier continue d'arriver derrière.
    func ask() async -> Bool {
        if let window = NSApp.keyWindow, window.attachedSheet == nil { return await beginSheetModal(for: window) == .OK }
        return await begin() == .OK
    }
}

/// Télécharger, ouvrir, enregistrer une pièce jointe.
@MainActor enum Files {
    static func save(_ file: Attachment, _ box: Mailbox) async {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.title
        panel.directoryURL = .downloadsDirectory
        guard await panel.ask(), let url = panel.url else { return }
        do { try await box.content(file).write(to: url, options: .atomic); box.say("Enregistré : \(url.lastPathComponent)") }
        catch { box.say(explain(error)) }
    }
    /// Tout un message d'un coup, dans le dossier choisi. Un fichier déjà là n'est jamais remplacé.
    static func save(_ files: [Attachment], _ box: Mailbox) async {
        if files.count == 1 { return await save(files[0], box) }
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories, panel.prompt) = (false, true, true, "Enregistrer ici")
        panel.message = "Choisis où ranger ces \(files.count) fichiers."
        panel.directoryURL = .downloadsDirectory
        if await panel.ask(), let folder = panel.url { await save(files, into: folder, box) }
    }
    static func save(_ files: [Attachment], into folder: URL, _ box: Mailbox) async {
        var done = 0, problem: String?
        for file in files {
            do { try await box.content(file).write(to: free(file.title, in: folder), options: .withoutOverwriting); done += 1 }
            catch { problem = explain(error) }
        }
        if let problem { box.say(done == 0 ? problem : "\(done) fichiers sur \(files.count) enregistrés. \(problem)") }
        else { box.say("\(done) fichiers enregistrés dans « \(folder.lastPathComponent) »") }
    }
    /// « Devis.pdf », puis « Devis 2.pdf ».
    private static func free(_ name: String, in folder: URL) -> URL {
        let (stem, ext) = ((name as NSString).deletingPathExtension, (name as NSString).pathExtension)
        var url = folder.appending(path: name), number = 2
        while FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            url = folder.appending(path: ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)")
            number += 1
        }
        return url
    }
    /// `go` : retrouver le message qui portait ce fichier. `aside` : il est rangé avec les signatures.
    static func entries(_ file: Attachment, _ box: Mailbox, aside: Bool = false, go: (@MainActor () -> Void)? = nil) -> [[Entry]] {
        // Un programme ne se lance pas depuis un e-mail : on l'enregistre, et macOS prévient à l'ouverture.
        [go.map { [Entry("Aller au message", "text.bubble", $0)] } ?? [], (file.isRisky ? [] : [
            Entry("Ouvrir", "arrow.up.forward.app") { Task { do { NSWorkspace.shared.open(try await box.open(file)) } catch { box.say(explain(error)) } } },
        ]) + [
            Entry("Enregistrer…", "square.and.arrow.down") { Task { await save(file, box) } },
        ], !file.isPicture ? [] : [
            aside ? Entry("Ce n’est pas une signature", "eye") { box.mark(file, asLogo: false) } : Entry("C’est une signature : la masquer", "eye.slash") { box.mark(file, asLogo: true) },
        ]]
    }
    /// Le fichier sous la souris : Espace en montre l'aperçu, comme dans le Finder.
    static var pointed: (id: String, show: () -> Void)?
    fileprivate static func point(_ id: String, _ over: Bool, _ show: @escaping () -> Void) {
        if over { pointed = (id, show) } else if pointed?.id == id { pointed = nil }
    }
    /// Glisser une pièce jointe vers le Bureau ou une autre app : le fichier n'est lu qu'au dépôt.
    static func provider(_ file: Attachment, _ box: Mailbox) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.suggestedName = file.title
        provider.registerFileRepresentation(forTypeIdentifier: UTType.of(file.mime, file.title).identifier, visibility: .all) { done in
            Task { @MainActor in do { done(try await box.open(file), false, nil) } catch { done(nil, false, error) } }
            return nil
        }
        return provider
    }
    static func symbol(_ mime: String, _ name: String) -> String {
        let type = UTType.of(mime, name)
        return if type.conforms(to: .pdf) { "doc.richtext" } else if type.conforms(to: .image) { "photo" }
        else if type.conforms(to: .spreadsheet) || type.conforms(to: .commaSeparatedText) { "tablecells" }
        else if type.conforms(to: .archive) { "doc.zipper" } else if type.conforms(to: .calendarEvent) { "calendar" }
        else if type.conforms(to: .audio) { "waveform" } else if type.conforms(to: .movie) { "film" } else { "doc.text" }
    }
}

/// Les fichiers prêts à partir.
struct FileChips: View {
    var names: [(id: String, name: String, mime: String, size: Int)]
    /// Posées sur un fond déjà teinté, elles prennent l'autre.
    var tint = Theme.fill
    var remove: (String) -> Void
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(names, id: \.id) { file in
                    HStack(spacing: 6) {
                        Image(systemName: Files.symbol(file.mime, file.name)).foregroundStyle(Theme.muted)
                        Text(file.name).font(.pli(12, 500)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 170)
                        Text(formatSize(file.size)).font(.pli(11)).foregroundStyle(Theme.muted)
                        Button { remove(file.id) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted).frame(width: 24, height: 24).contentShape(.rect) }.buttonStyle(.pliTouch(12)).padding(.horizontal, -5).tip("Retirer").accessibilityLabel("Retirer \(file.name)")
                    }.padding(.horizontal, 9).frame(height: 28).background(tint, in: .rect(cornerRadius: 8))
                }
            }
        }.scrollIndicators(.never)
    }
}

extension View {
    /// La souris passe sur ce fichier. Il s'oublie aussi quand il quitte l'écran sous elle : aucun survol ne l'annonce.
    func points(at file: Attachment, _ over: Binding<Bool>, show: @escaping () -> Void) -> some View {
        pointed { over.wrappedValue = $0; Files.point(file.stableKey, $0, show) }.onDisappear { Files.point(file.stableKey, false, show) }
    }
}
