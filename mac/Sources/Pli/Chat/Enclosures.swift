import ImageIO
import PliKit
import QuickLook
import SwiftUI

/// Le type d'un fichier, écrit en toutes lettres : « PDF » se lit plus vite qu'un dessin de feuille.
struct FileBadge: View {
    var name: String
    var mime: String
    var size: CGFloat = 36

    var body: some View {
        let ext = (name as NSString).pathExtension.uppercased()
        Group {
            if (2...4).contains(ext.count), ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                Text(ext).font(.pli(size * (ext.count > 3 ? 0.27 : 0.31), 750)).tracking(0.2)
            } else { Image(systemName: Files.symbol(mime, name)).font(.system(size: size * 0.44)) }
        }
        .foregroundStyle(Theme.onPrimary).frame(width: size, height: size).background(Theme.primary, in: .circle).accessibilityHidden(true)
    }
}

/// Un fichier : son type, son nom, et ce qu'on veut en dire dessous.
struct FileFace<Detail: View>: View {
    var name: String
    var mime: String
    @ViewBuilder var detail: Detail

    var body: some View {
        HStack(spacing: 10) {
            FileBadge(name: name, mime: mime)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.pli(12.5, 600)).foregroundStyle(Theme.foreground).truncationMode(.middle)
                detail.font(.pli(11.5)).foregroundStyle(Theme.muted)
            }.lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

/// Un fichier reçu ou envoyé. Un clic en montre l'aperçu, le bouton l'enregistre.
struct FileRow<Detail: View>: View {
    var box: Mailbox
    var file: Attachment
    var fill = Color.clear
    var go: (@MainActor () -> Void)?
    @ViewBuilder var detail: Detail
    @State private var preview: URL?
    @State private var busy = false
    @State private var over = false

    private func show() {
        guard !busy else { return }
        busy = true
        Task { do { preview = try await box.open(file) } catch { box.say(explain(error)) }; busy = false }
    }

    var body: some View {
        // Le bouton du message ne vient qu'au survol : dans une bulle, il n'existe pas.
        let tools: CGFloat = go != nil && over ? 60 : 30
        Button(action: show) {
            FileFace(name: file.title, mime: file.mime) { detail }
                .padding(.trailing, tools).padding(8).background(over ? Theme.accent : fill, in: .rect(cornerRadius: 11, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            HStack(spacing: 2) {
                if busy { ProgressView().controlSize(.small).frame(width: 28, height: 28) }
                else {
                    if let go, over { IconButton(title: "Aller au message", symbol: "text.bubble", action: go) }
                    IconButton(title: "Enregistrer…", symbol: "square.and.arrow.down") { Task { await Files.save(file, box) } }
                }
            }.padding(.trailing, 6)
        }
        .points(at: file, $over, show: show)
        .quickLookPreview($preview).tip("\(file.title)\nAperçu (Espace)")
        .onDrag { Files.provider(file, box) }.contextMenu { EntryList(groups: Files.entries(file, box, go: go)) }
        .accessibilityElement(children: .contain).accessibilityLabel("Pièce jointe \(file.title), \(formatSize(file.size))")
    }
}
extension FileRow where Detail == Text {
    init(box: Mailbox, file: Attachment, fill: Color = .clear) { self.init(box: box, file: file, fill: fill) { Text(formatSize(file.size)) } }
}

/// Une image réduite à la taille où on la montre : vingt photos de téléphone ne remplissent pas la mémoire.
private struct Thumb: Sendable {
    let image: CGImage
    /// Un logo ou une capture au fond transparent : il lui faut un papier, sinon l'encre noire disparaît de nuit.
    var isClear: Bool { ![CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) }
    var isStretched: Bool { let ratio = Double(image.width) / Double(max(image.height, 1)); return ratio > 2.2 || ratio < 0.45 }

    static func make(_ data: Data, side: CGFloat) async -> Thumb? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: Int(side * 2)]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return Thumb(image: image)
        }.value
    }
}

extension MailPages {
    /// Les photos de la démo sont toutes locales. Une seule taille suffit même pour une mosaïque.
    func preparePhotos(_ box: Mailbox) async {
        guard Start.isPresentation, box.me.demo else { return }
        let files = box.bodies.values.flatMap(\.attachments).filter { $0.isPicture && !$0.inline }
        for file in files.prefix(10) {
            guard !Task.isCancelled else { return }
            if let data = try? await box.content(file), let thumb = await Thumb.make(data, side: EnclosureCard<EmptyView>.width(.infinity)) {
                let image = thumb.image
                thumbnails.setObject(image, forKey: file.stableKey as NSString, cost: image.bytesPerRow * image.height)
            }
        }
    }
}

