import PliKit
import QuickLookThumbnailing
import SwiftUI

/// Une carte de l'accueil. Quand elle change de hauteur, tout ce qu'elle contient la suit d'un bloc.
struct HomeCard<Content: View>: View {
    /// Occupe toute la hauteur de sa rangée.
    var fills = false
    @ViewBuilder var content: Content
    @Environment(\.endsColumn) private var ends
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 2) { content }.padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 10)
            .frame(maxWidth: .infinity, maxHeight: fills || ends ? .infinity : nil, alignment: .topLeading)
            .background(Theme.background, in: shape).clipShape(shape).overlay { shape.strokeBorder(Theme.border) }
            .geometryGroup()
    }
}

extension EnvironmentValues {
    /// La dernière carte d'une colonne descend jusqu'au bas de la colonne voisine.
    @Entry var endsColumn = false
}

/// Le titre d'une carte, et ce qu'on peut faire de tout ce qu'elle contient.
struct HomeTitle<Trailing: View>: View {
    var text: String
    var count = 0
    /// Il y en a d'autres, pas encore comptées.
    var more = false
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.pli(14, 700)).lineLimit(1).accessibilityAddTraits(.isHeader)
            if count > 1 { Text("\(count)\(more ? "+" : "")").font(.pli(12, 600)).monospacedDigit().foregroundStyle(Theme.muted) }
            Spacer(minLength: 8)
            trailing
        }.frame(height: 26).padding(.horizontal, 10).padding(.bottom, 4)
    }
}
extension HomeTitle where Trailing == EmptyView {
    init(text: String, count: Int = 0, more: Bool = false) { self.init(text: text, count: count, more: more) { EmptyView() } }
}

/* --- Inbox --- */

