import ImageIO
import PliKit
import QuickLook
import SwiftUI

/// Le type d'un fichier, écrit en toutes lettres : « PDF » se lit plus vite qu'un dessin de feuille.
struct FileBadge: View {
    var name: String
    var mime: String
    var size: CGFloat = 42

    var body: some View {
        let ext = (name as NSString).pathExtension.uppercased()
        Group {
            if (2...4).contains(ext.count), ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                Text(ext).font(.system(size: size * (ext.count > 3 ? 0.27 : 0.31), weight: .bold))
            } else { Image(systemName: Files.symbol(mime, name)).font(.system(size: size * 0.44)) }
        }
        .foregroundStyle(Theme.onPrimary).frame(width: size, height: size).background(Theme.primary, in: .circle).accessibilityHidden(true)
    }
}

/// Un fichier : son type, son nom, son poids.
struct FileFace: View {
    var name: String
    var mime: String
    var size: Int
    var busy = false
    var author: String?

    var body: some View {
        HStack(spacing: 12) {
            FileBadge(name: name, mime: mime).opacity(busy ? 0.35 : 1).overlay { if busy { ProgressView() } }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.pli(14, 600)).foregroundStyle(Theme.foreground).truncationMode(.middle)
                Text([author, formatSize(size)].compactMap { $0 }.joined(separator: " · ")).font(.pli(12)).foregroundStyle(Theme.muted)
            }.lineLimit(1)
            Spacer(minLength: 0)
        }.padding(9)
    }
}

#if !PLI_PRESENTATION
extension View {
    @ViewBuilder func attachmentPreview(_ selection: Binding<URL?>, in files: [URL] = []) -> some View {
        if files.isEmpty { quickLookPreview(selection) }
        else { quickLookPreview(selection, in: files) }
    }
}
#endif

/// Un fichier reçu ou envoyé. Toucher l'ouvre : l'aperçu sait ensuite l'enregistrer, le partager ou l'imprimer.
struct FileRow: View {
    var box: Mailbox
    var file: Attachment
    var author: String?
    @State private var preview: URL?
    @State private var busy = false

    var body: some View {
        Button {
            guard !busy else { return }
            busy = true
            Task { do { preview = try await box.open(file) } catch { box.say(explain(error)) }; busy = false }
        } label: { FileFace(name: file.title, mime: file.mime, size: file.size, busy: busy, author: author) }
            .buttonStyle(.row).clipShape(.rect(cornerRadius: 13, style: .continuous)).attachmentPreview($preview)
            .accessibilityElement(children: .ignore).accessibilityLabel(["Pièce jointe " + file.title, author, formatSize(file.size)].compactMap { $0 }.joined(separator: ", ")).accessibilityAddTraits(.isButton)
    }
}

/// Une invitation d'agenda : ce qui se passe et quand, au lieu de « invite.ics ». La toucher l'ajoute à Calendrier.
private struct InvitationRow: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var file: Attachment
    @State private var invitation: Invitation?
    @State private var isAdding = false

    var body: some View {
        Group {
            if let invitation, app.session.isPresentation, !invitation.isCancelled {
                face(invitation, "calendar", invitation.when(now: box.now)).accessibilityElement(children: .combine)
            } else if let invitation, !invitation.isCancelled {
                Button { isAdding = true } label: { face(invitation, "calendar.badge.plus", invitation.when(now: box.now)) }
                    .buttonStyle(.row).clipShape(.rect(cornerRadius: 13, style: .continuous))
                    .accessibilityElement(children: .ignore).accessibilityLabel("Rendez-vous \(invitation.title), \(invitation.when(now: box.now))").accessibilityHint("Ajouter à Calendrier").accessibilityAddTraits(.isButton)
            } else if let invitation {
                face(invitation, "calendar.badge.minus", "Annulé · \(invitation.when(now: box.now))").accessibilityElement(children: .combine)
            } else { FileRow(box: box, file: file) }
        }
        .task { if invitation == nil { invitation = await read() } }
        .sheet(isPresented: $isAdding) {
            if let invitation { EventEditor(invitation: invitation) { isAdded in isAdding = false; if isAdded { box.say("Ajouté à Calendrier") } }.ignoresSafeArea() }
        }
    }
    private func read() async -> Invitation? {
        #if DEBUG
        // « -invitation YES » : les fichiers de la démo se lisent comme cette invitation.
        if UserDefaults.standard.bool(forKey: "invitation") {
            return Invitation(Data("BEGIN:VCALENDAR\nMETHOD:REQUEST\nBEGIN:VEVENT\nDTSTART;TZID=Europe/Paris:20270114T140000\nDTEND;TZID=Europe/Paris:20270114T153000\nRRULE:FREQ=WEEKLY;BYDAY=TH;COUNT=4\nSUMMARY:Visite du chantier\nLOCATION:12 rue des Lilas\\nLyon\nDESCRIPTION:Apporter les plans.\nEND:VEVENT\nEND:VCALENDAR".utf8))
        }
        #endif
        return (try? await box.content(file)).flatMap(Invitation.init)
    }
    private func face(_ invitation: Invitation, _ symbol: String, _ when: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.onPrimary).frame(width: 42, height: 42).background(Theme.primary, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(invitation.title).font(.pli(14, 600)).foregroundStyle(Theme.foreground)
                Text(when).font(.pli(12)).foregroundStyle(Theme.muted)
            }.lineLimit(1)
            Spacer(minLength: 0)
        }.padding(9)
    }
}
private extension Attachment {
    var showsInvitation: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "invitation") { return true }
        #endif
        return isInvitation
    }
}