/// Une photo : place réservée dès le départ, et un échec se voit et se rattrape.
struct Picture: View {
    var box: Mailbox
    var file: Attachment
    /// Le plus grand côté montré.
    var side: CGFloat
    var aside = false
    var go: (@MainActor () -> Void)?
    var open: () -> Void
    @Environment(MailPages.self) private var pages: MailPages?
    private var cacheKey: NSString {
        (Start.isPresentation ? file.stableKey : "\(file.stableKey)/\(Int(side * 2))") as NSString
    }
    @State private var loaded: Thumb?
    private var thumb: Thumb? { loaded ?? pages?.thumbnails.object(forKey: cacheKey).map(Thumb.init) }
    @State private var failed = false
    @State private var attempt = 0
    @State private var over = false

    var body: some View {
        Button { if failed { failed = false; attempt += 1 } else { open() } } label: {
            Theme.fill.overlay {
                if let thumb {
                    let image = Image(decorative: thumb.image, scale: 2).resizable()
                    // Très allongée, une image coupée ne montrerait plus rien de ce qu'elle dit.
                    Group { if thumb.isClear || thumb.isStretched { image.scaledToFit().padding(thumb.isClear ? side * 0.06 : 0) } else { image.scaledToFill() } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(thumb.isClear ? Color(white: 0.97) : .clear)
                } else if failed {
                    // Petite, elle garde de quoi dire ce qui s'est passé et ce qu'un clic fera.
                    if side < 140 { VStack(spacing: 3) { Image(systemName: "photo.badge.exclamationmark").font(.system(size: 14)); Text("Réessayer").font(.pli(11.5, 600)) }.lineLimit(1).minimumScaleFactor(0.8) }
                    else { VStack(spacing: 4) { Image(systemName: "photo.badge.exclamationmark"); Text("Photo non chargée"); Text("Réessayer").fontWeight(.semibold) }.font(.pli(12)) }
                } else { ChatLoading() }
            }
            .overlay { if over, thumb != nil { Color.black.opacity(0.08) } }
            .foregroundStyle(Theme.muted).clipped().contentShape(.rect)
        }
        .buttonStyle(.plain).points(at: file, $over, show: open)
        .tip(failed ? "\(file.title)\nPhoto non chargée. Un clic la redemande." : "\(file.title)\nAperçu (Espace)").accessibilityLabel(failed ? "Photo non chargée, recharger \(file.title)" : "Agrandir \(file.title)")
        .onDrag { Files.provider(file, box) }.contextMenu { EntryList(groups: Files.entries(file, box, aside: aside, go: go)) }
        .task(id: attempt) {
            guard thumb == nil else { return }
            failed = false
            do {
                let picture = await Thumb.make(try await box.content(file), side: side)
                guard !Task.isCancelled else { return }
                if let image = picture?.image {
                    pages?.thumbnails.setObject(image, forKey: cacheKey, cost: image.bytesPerRow * image.height)
                }
                loaded = picture
                failed = picture == nil
            } catch is CancellationError {} catch { failed = true }
        }
        // Le réseau est revenu : inutile de demander à la personne de réessayer.
        .onChange(of: box.isOffline) { if failed, !box.isOffline { attempt += 1 } }
    }
}

/// Les photos d'un message, en mosaïque.
struct Pictures: View {
    var box: Mailbox
    var files: [Attachment]
    var width: CGFloat
    var radius: CGFloat = 14
    @State private var preview: URL?
    @State private var all: [URL] = []

    static func height(_ count: Int, _ width: CGFloat) -> CGFloat {
        if count < 2 { return CGFloat(count) * width * 0.75 }
        let half = (width - 3) / 2 * 0.75
        return CGFloat(count / 2) * (half + 3) - 3 + (count % 2 == 1 ? width * 0.56 + 3 : 0)
    }

