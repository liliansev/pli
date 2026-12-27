import PliKit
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

    private var isClear: Bool { box.toSort.count == 0 && box.toSort.isReady && !box.toSort.more }

    var body: some View {
        HomeCard(fills: true) {
            HomeTitle(text: "Inbox") { if !isClear || !box.shown.isEmpty { Button("Tout voir") { box.setView(Folder.inbox.rawValue) }.buttonStyle(.pliQuiet).fixedSize().padding(.trailing, -10) } }
            Group { if isClear { clear } else { pile } }.frame(maxHeight: .infinity)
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
            ForEach(shown) { row in HomeFace(row: row, side: side) { box.open(row.key) } }
            if rows.count > shown.count {
                let left = max(box.toSort.count, rows.count) - shown.count
                HomeFace.More(count: left, isMore: box.toSort.more) { box.setView(Folder.inbox.rawValue) }
            }
        }.frame(height: HomeFace.height, alignment: .top)
    }
}

/// Quelqu'un qui attend dans Inbox. Un clic ouvre la discussion.
private struct HomeFace: View {
    static let width: CGFloat = 70, height: CGFloat = 78
    var row: Conversation
    var side = HomeFace.width
    var open: () -> Void
    @State private var over = false

    private var name: String { row.kind == .person && !row.isService ? row.people.first.map(firstName) ?? row.title : row.title }

    var body: some View {
        Button(action: open) {
            VStack(spacing: 5) {
                Avatar(kind: row.kind, people: row.people, isService: row.isService, size: 46, ring: over ? Theme.fill : Theme.background)
                    .overlay(alignment: .topTrailing) {
                        if row.unread > 0 { Circle().fill(Theme.signal).overlay { Circle().strokeBorder(Theme.signalEdge) }.frame(width: 13, height: 13).overlay { Circle().stroke(over ? Theme.fill : Theme.background, lineWidth: 2.5).padding(-1.2) }
                            // Un groupe laisse ce coin vide : elle se pose sur sa seconde pastille.
                            .offset(x: 1, y: row.kind == .group && row.people.count > 1 ? 12 : -1) }
                    }
                Text(name).font(.pli(12, row.unread > 0 ? 650 : 500)).lineLimit(1).foregroundStyle(row.unread > 0 ? Theme.foreground : Theme.muted)
            }.padding(.top, 6).padding(.horizontal, 3).frame(width: side, height: Self.height, alignment: .top)
                .background(over ? Theme.fill : .clear, in: .rect(cornerRadius: 12, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 12)).onHover { over = $0 }
        .help("\(row.title)\n\(row.subject)").accessibilityLabel("\(row.title), \(row.unread > 0 ? "non lu, " : "")\(row.subject)")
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
            }.buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 12)).onHover { over = $0 }.help("Voir tout Inbox").accessibilityLabel("Voir les \(count) autres dans Inbox")
        }
    }
}

/* --- Ma semaine --- */