/// Ce qu'il y a dans Inbox : combien, en combien de temps, et surtout de qui.
struct InboxCard: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var width: CGFloat
    /// Celui dont le message est déjà montré à côté : l'aperçu commence par quelqu'un d'autre.
    var aside: String?
    /// Dans une colonne, elle garde sa hauteur : c'est la semaine qui s'étire.
    var fills = true
    /// Sa hauteur, à peu près, quand il reste à trier.
    static let tall: CGFloat = 283
    @State private var over: String?

    private var isClear: Bool { box.toSort.count == 0 && box.toSort.isReady && !box.toSort.more }

    var body: some View {
        HomeCard(fills: fills) {
            HomeTitle(text: "Inbox") { if !isClear || !box.shown.isEmpty { Button("Tout voir") { box.setView(Folder.inbox.rawValue) }.buttonStyle(.pliQuiet).fixedSize().padding(.trailing, -10) } }
            Group { if isClear { clear } else { pile } }.frame(maxHeight: fills ? .infinity : nil)
        }
    }

    private var clear: some View {
        HStack(spacing: 20) {
            ClosingEnvelope.closed.frame(width: 104, height: 84).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(kept > 0 ? "Tout est trié" : "Inbox à zéro").font(.pliDisplay(24)).tracking(-0.5)
                Text(done).font(.pli(13.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.horizontal, 14).padding(.top, 18).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: .leading)
    }
    /// Laissées exprès dans Inbox aujourd'hui : vues, mais Inbox n'est pas vide pour autant.
    private var kept: Int { box.shown.count }
    private var done: String {
        let treated = box.preferences.keepsRecords ? box.journal.days(box.clock()).first { Calendar.current.isDate($0.date, inSameDayAs: box.clock()) }?.treated ?? 0 : 0
        let today = treated > 1 ? "\(treated) discussions réglées aujourd’hui. " : ""
        if kept > 0 { return today + (kept == 1 ? "Tu as gardé une discussion dans Inbox." : "Tu as gardé \(kept) discussions dans Inbox.") }
        return today + (treated > 1 ? "Tout est trié." : "Tout est trié. La suite viendra d’elle-même.")
    }

    private var pile: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if box.toSort.isReady || box.toSort.count > 0 {
                    Text("\(box.toSort.count)\(box.toSort.more ? "+" : "")").font(.pliDisplay(46)).tracking(-1.6).monospacedDigit().contentTransition(.numericText()).fixedSize()
                } else { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.fill).frame(width: 52, height: 44) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(box.toSort.count == 1 ? "discussion à trier" : "discussions à trier").font(.pli(14.5, 650))
                    if let detail { Text(detail).font(.pli(12.5)).foregroundStyle(Theme.muted) }
                }.lineLimit(1)
                Spacer(minLength: 8)
                // Barre latérale à l'écran, le tri y est déjà.
                if !app.hasSidebar { SortCall(box: box, isRow: false).fixedSize() }
            }.frame(height: 50).padding(.horizontal, 10).accessibilityElement(children: .contain)
            faces
            preview
        }.padding(.top, 2).padding(.bottom, 4)
    }
    private var detail: String? {
        // Sans barre latérale, le bouton du tri est à côté et dit déjà le temps.
        let unread = box.shown.count { $0.unread > 0 }
        let parts = [unread == 0 || box.toSort.more ? nil : plural(unread, "non lue", "non lues"), app.hasSidebar ? box.sortingTime.map { "environ \($0) à ton rythme" } : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// Autant de visages que la carte en tient, puis ce qui reste.
    private var faces: some View {
        // Un peu serrés, tous les visages tiennent : mieux qu'un « +2 » pour deux personnes.
        let rows = box.shown, even = (width - 16) / CGFloat(max(1, rows.count))
        let side = (61..<HomeFace.width).contains(even) ? even.rounded(.down) : HomeFace.width
        let room = max(1, Int((width - 16) / side))
        let shown = rows.count > room ? Array(rows.prefix(room - 1)) : rows
        return HStack(alignment: .top, spacing: 0) {
            if rows.isEmpty, !box.toSort.isReady {
                ForEach(0..<min(5, room), id: \.self) { _ in Circle().fill(Theme.fill).frame(width: 46, height: 46).frame(width: side, height: HomeFace.height, alignment: .top).padding(.top, 6) }
            }
            ForEach(shown) { row in HomeFace(row: row, side: side, isShown: row.key == peeked?.key) { over = $0 ? row.key : over } open: { box.open(row.key) } }
            if rows.count > shown.count {
                let left = max(box.toSort.count, rows.count) - shown.count
                HomeFace.More(count: left, isMore: box.toSort.more) { box.setView(Folder.inbox.rawValue) }
            }
        }.frame(height: HomeFace.height, alignment: .top)
    }
}

extension InboxCard {
    /// Le visage survolé, puis il reste. Au départ, le premier message non lu.
    private var peeked: Conversation? {
        let rows = box.shown
        return rows.first { $0.key == over } ?? rows.first { $0.unread > 0 && $0.key != aside } ?? rows.first { $0.key != aside } ?? rows.first
    }
    /// Ce que dit la personne montrée du doigt. Toujours la même hauteur : rien ne bouge quand on passe de l'un à l'autre.
    @ViewBuilder private var preview: some View {
        if let row = peeked {
            let mine = box.mine.wrote(row.last), text = Excerpt.after(row.subject, in: row.last.snippet)
            Button { box.open(row.key) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.title).font(.pli(13, 650)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(Dates.list(row.last.date, now: box.clock())).font(.pli(12)).monospacedDigit().foregroundStyle(Theme.muted).fixedSize()
                    }
                    let said = Text((mine ? "Toi : " : row.kind == .group ? "\(firstName(row.last.from)) : " : "") + (text.isEmpty ? row.subject : text)).foregroundStyle(Theme.foreground.opacity(0.82))
                    // Un message d'une ligne laisse la place de dire son sujet.
                    ViewThatFits(in: .horizontal) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(row.subject.isEmpty || text.isEmpty ? " " : row.subject).foregroundStyle(Theme.muted).lineLimit(1).frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                            said.lineLimit(1)
                        }
                        said.lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                    }.font(.pli(13)).frame(maxWidth: .infinity, alignment: .topLeading)
                }.padding(.horizontal, 13).padding(.vertical, 9).background(Theme.fill, in: .rect(cornerRadius: 14, style: .continuous)).contentShape(.rect(cornerRadius: 14))
            }.buttonStyle(.pliTouch(14)).padding(.horizontal, 8).tip("Ouvrir la discussion").accessibilityLabel("Ouvrir \(row.title)").accessibilityValue(text)
        }
    }
}

/// Quelqu'un qui attend dans Inbox. Un clic ouvre la discussion.
private struct HomeFace: View {
    static let width: CGFloat = 70, height: CGFloat = 78
    var row: Conversation
    var side = HomeFace.width
    /// Plus petit et sans pastille, pour ce qui n'attend rien.
    var isQuiet = false
    /// Son message est affiché dessous.
    var isShown = false
    var point: (Bool) -> Void = { _ in }
    var open: () -> Void
    @State private var over = false

    private var name: String { row.kind == .person && !row.isService ? row.people.first.map(firstName) ?? row.title : row.title }

