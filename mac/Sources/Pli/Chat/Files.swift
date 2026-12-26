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

private extension NSSavePanel {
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
    static func entries(_ file: Attachment, _ box: Mailbox) -> [[Entry]] {
        // Un programme ne se lance pas depuis un e-mail : on l'enregistre, et macOS prévient à l'ouverture.
        [(file.isRisky ? [] : [
            Entry("Ouvrir", "arrow.up.forward.app") { Task { do { NSWorkspace.shared.open(try await box.open(file)) } catch { box.say(explain(error)) } } },
        ]) + [
            Entry("Enregistrer sous…", "square.and.arrow.down") { Task { await save(file, box) } },
        ]]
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

struct FileRow: View {
    var box: Mailbox
    var file: Attachment
    var fill = Color.primary.opacity(0.06)
    @State private var preview: URL?
    @State private var busy = false
    @State private var over = false

    var body: some View {
        Button {
            busy = true
            Task { do { preview = try await box.open(file) } catch { box.say(explain(error)) }; busy = false }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: Files.symbol(file.mime, file.title)).font(.system(size: 16)).foregroundStyle(Theme.onPrimary).frame(width: 36, height: 36).background(Theme.primary, in: .rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(file.title).font(.pli(12.5, 600)).lineLimit(1).truncationMode(.middle)
                    Text(formatSize(file.size)).font(.pli(11.5)).opacity(0.75)
                }
                Spacer(minLength: 6)
                if busy { ProgressView().controlSize(.small) }
            }
            .padding(7).background(fill.opacity(over ? 1.6 : 1), in: .rect(cornerRadius: 12)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { over = $0 }.quickLookPreview($preview).help("Aperçu")
        .onDrag { Files.provider(file, box) }.contextMenu { EntryList(groups: Files.entries(file, box)) }
        .accessibilityLabel("Pièce jointe \(file.title), \(formatSize(file.size))")
    }
}

/// Une photo de la discussion : place réservée dès le départ, et un échec se voit et se rattrape.
private struct Picture: View {
    var box: Mailbox
    var file: Attachment
    var open: () -> Void
    @State private var image: NSImage?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Button { if failed { failed = false; attempt += 1 } else { open() } } label: {
            Color.primary.opacity(0.08).overlay {
                if let image { Image(nsImage: image).resizable().scaledToFill() }
                else if failed { VStack(spacing: 4) { Image(systemName: "photo.badge.exclamationmark"); Text("Photo non chargée"); Text("Réessayer").fontWeight(.semibold) }.font(.pli(12)) }
                else { ProgressView().controlSize(.small) }
            }.clipped().contentShape(.rect)
        }
        .buttonStyle(.plain).help(file.title).accessibilityLabel(failed ? "Recharger \(file.title)" : "Agrandir \(file.title)")
        .onDrag { Files.provider(file, box) }.contextMenu { EntryList(groups: Files.entries(file, box)) }
        .task(id: attempt) {
            guard image == nil else { return }
            failed = false
            do { image = NSImage(data: try await box.content(file)); failed = image == nil } catch is CancellationError {} catch { failed = true }
        }
        // Le réseau est revenu : inutile de demander à la personne de réessayer.
        .onChange(of: box.isOffline) { if failed, !box.isOffline { attempt += 1 } }
    }
}

struct Pictures: View {
    var box: Mailbox
    var files: [Attachment]
    var width: CGFloat
    @State private var preview: URL?
    @State private var all: [URL] = []

    var body: some View {
        let odd = files.count > 1 && files.count % 2 == 1
        let half = (width - 3) / 2
        VStack(spacing: 3) {
            if files.count == 1 || odd { cell(files[0]).frame(width: width, height: files.count == 1 ? width * 0.75 : width * 0.56) }
            let rest = files.count == 1 ? [] : Array(files.dropFirst(odd ? 1 : 0))
            ForEach(Array(stride(from: 0, to: rest.count, by: 2)), id: \.self) { i in
                HStack(spacing: 3) { ForEach(rest[i..<min(i + 2, rest.count)], id: \.stableKey) { cell($0).frame(width: half, height: half * 0.75) } }
            }
        }
        .clipShape(.rect(cornerRadius: 14)).quickLookPreview($preview, in: all)
    }
    private func cell(_ file: Attachment) -> some View {
        Picture(box: box, file: file) {
            Task {
                do {
                    var urls: [URL] = []
                    for other in files { urls.append(try await box.open(other)) }
                    all = urls
                    preview = try await box.open(file)
                } catch { box.say(explain(error)) }
            }
        }
    }
}

/// Les fichiers prêts à partir.
struct FileChips: View {
    var names: [(id: String, name: String, mime: String, size: Int)]
    var remove: (String) -> Void
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(names, id: \.id) { file in
                    HStack(spacing: 6) {
                        Image(systemName: Files.symbol(file.mime, file.name)).foregroundStyle(Theme.muted)
                        Text(file.name).font(.pli(12, 500)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 170)
                        Text(formatSize(file.size)).font(.pli(11)).foregroundStyle(Theme.muted)
                        Button { remove(file.id) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }.buttonStyle(.plain).accessibilityLabel("Retirer \(file.name)")
                    }.padding(.horizontal, 9).frame(height: 28).background(Theme.fill, in: .rect(cornerRadius: 8))
                }
            }
        }.scrollIndicators(.never)
    }
}