    var body: some View {
        let odd = files.count > 1 && files.count % 2 == 1
        let half = (width - 3) / 2
        VStack(spacing: 3) {
            if files.count == 1 || odd { cell(files[0], width).frame(width: width, height: files.count == 1 ? width * 0.75 : width * 0.56) }
            let rest = files.count == 1 ? [] : Array(files.dropFirst(odd ? 1 : 0))
            ForEach(Array(stride(from: 0, to: rest.count, by: 2)), id: \.self) { i in
                HStack(spacing: 3) { ForEach(rest[i..<min(i + 2, rest.count)], id: \.stableKey) { cell($0, half).frame(width: half, height: half * 0.75) } }
            }
        }
        .clipShape(.rect(cornerRadius: radius, style: .continuous)).quickLookPreview($preview, in: all)
    }
    private func cell(_ file: Attachment, _ side: CGFloat) -> some View {
        Picture(box: box, file: file, side: side) {
            Task {
                do {
                    let picked = try await box.open(file)
                    // Une voisine qui ne se charge pas n'empêche pas de voir celle-ci.
                    var urls: [URL] = []
                    for other in files { if other.stableKey == file.stableKey { urls.append(picked) } else if let url = try? await box.open(other) { urls.append(url) } }
                    (all, preview) = (urls, picked)
                } catch { box.say(explain(error)) }
            }
        }
    }
}

/// Les pièces jointes d'un message, sous sa bulle et hors d'elle : ce qu'on dit d'un côté, ce qu'on envoie de l'autre.
struct EnclosureCard<Foot: View>: View {
    var box: Mailbox
    var pieces: Pieces
    /// La largeur que la discussion laisse.
    var most: CGFloat
    /// De qui il vient, quand aucune bulle ne le dit au-dessus.
    var author: Address?
    /// L'heure, quand aucune bulle ne la porte.
    @ViewBuilder var foot: Foot
    @State private var unfolded = false
    private static var few: Int { 4 }

    static func width(_ most: CGFloat) -> CGFloat { min(most, 340) }
    /// De quoi réserver sa place sous un e-mail mis en page, sans la mesurer.
    static func height(_ pieces: Pieces, _ most: CGFloat) -> CGFloat {
        if pieces.isEmpty { return 0 }
        let rows = CGFloat(min(pieces.files.count, few)) * 52 + (pieces.files.count > few ? 34 : 0)
        return Pictures.height(pieces.photos.count, width(most)) + rows + (pieces.count > 1 ? 32 : 0) + 16
    }

    var body: some View {
        let width = Self.width(most)
        let photosOnly = pieces.files.isEmpty && author == nil
        VStack(alignment: .leading, spacing: 0) {
            if let author { Text(displayName(author)).font(.pli(12.5, 600)).foregroundStyle(Theme.name(Hue.of(author.email))).padding(.horizontal, 12).padding(.top, 8).padding(.bottom, pieces.count > 1 ? 0 : 6) }
            if pieces.count > 1, !photosOnly { heading }
            if !pieces.photos.isEmpty {
                Pictures(box: box, files: pieces.photos, width: photosOnly ? width : width - 8, radius: photosOnly ? 16 : 11)
                    .padding(photosOnly ? 0 : 4).padding(.top, !photosOnly && pieces.count > 1 ? -4 : 0)
                    .overlay(alignment: .bottomTrailing) { if photosOnly { foot.modifier(OnPicture()) } }
            }
            if !pieces.files.isEmpty {
                let folds = pieces.files.count > Self.few && !unfolded
                VStack(spacing: 0) {
                    ForEach(folds ? Array(pieces.files.prefix(Self.few - 1)) : pieces.files, id: \.stableKey) { FileRow(box: box, file: $0) }
                    if pieces.files.count > Self.few {
                        Button(unfolded ? "Réduire" : "Voir les \(pieces.files.count - Self.few + 1) autres fichiers") { unfolded.toggle() }
                            .buttonStyle(.pliWord).font(.pli(12, 600)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity).frame(height: 32)
                    }
                }.padding(4)
            }
            if !photosOnly { foot.frame(maxWidth: .infinity, alignment: .trailing) }
        }
        .frame(width: width)
        .background { if !photosOnly { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.bubble) } }
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border).allowsHitTesting(false) }
        .foregroundStyle(Theme.foreground)
        .accessibilityElement(children: .contain).accessibilityLabel(plural(pieces.count, "pièce jointe", "pièces jointes"))
    }

    private var heading: some View {
        HStack(spacing: 6) {
            Image(systemName: "paperclip").font(.system(size: 10.5, weight: .semibold)).accessibilityHidden(true)
            // Dans une discussion étroite, le mot court plutôt qu'une ligne coupée en deux.
            ViewThatFits(in: .horizontal) { ForEach(["pièces jointes", "fichiers"], id: \.self) { Text("\(pieces.count) \($0)").lineLimit(1).fixedSize() } }
                .font(.pli(12, 600)).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
            Button("Tout enregistrer") { Task { await Files.save(pieces.all, box) } }.buttonStyle(.pliWord).font(.pli(12, 600)).foregroundStyle(Theme.foreground).fixedSize().contentShape(.rect)
        }.foregroundStyle(Theme.muted).padding(.leading, 12).padding(.trailing, 14).frame(height: 32)
    }
}

/// L'heure posée sur une photo, sur un voile assez sombre pour se lire partout.
private struct OnPicture: ViewModifier {
    func body(content: Content) -> some View {
        content.environment(\.colorScheme, .dark).foregroundStyle(.white).padding(.vertical, 1).background(.black.opacity(0.62), in: .capsule).padding(7).allowsHitTesting(false)
    }
}