    var body: some View {
        Button(action: open) {
            VStack(spacing: 5) {
                Avatar(kind: row.kind, people: row.people, isService: row.isService, size: isQuiet ? 36 : 46, ring: over || isShown ? Theme.fill : Theme.background)
                    .overlay(alignment: .topTrailing) {
                        if row.unread > 0, !isQuiet { Circle().fill(Theme.signal).overlay { Circle().strokeBorder(Theme.signalEdge) }.frame(width: 13, height: 13).overlay { Circle().stroke(over || isShown ? Theme.fill : Theme.background, lineWidth: 2.5).padding(-1.2) }
                            // Un groupe laisse ce coin vide : elle se pose sur sa seconde pastille.
                            .offset(x: 1, y: row.kind == .group && row.people.count > 1 ? 12 : -1) }
                    }
                Text(name).font(.pli(12, row.unread > 0 && !isQuiet ? 650 : 500)).lineLimit(isQuiet ? 2 : 1).multilineTextAlignment(.center).foregroundStyle(row.unread > 0 && !isQuiet ? Theme.foreground : Theme.muted)
            }.padding(.top, 6).padding(.horizontal, 3).frame(width: side, height: Self.height + (isQuiet ? 4 : 0), alignment: .top)
                .background(over || isShown ? Theme.fill : .clear, in: .rect(cornerRadius: 12, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 12)).pointed { over = $0; point($0) }
        .tip("\(row.title)\n\(row.subject)").accessibilityLabel("\(row.title), \(row.unread > 0 ? "non lu, " : "")\(row.subject)")
    }

    struct More: View {
        var count: Int, isMore: Bool
        var open: () -> Void
        @State private var over = false
        var body: some View {
            Button(action: open) {
                VStack(spacing: 5) {
                    Circle().fill(over ? Theme.accent : Theme.fill).frame(width: 46, height: 46).overlay { Text("+\(count)").font(.pli(13.5, 700)).monospacedDigit() }
                    Text(isMore ? "et plus" : count > 1 ? "autres" : "autre").font(.pli(12, 500)).foregroundStyle(Theme.muted)
                }.padding(.top, 6).frame(width: HomeFace.width, height: HomeFace.height, alignment: .top).contentShape(.rect)
            }.buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 12)).pointed { over = $0 }.tip("Voir tout Inbox").accessibilityLabel("Voir les \(count) autres dans Inbox")
        }
    }
}

/* --- Ma semaine --- */

