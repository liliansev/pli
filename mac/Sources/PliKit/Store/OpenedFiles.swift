import Foundation

/// Les pièces jointes qu'on a ouvertes : Aperçu et les autres apps ne savent lire que de vrais fichiers.
/// Le dossier disparaît à la déconnexion, et quand une autre boîte prend la place.
public struct OpenedFiles: Sendable {
    let root: URL
    /// `root` appartient à Pli : il est effacé en entier.
    init(root: URL = FileManager.default.temporaryDirectory.appending(path: "Pli", directoryHint: .isDirectory)) { self.root = root }
    public static let standard = OpenedFiles()

    /// Un dossier par pièce jointe : deux fichiers du même nom ne se mélangent pas.
    func url(_ file: Attachment) -> URL {
        root.appending(path: String(stableHash(file.stableKey)), directoryHint: .isDirectory).appending(path: file.name.replacingOccurrences(of: "/", with: "-"))
    }
    func erase() { try? FileManager.default.removeItem(at: root) }
}

extension Mailbox {
    /// La pièce jointe sous forme de fichier, pour l'aperçu, une autre app ou un glisser-déposer.
    public func open(_ file: Attachment) async throws -> URL {
        let url = opened.url(file)
        if !isClosed, FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { return url }
        let data = try await content(file)
        // Déconnexion pendant le téléchargement : rien ne doit revenir dans le dossier qu'on vient d'effacer.
        guard !isClosed else { throw CancellationError() }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return url
    }
}