/// Une image réduite à la taille où on la montre : vingt photos ne remplissent pas la mémoire.
private struct Thumb: Sendable {
    let image: CGImage
    /// Un logo ou une capture au fond transparent : il lui faut un papier, sinon l'encre noire disparaît de nuit.
    let isClear: Bool
    var isStretched: Bool { let ratio = Double(image.width) / Double(max(image.height, 1)); return ratio > 2.2 || ratio < 0.45 }

    static func make(_ data: Data, side: CGFloat) async -> Thumb? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: Int(side * 3)]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return Thumb(image: image, isClear: ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo))
        }.value
    }
}

/// Une photo : place réservée dès le départ, et un échec se voit et se rattrape.
struct Picture: View {
    var box: Mailbox
    var file: Attachment
    /// Le plus grand côté montré.
    var side: CGFloat
    var open: () -> Void
    @State private var thumb: Thumb?
    @State private var failed = false
    @State private var attempt = 0
    @State private var isNear = false

    var body: some View {
        Button { if failed { failed = false; attempt += 1 } else { open() } } label: {
            Theme.fill.overlay {
                if let thumb {
                    let image = Image(decorative: thumb.image, scale: 3).resizable()
                    // Très allongée, une image coupée ne montrerait plus rien de ce qu'elle dit.
                    Group { if thumb.isClear || thumb.isStretched { image.scaledToFit().padding(thumb.isClear ? side * 0.06 : 0) } else { image.scaledToFill() } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(thumb.isClear ? Color(white: 0.97) : .clear)
                } else if failed {
                    VStack(spacing: 4) { Image(systemName: "photo.badge.exclamationmark"); Text("Réessayer").fontWeight(.semibold) }.font(.pli(13)).lineLimit(1).minimumScaleFactor(0.7)
                } else if isNear { ReadingProgress() }
            }.foregroundStyle(Theme.muted).clipped().contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(failed ? "Photo non chargée, recharger \(file.title)" : "Agrandir \(file.title)")
        // Une longue discussion n'a pas à télécharger toutes ses photos pour en montrer deux.
        .onNearness { if $0 { isNear = true } }
        .task(id: isNear ? attempt : nil) {
            guard isNear, thumb == nil else { return }
            failed = false
            do {
                thumb = await Thumb.make(try await box.content(file), side: side)
                failed = thumb == nil
            } catch is CancellationError {} catch { failed = true }
        }
        // Le réseau est revenu : inutile de demander à la personne de réessayer.
        .onChange(of: box.isOffline) { if failed, !box.isOffline { attempt += 1 } }
    }
}

/// Une photo choisie sur l'iPhone : on voit ce qu'on envoie, pas son nom.
struct LocalPicture: View {
    var file: LocalFile
    var side: CGFloat
    @State private var thumb: CGImage?
    var body: some View {
        Theme.fill.overlay { if let thumb { Image(decorative: thumb, scale: 3).resizable().scaledToFill() } else { Image(systemName: "photo").foregroundStyle(Theme.muted) } }.clipped()
            .task(id: file.id) { thumb = await Thumb.make(file.data, side: side)?.image }
            .accessibilityElement().accessibilityLabel(file.name).accessibilityAddTraits(.isImage)
    }
}
extension LocalFile { var isPicture: Bool { mime.hasPrefix("image/") } }

/// Des photos côte à côte : deux par rangée, la première en large si leur nombre est impair.
private struct Mosaic<Cell: View>: View {
    var count: Int
    var width: CGFloat
    @ViewBuilder var cell: (Int, CGFloat) -> Cell
    static func height(_ count: Int, _ width: CGFloat) -> CGFloat {
        if count < 2 { return CGFloat(count) * width * 0.75 }
        let half = (width - 3) / 2 * 0.75
        return CGFloat(count / 2) * (half + 3) - 3 + (count % 2 == 1 ? width * 0.56 + 3 : 0)
    }
    var body: some View {
        let odd = count % 2 == 1, half = (width - 3) / 2
        VStack(spacing: 3) {
            if odd { cell(0, width).frame(width: width, height: count == 1 ? width * 0.75 : width * 0.56) }
            ForEach(Array(stride(from: odd ? 1 : 0, to: count, by: 2)), id: \.self) { i in
                HStack(spacing: 3) { ForEach([i, i + 1], id: \.self) { cell($0, half).frame(width: half, height: half * 0.75) } }
            }
        }
    }
}

/// Ce qui est en train de partir, déjà comme il sera une fois parti.
struct LeavingCard<Foot: View>: View {
    var files: [LocalFile]
    var most: CGFloat
    @ViewBuilder var foot: Foot
    static func height(_ files: [LocalFile], _ most: CGFloat) -> CGFloat {
        let photos = files.filter(\.isPicture).count
        return files.isEmpty ? 0 : Mosaic<EmptyView>.height(photos, min(most, 340)) + CGFloat(files.count - photos) * 60 + 12
    }
    var body: some View {
        let width = min(most, 340), photos = files.filter(\.isPicture), rest = files.filter { !$0.isPicture }, bare = rest.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            if !photos.isEmpty {
                Mosaic(count: photos.count, width: bare ? width : width - 8) { i, side in LocalPicture(file: photos[i], side: side) }
                    .clipShape(.rect(cornerRadius: bare ? 18 : 14, style: .continuous)).padding(bare ? 0 : 4)
                    .overlay(alignment: .bottomTrailing) { if bare { foot.modifier(OnPicture()) } }
            }
            if !bare {
                VStack(spacing: 0) { ForEach(rest) { FileFace(name: $0.name, mime: $0.mime, size: $0.data.count) } }.padding(4)
                foot.foregroundStyle(Theme.muted).padding(.horizontal, 14).padding(.bottom, 9).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }.frame(width: width).background { if !bare { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.bubble).bubbleShadow() } }
    }
}

/// Les photos d'un message, en mosaïque.
private struct Pictures: View {
    var box: Mailbox
    var files: [Attachment]
    var width: CGFloat
    var radius: CGFloat
    @State private var preview: URL?
    /// Ce que l'aperçu fait défiler. Une fois ouvert, il sauterait à une autre photo si cette liste changeait.
    @State private var all: [URL] = []
    /// Les photos arrivées sur l'iPhone, prêtes à s'agrandir.
    @State private var ready: [String: URL] = [:]