/// Mes réponses et mes tris, jour par jour. Comparés à moi seul, et seulement quand c'est mieux.
struct WeekCard: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @State private var over = false
    /// Le jour sous la souris : ses nombres remplacent ceux de la semaine.
    @State private var pointed: Date?
    /// Sa hauteur, à peu près.
    static let tall: CGFloat = 217

    var body: some View {
        let now = box.clock(), week = box.journal.week(now), days = box.journal.days(now), day = days.first { $0.date == pointed && $0.date <= now }
        Button { app.showRecords() } label: {
            HomeCard(fills: true) {
                HomeTitle(text: day.map { Calendar.current.isDate($0.date, inSameDayAs: now) ? "Aujourd’hui" : Dates.weekdayName($0.date).capitalized } ?? "Ta semaine") { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(over ? Theme.foreground : Theme.muted) }
                if week.isEmpty {
                    Text(box.journal.isEmpty ? "Tes réponses et tes tris se compteront ici." : "Une nouvelle semaine commence.").font(.pli(13)).foregroundStyle(Theme.muted).padding(.horizontal, 10).frame(height: 26)
                } else {
                    HStack(spacing: 18) {
                        let (replies, treated) = (day?.replies ?? week.replies, day?.treated ?? week.treated)
                        count(replies, replies > 1 ? "réponses" : "réponse", Self.answered)
                        count(treated, treated > 1 ? "réglées" : "réglée", Self.sorted)
                    }.padding(.horizontal, 10).frame(height: 26)
                }
                bars(days, now).padding(.top, 10)
                progress(now)
            }
            .overlay { if over { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.foreground.opacity(0.025)).allowsHitTesting(false) } }
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 18, style: .continuous)).pointed { over = $0 }.tip("Voir tes records")
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel("Ta semaine : \(plural(week.replies, "réponse")), \(plural(week.treated, "discussion réglée", "discussions réglées"))")
        .accessibilityValue(days.filter { $0.replies + $0.treated > 0 }.map(Self.spoken).joined(separator: ". ")).accessibilityHint("Voir tes records")
    }

    private static var answered: Color { Theme.primary }
    /// Assez clair pour se distinguer des réponses, assez foncé pour se voir sur la carte.
    private static var sorted: Color { Theme.primary.opacity(0.56) }
    private static func spoken(_ day: Journal.Day) -> String {
        "\(Dates.weekdayName(day.date).capitalized) : \(plural(day.replies, "réponse")), \(plural(day.treated, "discussion réglée", "discussions réglées"))"
    }

    /// Le nombre sert de légende : son carré a la couleur des barres.
    @ViewBuilder private func progress(_ now: Date) -> some View {
        if let gain = box.journal.gain(now) {
            Text(gain.text).font(.pli(12.5, 600)).foregroundStyle(Theme.primary).lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal, 10).padding(.top, 9).padding(.bottom, 3)
        }
    }
    private func count(_ value: Int, _ name: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color).frame(width: 10, height: 10)
            Text("\(value)").font(.pli(17, 750)).monospacedDigit().contentTransition(.numericText())
            Text(name).font(.pli(13)).foregroundStyle(Theme.muted)
        }.fixedSize()
    }

    /// Les barres prennent la hauteur que la carte leur laisse.
    private func bars(_ days: [Journal.Day], _ now: Date) -> some View {
        // Une petite semaine ne touche pas le plafond.
        let most = max(8, days.map { max($0.replies, $0.treated) }.max() ?? 0)
        return GeometryReader { area in
            let tall = max(20, area.size.height - 34)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(days) { day in
                    let isToday = Calendar.current.isDate(day.date, inSameDayAs: now), isPointed = pointed == day.date && day.date <= now
                    VStack(spacing: 5) {
                        HStack(alignment: .bottom, spacing: 3) { bar(day.replies, most, tall, Self.answered); bar(day.treated, most, tall, Self.sorted) }.frame(height: tall, alignment: .bottom)
                        Text(Dates.weekdayName(day.date).prefix(1).uppercased()).font(.pli(11.5, isToday ? 750 : 500)).foregroundStyle(isToday || isPointed ? Theme.foreground : Theme.muted).frame(height: 15)
                    }
                    .padding(.top, 8).padding(.bottom, 6).frame(maxWidth: .infinity)
                    .background { if isPointed { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.fill).padding(.horizontal, 2) } }
                    .contentShape(.rect).pointed { pointed = $0 ? day.date : pointed == day.date ? nil : pointed }
                }
            }
        }.frame(minHeight: 96, maxHeight: 270).padding(.horizontal, 4)
    }
    private func bar(_ value: Int, _ most: Int, _ tall: CGFloat, _ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(value > 0 ? color : Theme.accent)
            .frame(width: 12, height: value > 0 ? max(6, tall * CGFloat(value) / CGFloat(most)) : 4)
    }
}

/* --- Les fichiers --- */

/// Les derniers fichiers reçus, sur une ligne. L'image en montre l'aperçu, son nom mène au message.
struct FilesCard: View {
    var box: Mailbox
    var width: CGFloat
    private static let least: CGFloat = 136, most: CGFloat = 210, gap: CGFloat = 12

    var body: some View {
        // Peu de fichiers s'élargissent pour tenir la ligne, sans devenir des affiches.
        let room = width - 36, count = min(box.homeFiles.count, max(2, Int((room + Self.gap) / (Self.least + Self.gap))))
        let side = min(Self.most, ((room - Self.gap * CGFloat(count - 1)) / CGFloat(max(1, count))).rounded(.down))
        HomeCard {
            HomeTitle(text: "Reçus récemment")
            HStack(alignment: .top, spacing: Self.gap) {
                ForEach(box.homeFiles.prefix(count)) { FileTile(box: box, piece: $0, side: side).frame(width: side) }
            }.padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 6)
        }
    }
}

private struct FileTile: View {
    var box: Mailbox
    var piece: Piece
    var side: CGFloat
    @State private var preview: URL?
    @State private var busy = false
    @State private var over = false
    /// Au-delà, on ne la télécharge pas sans qu'on l'ait demandé.
    private static let most = 5_000_000

    /// Une image d'un inconnu ne s'ouvre pas toute seule.
    private var isPicture: Bool { piece.file.isPicture && piece.file.size < Self.most && box.knows(piece.from.email) }

