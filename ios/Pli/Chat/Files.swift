import PhotosUI
import PliKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static func of(_ mime: String, _ name: String) -> UTType { UTType(filenameExtension: (name as NSString).pathExtension) ?? UTType(mimeType: mime) ?? .data }
}

extension LocalFile {
    /// Ce qui a pu être lu, et ce qu'il faut dire du reste.
    struct Read: Sendable {
        var files: [LocalFile] = []
        var heavy: [String] = []
        var missing = 0
        var problem: String? {
            let heavy = heavy.first.map { (self.heavy.count == 1 ? "« \($0) » n’est pas joint." : "\(self.heavy.count) fichiers ne sont pas joints.") + " \([LocalFile].tooBig)" }
            let missing = missing == 0 ? nil : "\(plural(missing, "fichier n’a pas pu être lu : il ne sera", "fichiers n’ont pas pu être lus : ils ne seront")) pas dans le message."
            return heavy == nil && missing == nil ? nil : [heavy, missing].compactMap(\.self).joined(separator: " ")
        }
    }
    /// Lit les fichiers choisis, hors du fil de l'écran : une vidéo de 25 Mo le figerait. Un dossier n'est pas une pièce jointe, et un fichier trop lourd pour Gmail ne se lit même pas : la mémoire du téléphone n'y suffirait pas.
    static func read(_ urls: [URL]) async -> Read {
        await slowly()
        return await Task.detached(priority: .userInitiated) {
            var out = Read(), total = 0
            for url in urls {
                let open = url.startAccessingSecurityScopedResource()
                defer { if open { url.stopAccessingSecurityScopedResource() } }
                let facts = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if let size = facts?.fileSize, total + size > maxTotal { out.heavy.append(url.lastPathComponent); continue }
                guard facts?.isDirectory != true, let data = coordinated(url) else { out.missing += 1; continue }
                total += data.count
                out.files.append(LocalFile(name: url.lastPathComponent, mime: UTType.of("", url.lastPathComponent).preferredMIMEType ?? "application/octet-stream", data: data))
            }
            return out
        }.value
    }
    /// Un fichier d'iCloud n'est parfois pas encore sur l'iPhone : lu de cette façon, il descend d'abord.
    private static func coordinated(_ url: URL) -> Data? {
        var data: Data?
        NSFileCoordinator().coordinate(readingItemAt: url, error: nil) { data = try? Data(contentsOf: $0) }
        return data
    }
    /// Les photos choisies, dans un format que tout le monde sait ouvrir.
    static func read(_ items: [PhotosPickerItem]) async -> Read {
        await slowly()
        var out = Read(), total = 0
        for (i, item) in items.enumerated() {
            let type = item.supportedContentTypes.first ?? .jpeg, isFilm = type.conforms(to: .movie)
            let name = (isFilm ? "Vidéo" : "Photo") + (items.count > 1 ? " \(i + 1)" : "")
            let film = isFilm ? try? await item.loadTransferable(type: Film.self) : nil
            if film?.isHeavy == true { out.heavy.append(name); continue }
            let data = if isFilm { film?.data } else { try? await item.loadTransferable(type: Data.self) }
            guard let data else { out.missing += 1; continue }
            // Vingt grandes photos ne tiennent pas dans un e-mail : inutile de les garder toutes en mémoire.
            guard total + data.count <= maxTotal else { out.heavy.append(name); continue }
            total += data.count
            out.files.append(LocalFile(name: "\(name).\(type.preferredFilenameExtension ?? "jpg")", mime: type.preferredMIMEType ?? "image/jpeg", data: data))
        }
        return out
    }
    /// Une vidéo se pèse avant de se lire : la photothèque la pose dans un fichier, et une longue prise y tient quand la mémoire n'y suffit pas.
    private struct Film: Transferable {
        var data: Data?
        var isHeavy = false
        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .movie) { film in
                let size = try film.file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                return size > LocalFile.maxTotal ? Film(isHeavy: true) : Film(data: try Data(contentsOf: film.file))
            }
        }
    }
    /// « -lectureLente 4 » : une pièce jointe qui met quatre secondes à venir.
    private static func slowly() async {
        #if DEBUG
        try? await Task.sleep(for: .seconds(UserDefaults.standard.double(forKey: "lectureLente")))
        #endif
    }
}