    var body: some View {
        Mosaic(count: files.count, width: width) { i, side in
            Picture(box: box, file: files[i], side: side) { Task { await open(files[i]) } }.id(files[i].stableKey)
        }
        .clipShape(.rect(cornerRadius: radius, style: .continuous)).attachmentPreview($preview, in: all)
    }
    /// La photo touchée s'ouvre avec celles qui arrivent dans la seconde : une photo lente n'empêche pas de voir les autres.
    private func open(_ file: Attachment) async {
        do {
            let one = try await box.open(file)
            ready = [file.stableKey: one]
            let others = files.filter { $0.stableKey != file.stableKey }.map { other in Task { ready[other.stableKey] = try? await box.open(other) } }
            let bell = Task { try? await Task.sleep(for: .seconds(1)) }
            Task { for other in others { await other.value }; bell.cancel() }
            await bell.value
            (all, preview) = (files.compactMap { ready[$0.stableKey] }, one)
        } catch { box.say(explain(error)) }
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
        return Mosaic<EmptyView>.height(pieces.photos.count, width(most)) + CGFloat(min(pieces.files.count, few)) * 60 + 12
    }

    var body: some View {
        let width = Self.width(most)
        let photosOnly = pieces.files.isEmpty && author == nil
        VStack(alignment: .leading, spacing: 0) {
            if let author { Text(displayName(author)).font(.pli(13, 600)).foregroundStyle(Theme.name(Hue.of(author.email))).padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4) }
            if !pieces.photos.isEmpty {
                Pictures(box: box, files: pieces.photos, width: photosOnly ? width : width - 8, radius: photosOnly ? 18 : 14)
                    .padding(photosOnly ? 0 : 4).overlay(alignment: .bottomTrailing) { if photosOnly { foot.modifier(OnPicture()) } }
            }
            if !pieces.files.isEmpty {
                let folds = pieces.files.count > Self.few && !unfolded
                VStack(spacing: 0) {
                    ForEach(folds ? Array(pieces.files.prefix(Self.few - 1)) : pieces.files, id: \.stableKey) { if $0.showsInvitation { InvitationRow(box: box, file: $0) } else { FileRow(box: box, file: $0) } }
                    if folds { Button("Voir les \(pieces.files.count - Self.few + 1) autres fichiers") { unfolded = true }.buttonStyle(.word).font(.pli(13, 600)).foregroundStyle(Theme.primary).frame(maxWidth: .infinity) }
                }.padding(4)
            }
            if !photosOnly { foot.frame(maxWidth: .infinity, alignment: .trailing) }
        }
        .frame(width: width)
        .background { if !photosOnly { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.bubble).bubbleShadow() } }
        .foregroundStyle(Theme.foreground)
        .accessibilityElement(children: .contain).accessibilityLabel(plural(pieces.count, "pièce jointe", "pièces jointes"))
    }
}

/// L'heure posée sur une photo, sur un voile assez sombre pour se lire partout.
private struct OnPicture: ViewModifier {
    func body(content: Content) -> some View {
        content.environment(\.colorScheme, .dark).foregroundStyle(.white).padding(.vertical, 2).background(.black.opacity(0.62), in: .capsule).padding(8).allowsHitTesting(false)
    }
}
