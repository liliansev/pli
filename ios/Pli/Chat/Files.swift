import PhotosUI
import PliKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static func of(_ mime: String, _ name: String) -> UTType { UTType(filenameExtension: (name as NSString).pathExtension) ?? UTType(mimeType: mime) ?? .data }
}

extension LocalFile {
    /// Lit les fichiers choisis. Un dossier n'est pas une pièce jointe.
    static func read(_ urls: [URL]) -> [LocalFile] {
        urls.compactMap { url in
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true, let data = try? Data(contentsOf: url) else { return nil }
            return LocalFile(name: url.lastPathComponent, mime: UTType.of("", url.lastPathComponent).preferredMIMEType ?? "application/octet-stream", data: data)
        }
    }
    /// Les photos choisies, dans un format que tout le monde sait ouvrir.
    static func read(_ items: [PhotosPickerItem]) async -> [LocalFile] {
        var out: [LocalFile] = []
        for (i, item) in items.enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let type = item.supportedContentTypes.first ?? .jpeg
            let name = (type.conforms(to: .movie) ? "Vidéo" : "Photo") + (items.count > 1 ? " \(i + 1)" : "")
            out.append(LocalFile(name: "\(name).\(type.preferredFilenameExtension ?? "jpg")", mime: type.preferredMIMEType ?? "image/jpeg", data: data))
        }
        return out
    }
    /// Ce qu'il faut dire quand tout n'a pas pu être lu.
    static func missing(_ count: Int) -> String? {
        count == 0 ? nil : "\(plural(count, "fichier n’a pas pu être lu : il ne sera", "fichiers n’ont pas pu être lus : ils ne seront")) pas dans le message."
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
    var add: ([LocalFile]) -> Void
    /// Un fichier n'a pas pu être lu.
    var fail: (String) -> Void
    @State private var picksPhotos = false
    @State private var picksFiles = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var busy = false

    var body: some View {
        Menu {
            Button("Photo ou vidéo", systemImage: "photo.on.rectangle") { picksPhotos = true }
            Button("Fichier", systemImage: "folder") { picksFiles = true }
        } label: {
            Group { if busy { ProgressView() } else { Image(systemName: "paperclip").font(.system(size: 20, weight: .medium)) } }.foregroundStyle(Theme.foreground).frame(width: 44, height: 44).contentShape(.rect)
        }
        .disabled(busy).accessibilityLabel("Joindre un fichier")
        .photosPicker(isPresented: $picksPhotos, selection: $photos, maxSelectionCount: 20, preferredItemEncoding: .compatible)
        .fileImporter(isPresented: $picksFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): give(LocalFile.read(urls), of: urls.count)
            case .failure(let error): fail(explain(error))
            }
        }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            (photos, busy) = ([], true)
            Task { give(await LocalFile.read(items), of: items.count); busy = false }
        }
    }
    private func give(_ files: [LocalFile], of count: Int) {
        if !files.isEmpty { add(files) }
        if let problem = LocalFile.missing(count - files.count) { fail(problem) }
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
            HStack(spacing: 8) {
                ForEach(names, id: \.id) { file in
                    HStack(spacing: 8) {
                        Image(systemName: Files.symbol(file.mime, file.name)).foregroundStyle(Theme.muted)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(file.name).font(.pli(14, 600)).truncationMode(.middle)
                            Text(formatSize(file.size)).font(.pli(12)).foregroundStyle(Theme.muted)
                        }.lineLimit(1).frame(maxWidth: 160, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                        Button { remove(file.id) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(Theme.muted).frame(width: 40, height: 44).contentShape(.rect) }.buttonStyle(.plain).padding(.trailing, -8).accessibilityLabel("Retirer \(file.name)")
                    }.padding(.horizontal, 12).frame(minHeight: 48).background(tint, in: .rect(cornerRadius: 14, style: .continuous))
                }
            }
        }.scrollIndicators(.hidden)
    }
}