    /// Un document de quelqu'un que je connais montre sa première page.
    private var hasPage: Bool { FirstPage.reads(piece.file) && piece.file.size < Self.most && box.knows(piece.from.email) && !box.sparesData }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 7) {
            Group {
                if isPicture { Picture(box: box, file: piece.file, side: side, go: go, open: show) }
                else {
                    Button(action: show) {
                        (over ? Theme.accent : Theme.fill).overlay {
                            if hasPage { FirstPage(box: box, file: piece.file, side: side, over: over) } else { FileBadge(name: piece.file.title, mime: piece.file.mime, size: 44) }
                        }.overlay { if busy { ProgressView().controlSize(.small).padding(8).background(Theme.background, in: .circle) } }.contentShape(.rect)
                    }
                    .buttonStyle(.plain).points(at: piece.file, $over, show: show).tip("\(piece.file.title)\nAperçu (Espace)").accessibilityLabel("Aperçu de \(piece.file.title)")
                    .onDrag { Files.provider(piece.file, box) }.contextMenu { EntryList(groups: Files.entries(piece.file, box, go: go)) }
                }
            }.frame(height: min(124, max(100, side * 0.62))).clipShape(shape).overlay { shape.strokeBorder(Theme.border) }.contentShape(.focusEffect, shape)
            Button(action: go) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(piece.file.title).font(.pli(12.5, 600)).truncationMode(.middle)
                    Text("\(firstName(piece.from)), \(Dates.list(piece.date, now: box.clock()))").font(.pli(12)).foregroundStyle(Theme.muted)
                }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.pliTouch(7, spread: 5)).tip("Aller au message").accessibilityLabel("\(piece.file.title), de \(displayName(piece.from)). Aller au message")
        }.quickLookPreview($preview)
    }

    private func go() { box.open(piece) }
    private func show() {
        guard !busy else { return }
        busy = true
        Task { do { preview = try await box.open(piece.file) } catch { box.say(explain(error)) }; busy = false }
    }
}

/// Le haut de la première page d'un document. C'est macOS qui le dessine, dans un programme à part : Pli ne lit jamais le document lui-même.
private struct FirstPage: View {
    var box: Mailbox
    var file: Attachment
    var side: CGFloat
    var over: Bool
    @State private var page: CGImage?
    @Environment(\.colorScheme) private var scheme

    private static let kinds: Set<String> = ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "rtf", "txt", "csv"]
    static func reads(_ file: Attachment) -> Bool { kinds.contains((file.name as NSString).pathExtension.lowercased()) }
    private final class Kept { let image: CGImage; init(_ image: CGImage) { self.image = image } }
    /// Revenir à l'accueil ne les redessine pas.
    private static let known: NSCache<NSString, Kept> = { let cache = NSCache<NSString, Kept>(); cache.countLimit = 40; return cache }()

    var body: some View {
        ZStack {
            if let page {
                Color.white.overlay(alignment: .top) { Image(decorative: page, scale: 2).resizable().scaledToFill() }.clipped()
                    // En sombre, une page blanche éblouirait à côté du reste.
                    .overlay { Color.black.opacity((scheme == .dark ? 0.14 : 0) + (over ? 0.06 : 0)) }
                    .overlay(alignment: .bottomLeading) { FileBadge(name: file.title, mime: file.mime, size: 28).padding(7) }.transition(.opacity)
            } else { FileBadge(name: file.title, mime: file.mime, size: 44) }
        }
        .animation(.easeOut(duration: 0.18), value: page == nil)
        .task(id: file.stableKey) {
            if let kept = Self.known.object(forKey: file.stableKey as NSString) { page = kept.image; return }
            // Illisible, protégé ou pas encore arrivé : son étiquette suffit.
            guard let url = try? await box.open(file), !Task.isCancelled else { return }
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 220, height: 311), scale: 2, representationTypes: .thumbnail)
            guard let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage else { return }
            Self.known.setObject(Kept(image), forKey: file.stableKey as NSString)
            page = image
        }
    }
}

/* --- Le ménage --- */

/// Ce qui encombre Inbox sans rien demander, à écarter d'un coup.
struct MessCard: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var width: CGFloat

    var body: some View {
        let topics = box.clutter.topics, rows = box.clutter.rows
        HomeCard {
            if topics > 0 {
                HomeTitle(text: "Newsletters et notifications", count: topics, more: box.clutter.more)
                HStack(spacing: 0) {
                    ForEach(rows.prefix(max(1, Int((width - 166) / HomeFace.width)))) { row in HomeFace(row: row, isQuiet: true) { box.open(row.key) } }
                    Spacer(minLength: 8)
                    Button("Faire le ménage") { app.clean(.clutter) }.buttonStyle(.pli).fixedSize().padding(.trailing, 10).tip("Les archiver d’un coup, ou s’en désabonner")
                }.frame(maxHeight: .infinity)
            }
            if box.isBehind { Button("Repartir à neuf…") { app.clean(.fresh) }.buttonStyle(.pliQuiet).fixedSize().tip("Archiver d’un coup ce qui dort dans Inbox") }
        }
    }
}