enum Files {
    static func symbol(_ mime: String, _ name: String) -> String {
        let type = UTType.of(mime, name)
        return if type.conforms(to: .pdf) { "doc.richtext" } else if type.conforms(to: .image) { "photo" }
        else if type.conforms(to: .spreadsheet) || type.conforms(to: .commaSeparatedText) { "tablecells" }
        else if type.conforms(to: .archive) { "doc.zipper" } else if type.conforms(to: .calendarEvent) { "calendar" }
        else if type.conforms(to: .audio) { "waveform" } else if type.conforms(to: .movie) { "film" } else { "doc.text" }
    }
}

/// Le trombone : une photo, ou un fichier.
struct AttachButton: View {
    /// Une photo rangée dans iCloud met du temps à venir : envoyer avant la laisserait derrière.
    @Binding var busy: Bool
    /// Le choix est à l'écran : le clavier s'est refermé, mais on écrit toujours.
    var isPicking: Binding<Bool> = .constant(false)
    var add: ([LocalFile]) -> Void
    /// Un fichier n'a pas pu être lu.
    var fail: (String) -> Void
    @State private var picksPhotos = false
    @State private var picksFiles = false
    @State private var photos: [PhotosPickerItem] = []

    var body: some View {
        Menu {
            #if PLI_PRESENTATION
            Button("Image du cachet", systemImage: "photo") {
                guard let image = UIImage(named: "Cachet")?.pngData() else { return fail("Image indisponible") }
                add([LocalFile(name: "Cachet.png", mime: "image/png", data: image)])
            }
            Button("Note de projet", systemImage: "doc.text") {
                let note = "Atelier Roche\n\nProchaine étape : valider la version mobile de la page d’accueil."
                add([LocalFile(name: "Projet.txt", mime: "text/plain", data: Data(note.utf8))])
            }
            #else
            Button("Photo ou vidéo", systemImage: "photo.on.rectangle") { isPicking.wrappedValue = true; picksPhotos = true }
            Button("Fichier", systemImage: "folder") { isPicking.wrappedValue = true; picksFiles = true }
            #endif
        } label: {
            Group { if busy { ProgressView() } else { Image(systemName: "paperclip").font(.system(size: 18, weight: .medium)) } }.foregroundStyle(Theme.foreground).frame(width: 44, height: 44).contentShape(.rect)
        }
        .disabled(busy).accessibilityLabel("Joindre un fichier")
        #if !PLI_PRESENTATION
        .photosPicker(isPresented: $picksPhotos, selection: $photos, maxSelectionCount: 20, preferredItemEncoding: .compatible)
        .fileImporter(isPresented: $picksFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): busy = true; Task { give(await LocalFile.read(urls)); busy = false }
            case .failure(let error): fail(explain(error))
            }
        }
        .onChange(of: picksPhotos || picksFiles) { _, now in isPicking.wrappedValue = now }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            (photos, busy) = ([], true)
            Task { give(await LocalFile.read(items)); busy = false }
        }
        #endif
    }
    private func give(_ read: LocalFile.Read) {
        if !read.files.isEmpty { add(read.files) }
        if let problem = read.problem { fail(problem) }
    }
}

/// Les fichiers prêts à partir.
struct FileChips: View {
    var names: [(id: String, name: String, mime: String, size: Int)]
    /// Les fichiers de l'iPhone : une photo se montre au lieu de se nommer.
    var local: [LocalFile] = []
    /// Posées sur un fond déjà teinté, elles prennent l'autre.
    var tint = Theme.fill
    var remove: (String) -> Void
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(names, id: \.id) { file in
                    if let photo = local.first(where: { $0.id.uuidString == file.id && $0.isPicture }) {
                        LocalPicture(file: photo, side: 72).frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 14, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                Button { remove(file.id) } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 24, height: 24).background(.black.opacity(0.6), in: .circle).padding(5).frame(width: 44, height: 44, alignment: .topTrailing).contentShape(.rect) }
                                    .buttonStyle(.plain).accessibilityLabel("Retirer \(file.name)")
                            }
                    } else { HStack(spacing: 8) {
                        Image(systemName: Files.symbol(file.mime, file.name)).foregroundStyle(Theme.muted)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(file.name).font(.pli(13, 600)).truncationMode(.middle)
                            Text(formatSize(file.size)).font(.pli(12)).foregroundStyle(Theme.muted)
                        }.lineLimit(1).frame(maxWidth: 160, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                        Button { remove(file.id) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(Theme.muted).frame(width: 40, height: 44).contentShape(.rect) }.buttonStyle(.plain).padding(.trailing, -8).accessibilityLabel("Retirer \(file.name)")
                    }.padding(.horizontal, 12).frame(minHeight: 48).background(tint, in: .rect(cornerRadius: 14, style: .continuous)) }
                }
            }
        }.scrollIndicators(.hidden)
    }
}
