import PliKit
import SwiftUI

/// Le volet à droite de la discussion : ce qu'on sait de la personne, ou tout ce qu'on s'est envoyé.
struct SideView: View {
    static let width: CGFloat = 300
    /// Avec la marge qui le sépare du bord de la fenêtre.
    static let column = width + 8
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var panel: SidePanel
    /// Fenêtre étroite : le volet cache la discussion.
    var covers = false

    /// Le nombre dit, depuis les infos, s'il y a quelque chose à chercher à côté.
    private var filesTitle: String {
        let count = box.pieces.shown.count
        // Tant que des messages plus anciens restent à lire, ce nombre n'est qu'un début.
        let partial = box.pieces.isKnown ? box.pieces.hasMore : box.hasOlder
        return count == 0 ? "Pièces jointes" : "Pièces jointes \(count > 99 ? "99+" : partial ? "\(count)+" : "\(count)")"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Segments("Volet", selection: Binding { panel } set: { app.show($0) }, [("Infos", .info), (filesTitle, .files)])
                CloseButton(title: "Fermer le volet", keys: panel.keys) { app.closePanel() }
            }.padding(.horizontal, 12).padding(.vertical, 10).background(Theme.fill)
            Theme.border.frame(height: 1)
            switch panel {
            case .info: InfoPanel(box: box, covers: covers)
            case .files: FilesPanel(box: box, covers: covers).id(box.openKey)
            }
        }.frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Toutes les pièces jointes échangées dans la discussion, mois par mois.
struct FilesPanel: View {
    private enum Kind: Hashable { case all, documents, photos }
    private struct Month: Identifiable {
        var id: String
        var photos: [Piece] = []
        var files: [Piece] = []
    }
    /// Ce qui fait reprendre la lecture : une autre discussion, ou le retour du réseau.
    private struct Reading: Hashable { var key: String?; var isOffline: Bool }

    @Environment(AppModel.self) private var app
    var box: Mailbox
    var covers = false
    @State private var kind = Kind.all
    @State private var text = ""
    @State private var showsAside = false
    @State private var showsInvitations = false
    @State private var preview: URL?

    private var topic: ThreadSummary? { app.filesTopic.flatMap { id in box.current?.threads.first { $0.id == id } } }