/// Mes réponses et mes tris, jour par jour. Comparés à moi seul, et seulement quand c'est mieux.
struct WeekCard: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @State private var over = false
    private static let tall: CGFloat = 62

    var body: some View {
        let now = box.clock(), week = box.journal.week(now), days = box.journal.days(now)
        Button { app.showRecords() } label: {
            HomeCard(fills: true) {
                HomeTitle(text: "Ta semaine") { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(over ? Theme.foreground : Theme.muted) }
                if week.isEmpty {
                    Text(box.journal.isEmpty ? "Tes réponses et tes tris se compteront ici." : "Une nouvelle semaine commence.").font(.pli(13)).foregroundStyle(Theme.muted).padding(.horizontal, 10).frame(height: 26)
                } else {
                    HStack(spacing: 18) {
                        count(week.replies, week.replies > 1 ? "réponses" : "réponse", Self.answered)
                        count(week.treated, week.treated > 1 ? "réglées" : "réglée", Self.sorted)
                    }.padding(.horizontal, 10).frame(height: 26)
                }
                Spacer(minLength: 12)
                bars(days, now)
                if let gain = box.journal.gain(now) {
                    Label(gain.text, systemImage: "arrow.up.right").font(.pli(12.5, 600)).foregroundStyle(Theme.primary).lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal, 10).padding(.top, 9).padding(.bottom, 3)
                }
            }
            .overlay { if over { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.foreground.opacity(0.025)).allowsHitTesting(false) } }
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 18, style: .continuous)).onHover { over = $0 }.help("Voir tes records")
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
    private func count(_ value: Int, _ name: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color).frame(width: 10, height: 10)
            Text("\(value)").font(.pli(17, 750)).monospacedDigit()
            Text(name).font(.pli(13)).foregroundStyle(Theme.muted)
        }.fixedSize()
    }

    private func bars(_ days: [Journal.Day], _ now: Date) -> some View {
        // Une petite semaine ne touche pas le plafond.
        let most = max(8, days.map { max($0.replies, $0.treated) }.max() ?? 0)
        return HStack(alignment: .bottom, spacing: 0) {
            ForEach(days) { day in
                let isToday = Calendar.current.isDate(day.date, inSameDayAs: now)
                VStack(spacing: 6) {
                    HStack(alignment: .bottom, spacing: 3) { bar(day.replies, most, Self.answered); bar(day.treated, most, Self.sorted) }.frame(height: Self.tall, alignment: .bottom)
                    Text(Dates.weekdayName(day.date).prefix(1).uppercased()).font(.pli(11.5, isToday ? 750 : 500)).foregroundStyle(isToday ? Theme.foreground : Theme.muted)
                }.frame(maxWidth: .infinity).contentShape(.rect).help(Self.spoken(day))
            }
        }.padding(.horizontal, 4)
    }
    private func bar(_ value: Int, _ most: Int, _ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(value > 0 ? color : Theme.fill)
            .frame(width: 11, height: value > 0 ? max(6, Self.tall * CGFloat(value) / CGFloat(most)) : 4)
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

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 7) {
            Group {
                if isPicture { Picture(box: box, file: piece.file, side: side, go: go, open: show) }
                else {
                    Button(action: show) {
                        (over ? Theme.accent : Theme.fill).overlay { if busy { ProgressView().controlSize(.small) } else { FileBadge(name: piece.file.title, mime: piece.file.mime, size: 44) } }.contentShape(.rect)
                    }
                    .buttonStyle(.plain).onHover { over = $0; Files.point(piece.file.stableKey, $0, show) }.help("\(piece.file.title)\nAperçu (Espace)").accessibilityLabel("Aperçu de \(piece.file.title)")
                    .onDrag { Files.provider(piece.file, box) }.contextMenu { EntryList(groups: Files.entries(piece.file, box, go: go)) }
                }
            }.frame(height: min(124, max(100, side * 0.62))).clipShape(shape).overlay { shape.strokeBorder(Theme.border) }.contentShape(.focusEffect, shape)
            Button(action: go) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(piece.file.title).font(.pli(12.5, 600)).truncationMode(.middle)
                    Text("\(firstName(piece.from)), \(Dates.list(piece.date, now: box.clock()))").font(.pli(12)).foregroundStyle(Theme.muted)
                }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 6)).help("Aller au message").accessibilityLabel("\(piece.file.title), de \(displayName(piece.from)). Aller au message")
        }.quickLookPreview($preview)
    }

    private func go() { box.open(piece) }
    private func show() {
        guard !busy else { return }
        busy = true
        Task { do { preview = try await box.open(piece.file) } catch { box.say(explain(error)) }; busy = false }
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
                HStack(spacing: 6) {
                    ForEach(rows.prefix(max(1, Int((width - 190) / 36)))) { Avatar(kind: $0.kind, people: $0.people, isService: $0.isService, size: 30) }
                    Spacer(minLength: 8)
                    Button("Faire le ménage") { app.clean(.clutter) }.buttonStyle(.pli).fixedSize().help("Les archiver d’un coup, ou s’en désabonner")
                }.padding(.horizontal, 10).padding(.bottom, 4)
            }
            if box.isBehind { Button("Repartir à neuf…") { app.clean(.fresh) }.buttonStyle(.pliQuiet).fixedSize().help("Archiver d’un coup ce qui dort dans Inbox") }
        }
    }
}