    var body: some View {
        let all = box.pieces.shown.filter { topic == nil || $0.thread == topic?.id }
        let photos = all.count { $0.file.isPicture }
        let mixed = photos > 0 && photos < all.count
        let months = months(all.filter { fits($0, mixed) })
        VStack(spacing: 0) {
            if topic != nil || mixed || all.count >= 8 || !text.isEmpty { controls(all, mixed).padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 4) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(months) { month in
                        Text(month.id).font(.pli(12, 600)).foregroundStyle(Theme.muted).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 7).accessibilityAddTraits(.isHeader)
                        if !month.photos.isEmpty { grid(month.photos).padding(.horizontal, 16).padding(.bottom, month.files.isEmpty ? 0 : 6) }
                        ForEach(month.files) { row($0).padding(.horizontal, 8) }
                    }
                    tail(isEmpty: months.isEmpty, hasAny: !all.isEmpty, isNarrowed: !text.isEmpty || mixed && kind != .all)
                    aside
                }.padding(.bottom, 20)
            }
        }
        .quickLookPreview($preview)
        .task(id: Reading(key: box.openKey, isOffline: box.isOffline)) { if !box.isOffline { await box.readPieces() } }
    }

    private func fits(_ piece: Piece, _ mixed: Bool) -> Bool {
        if mixed, kind != .all, piece.file.isPicture != (kind == .photos) { return false }
        let wanted = text.folded.split(separator: " ")
        guard !wanted.isEmpty else { return true }
        let words = "\(piece.file.title) \(subject(piece)) \(displayName(piece.from))".folded
        return wanted.allSatisfy(words.contains)
    }
    private func months(_ list: [Piece]) -> [Month] {
        list.reduce(into: []) { months, piece in
            let name = Dates.month(piece.date)
            if months.last?.id != name { months.append(Month(id: name)) }
            if piece.file.isPicture { months[months.count - 1].photos.append(piece) } else { months[months.count - 1].files.append(piece) }
        }
    }
    private func subject(_ piece: Piece) -> String { box.subject(of: piece.thread) }

    @ViewBuilder private func controls(_ all: [Piece], _ mixed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let topic {
                HStack(spacing: 8) {
                    Pill(subjectOf(topic), removes: true) { app.filesTopic = nil }
                    Spacer(minLength: 0)
                    if all.count > 1 { Button("Tout enregistrer") { Task { await Files.save(all.map(\.file), box) } }.buttonStyle(.pliWord).font(.pli(12, 600)).foregroundStyle(Theme.primary).fixedSize() }
                }
            }
            if all.count >= 8 || !text.isEmpty { SearchBar(text: $text, prompt: "Nom du fichier ou sujet") }
            if mixed { HStack(spacing: 4) { ForEach([("Tout", Kind.all), ("Documents", .documents), ("Photos", .photos)], id: \.1) { name, value in Pill(name, on: kind == value) { kind = value } } } }
        }
    }

    private func row(_ piece: Piece) -> some View {
        FileRow(box: box, file: piece.file, go: { go(piece) }) {
            HStack(spacing: 5) {
                // Le sujet choisi en haut n'a pas à se répéter sur chaque ligne.
                if topic == nil {
                    Circle().fill(box.hues[piece.thread].map(Theme.name) ?? Theme.muted).frame(width: 6, height: 6)
                }
                HStack(spacing: 0) {
                    Text([who(piece), topic == nil ? subject(piece) : formatSize(piece.file.size)].compactMap { $0 }.joined(separator: " · "))
                    Text(" · \(Dates.list(piece.date))").layoutPriority(1)
                }
            }
        }
    }
    /// Entre deux personnes, seul ce que j'ai envoyé se signale.
    private func who(_ piece: Piece) -> String? {
        box.mine.contains(piece.from.email) ? "Toi" : box.identity?.kind == .group ? firstName(piece.from) : nil
    }

    private func grid(_ pieces: [Piece], aside: Bool = false) -> some View {
        let side = (SideView.width - 32 - 8) / 3
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: 4), count: 3), alignment: .leading, spacing: 4) {
            ForEach(pieces) { piece in
                Picture(box: box, file: piece.file, side: side, aside: aside, go: { go(piece) }) {
                    Task { do { preview = try await box.open(piece.file) } catch { box.say(explain(error)) } }
                }.frame(width: side, height: side).clipShape(.rect(cornerRadius: 9, style: .continuous)).tip("\(piece.file.title)\n\(subject(piece)), \(Dates.full(piece.date))")
            }
        }
    }

    private func go(_ piece: Piece) {
        if covers { app.closePanel(remember: false) }
        app.go(to: piece.thread, message: piece.file.messageId)
    }

    /* --- Le bas de la liste --- */

    @ViewBuilder private func tail(isEmpty: Bool, hasAny: Bool, isNarrowed: Bool) -> some View {
        let list = box.pieces
        if let failure = list.failure, !list.isReading {
            if isEmpty { LoadError(message: failure) { read() }.frame(maxWidth: .infinity).padding(.top, 60) } else { note(failure, "Réessayer") { read() } }
        } else if box.isOffline {
            if isEmpty { EmptyState(title: hasAny ? "Rien à ce nom" : "Hors connexion", text: "Pli ne montre ici que ce que ce Mac a déjà reçu.", plain: true).frame(maxWidth: .infinity).padding(.top, 60) }
            else { note("Hors connexion : seulement ce que ce Mac a déjà reçu.") }
        } else if list.isReading || !list.isKnown {
            HStack(spacing: 8) { ProgressView().controlSize(.small); if !isEmpty { Text("Recherche des plus anciennes…").font(.pli(12)).foregroundStyle(Theme.muted) } }
                .frame(maxWidth: .infinity).padding(.top, isEmpty ? 90 : 18).accessibilityLabel("Recherche des pièces jointes")
        } else if list.hasMore, topic == nil {
            // Une recherche ou un tri ne lit pas des années de courrier sans qu'on le demande.
            if isNarrowed || list.barren >= 4 { note(isEmpty ? "Rien pour l’instant." : nil, "Chercher plus loin") { more() } }
            else { Color.clear.frame(height: 24).onAppear(perform: more) }
        } else if isEmpty {
            EmptyState(title: hasAny ? "Rien à ce nom" : "Aucune pièce jointe", text: hasAny ? "Essaie un autre mot, ou un autre type." : "Les fichiers et les photos que vous échangez se rangeront ici.", plain: true).frame(maxWidth: .infinity).padding(.top, 60)
        }
    }
    private func read() { Task { await box.readPieces() } }
    /// Sans attendre la vue : elle disparaît dès que la lecture commence.
    private func more() { Task { await box.readPieces(more: true) } }
    private func note(_ text: String?, _ action: String? = nil, _ run: @escaping () -> Void = {}) -> some View {
        VStack(spacing: 6) {
            if let text { Text(text).font(.pli(12)).foregroundStyle(Theme.muted).multilineTextAlignment(.center) }
            if let action { Button(action, action: run).buttonStyle(.pliWord).font(.pli(12.5, 600)).foregroundStyle(Theme.primary) }
        }.frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.top, 18)
    }

    /// Rien ne disparaît sans qu'on puisse aller le voir.
    @ViewBuilder private var aside: some View {
        // Le même logo, le même certificat reviennent à chaque message : une fois suffit. Deux invitations sont deux rendez-vous.
        var seen: Set<String> = []
        let hidden = box.pieces.aside.filter { topic == nil || $0.thread == topic?.id }, invitations = hidden.filter(\.file.isInvitation)
        let signed = hidden.filter { !$0.file.isInvitation && seen.insert($0.file.isPicture ? $0.mark : $0.file.title).inserted }
        let logos = signed.filter(\.file.isPicture), others = signed.filter { !$0.file.isPicture }
        if !hidden.isEmpty, text.isEmpty {
            Theme.border.frame(height: 1).padding(.horizontal, 16).padding(.top, 20)
            if !invitations.isEmpty {
                fold(plural(invitations.count, "invitation d’agenda masquée", "invitations d’agenda masquées"), $showsInvitations)
                if showsInvitations { ForEach(invitations) { row($0).padding(.horizontal, 8) } }
            }
            if !signed.isEmpty {
                fold(others.isEmpty ? plural(logos.count, "image de signature masquée", "images de signature masquées") : plural(signed.count, "élément de signature masqué", "éléments de signature masqués"), $showsAside)
                if showsAside {
                    if !logos.isEmpty {
                        grid(logos, aside: true).padding(.horizontal, 16)
                        Text("Clic droit sur une image pour la remettre avec les autres.").font(.pli(11.5)).foregroundStyle(Theme.muted).padding(.horizontal, 16).padding(.top, 8)
                    }
                    ForEach(others) { row($0).padding(.horizontal, 8) }
                }
            }
        }
    }
    private func fold(_ title: String, _ isOpen: Binding<Bool>) -> some View {
        Button { isOpen.wrappedValue.toggle() } label: {
            HStack(spacing: 6) {
                Text(title)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .bold)).rotationEffect(.degrees(isOpen.wrappedValue ? 180 : 0))
            }.font(.pli(12, 550)).foregroundStyle(Theme.muted).padding(.horizontal, 16).frame(height: 38).contentShape(.rect)
        }.buttonStyle(.pliTouch(8, spread: -8)).accessibilityValue(isOpen.wrappedValue ? "ouvert" : "replié")
    }
}
