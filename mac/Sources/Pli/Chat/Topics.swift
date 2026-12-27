import PliKit
import SwiftUI

/// L'étiquette du seul sujet d'une discussion : à la taille de son titre, sur le même axe que les jours. Rien à séparer, donc rien autour.
struct TopicTag: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var thread: ThreadSummary
    var onReply: (() -> Void)?
    @State private var over = false

    static let height: CGFloat = 30

    var body: some View {
        let hue = box.hues[thread.id] ?? 265
        let others = box.others(in: thread)
        let shown = thread.messages.count { isShown($0, in: box.isElsewhere ? box.view : "ALL") }
        Hug(limit: 400) {
            Menu { EntryList(groups: Self.entries(app, box, thread, onReply)) } label: {
                HStack(spacing: 7) {
                    // Au survol, l'icône annonce les actions sans que l'étiquette change de taille.
                    Image(systemName: over ? "ellipsis" : "envelope.fill").font(.system(size: 11.5, weight: .semibold)).frame(width: 15)
                    Text(subjectOf(thread)).font(.pli(13.5, 700)).layoutPriority(1)
                    if !others.isEmpty { Text("avec \(others.map(firstName).joined(separator: ", "))").font(.pli(12, 500)).opacity(0.85) }
                }
                .lineLimit(1).foregroundStyle(Theme.onBand(hue)).padding(.leading, 10).padding(.trailing, 13)
                .frame(height: Self.height)
                .background(Theme.band(hue), in: .rect(cornerRadius: 12, style: .continuous)).contentShape(.rect(cornerRadius: 12, style: .continuous))
                // Un seul arrêt pour VoiceOver : sinon chaque morceau du titre redit tout.
                .accessibilityElement(children: .combine)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        }
        .bubbleShadow().onHover { over = $0 }
        .help("\(subjectOf(thread))\n\(plural(shown, "message"))")
        .accessibilityLabel("Sujet : \(subjectOf(thread)), \(plural(shown, "message"))").accessibilityAddTraits(.isHeader)
    }

    static func entries(_ app: AppModel, _ box: Mailbox, _ thread: ThreadSummary, _ reply: (() -> Void)? = nil) -> [[Entry]] {
        if box.isElsewhere { return [[box.view == "SPAM" ? Entry("Pas un spam", "checkmark.shield") { box.notSpam([thread]) } : Entry("Restaurer", "arrow.uturn.backward") { box.untrash([thread]) }]] }
        let inbox = thread.messages.contains { $0.has("INBOX") }
        let files = box.pieces.shown.contains { $0.thread == thread.id } ? [Entry("Pièces jointes du sujet", "paperclip") { app.show(.files, topic: thread.id) }] : []
        return [
            (reply.map { run in [Entry("Écrire dans ce sujet", "arrowshape.turn.up.left") { run() }] } ?? []) + files + [
                Entry("Libellés du sujet…", "tag") { app.labelling = LabelRequest(threads: [thread]) },
                inbox ? Entry("Archiver ce sujet", "archivebox") { box.archive([thread]) } : Entry("Remettre dans Inbox", "tray.and.arrow.down") { box.unarchive([thread]) },
            ],
            [Entry("Mettre ce sujet à la corbeille", "trash", destructive: true) { box.trash([thread]) }],
        ]
    }
}

/// Un contenu à sa propre largeur, coupé au-delà d'une limite.
private struct Hug: Layout {
    var limit: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[0].sizeThatFits(ProposedViewSize(width: min(proposal.width ?? limit, limit), height: proposal.height))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// L'étiquette à sa place dans la discussion. Quand elle flotte en haut, elle n'est plus ici.
struct PlacedTopic: View {
    var box: Mailbox
    var item: TimelineItem
    var scroll: ChatScroll
    var onReply: (() -> Void)?
    var body: some View {
        TopicTag(box: box, thread: item.thread, onReply: onReply)
            .background(ScrollMark(scroll: scroll, id: item.id, role: .band))
            .opacity(scroll.floating == item.id ? 0 : 1).accessibilityHidden(scroll.floating == item.id)
    }
}

/// Le titre d'un cadre : quand la discussion a plusieurs sujets, chacun a le sien, à sa couleur, avec ses messages dedans.
struct TopicBand: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var thread: ThreadSummary
    /// On revient à ce sujet après un autre : un rappel suffit.
    var resumes = false
    /// L'arrondi du bas, quand il n'y a plus rien du cadre dessous.
    var foot: CGFloat = 0
    var onReply: (() -> Void)?
    @State private var over = false
    @State private var overClip = false

    static func height(resumes: Bool) -> CGFloat { resumes ? 28 : 38 }

    var body: some View {
        let hue = box.hues[thread.id] ?? 265
        let others = box.others(in: thread)
        let shown = thread.messages.count { isShown($0, in: box.isElsewhere ? box.view : "ALL") }
        let files = resumes ? 0 : box.pieces.shown.count { $0.thread == thread.id }
        HStack(spacing: 0) {
            menu(hue, others, shown, hasFiles: files > 0)
            if files > 0 { clip(files, hue) }
        }
        .frame(maxWidth: .infinity).frame(height: Self.height(resumes: resumes))
        .background(Theme.band(hue), in: .rect(topLeadingRadius: Chapter.radius, bottomLeadingRadius: foot, bottomTrailingRadius: foot, topTrailingRadius: Chapter.radius, style: .continuous))
    }

    /// Les fichiers de ce sujet, et eux seuls, dans le volet.
    private func clip(_ count: Int, _ hue: Double) -> some View {
        Button { app.show(.files, topic: thread.id) } label: {
            HStack(spacing: 3) { Image(systemName: "paperclip").font(.system(size: 11, weight: .semibold)); Text("\(count)").font(.pli(12, 650)).monospacedDigit() }
                .foregroundStyle(Theme.onBand(hue)).padding(.horizontal, 8).frame(height: 24)
                .background(Theme.onBand(hue).opacity(overClip ? 0.2 : 0.1), in: .rect(cornerRadius: 7, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { overClip = $0 }.padding(.trailing, 8)
        .help("Voir les pièces jointes de ce sujet").accessibilityLabel("\(plural(count, "pièce jointe", "pièces jointes")) dans ce sujet")
    }

    private func menu(_ hue: Double, _ others: [Address], _ shown: Int, hasFiles: Bool) -> some View {
        Menu { EntryList(groups: TopicTag.entries(app, box, thread, onReply)) } label: {
            HStack(spacing: 9) {
                Image(systemName: resumes ? "arrow.turn.down.right" : "envelope.fill").font(.system(size: resumes ? 10.5 : 12, weight: .semibold)).frame(width: 16)
                Text(subjectOf(thread)).font(.pli(resumes ? 12.5 : 14, 700)).layoutPriority(1)
                if !others.isEmpty { Text("avec \(others.map(firstName).joined(separator: ", "))").font(.pli(12, 500)).opacity(0.85) }
                Spacer(minLength: 8)
                Group {
                    if over { Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)) }
                    else { Text(resumes ? "suite" : plural(shown, "message")).font(.pli(11.5, 500)).monospacedDigit().opacity(0.85) }
                }.fixedSize()
            }
            .lineLimit(1).foregroundStyle(Theme.onBand(hue)).padding(.leading, 14).padding(.trailing, hasFiles ? 9 : 14)
            .frame(maxWidth: .infinity).frame(height: Self.height(resumes: resumes)).contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).onHover { over = $0 }
        .help("Actions sur ce sujet")
        .accessibilityLabel("Sujet : \(subjectOf(thread))\(resumes ? ", suite" : "")").accessibilityAddTraits(.isHeader)
    }
}

/// La feuille de couleur d'un sujet, dessinée par morceaux derrière chacun de ses messages.
struct Chapter: ViewModifier {
    nonisolated static let radius: CGFloat = 14
    /// Ce que la feuille dépasse des bulles, de chaque côté.
    static let overhang: CGFloat = 10
    var hue: Double?
    var opens = false
    var closes = false

    func body(content: Content) -> some View {
        content.padding(.bottom, closes ? 14 : 0).background {
            if let hue {
                let (top, bottom) = (opens ? Self.radius : 0, closes ? Self.radius : 0)
                // Un fond choisi se devine au travers.
                let clear = Look.shared.motif.isPicked
                UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
                    .fill(Theme.sheet(hue).opacity(clear ? 0.78 : 1))
                    // Un point de recouvrement : aucun trait entre deux morceaux. Transparents, c'est lui qui se verrait.
                    .padding(.bottom, closes || clear ? 0 : -1)
                    // Le tour du cadre, à la couleur de son titre.
                    .overlay { ChapterEdge(opens: opens, closes: closes).stroke(Theme.band(hue), lineWidth: ChapterEdge.width) }
                    .padding(.horizontal, -Self.overhang)
            }
        }
    }
}

/// Les côtés d'un morceau de cadre, et son fond arrondi s'il est le dernier. Le haut appartient au titre.
private struct ChapterEdge: Shape {
    static let width: CGFloat = 1.5
    var opens: Bool, closes: Bool
    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: Self.width / 2, dy: 0), radius = Chapter.radius - Self.width / 2
        // Sous le titre, dont les coins sont déjà pleins.
        let top = opens ? box.minY + Chapter.radius : box.minY, bottom = closes ? box.maxY - Self.width / 2 : box.maxY
        var path = Path()
        path.move(to: CGPoint(x: box.minX, y: top))
        if closes {
            path.addArc(tangent1End: CGPoint(x: box.minX, y: bottom), tangent2End: CGPoint(x: box.midX, y: bottom), radius: radius)
            path.addArc(tangent1End: CGPoint(x: box.maxX, y: bottom), tangent2End: CGPoint(x: box.maxX, y: top), radius: radius)
        } else {
            path.addLine(to: CGPoint(x: box.minX, y: bottom))
            path.move(to: CGPoint(x: box.maxX, y: bottom))
        }
        path.addLine(to: CGPoint(x: box.maxX, y: top))
        return path
    }
}

/// Le sujet qu'on est en train de lire reste en haut quand son titre a défilé : l'étiquette flotte, le titre d'un cadre se colle au bord.
struct FloatingTopic: View {
    var box: Mailbox
    var scroll: ChatScroll
    var isAlone: Bool
    var onReply: (ThreadSummary) -> (() -> Void)?

    var body: some View {
        if let stuck = scroll.stuck, let item = box.displayTimeline.first(where: { $0.id == stuck.id }) {
            Group {
                if isAlone {
                    TopicTag(box: box, thread: item.thread, onReply: onReply(item.thread))
                        // Un liseré de la couleur du fond : elle passe devant une bulle sans s'y coller.
                        .background { RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.chat).padding(-3) }
                        .compositingGroup().shadow(color: .black.opacity(0.16), radius: 6, y: 2).padding(.horizontal, 18)
                } else {
                    TopicBand(box: box, thread: item.thread, resumes: item.resumes, foot: min(Chapter.radius, -stuck.push), onReply: onReply(item.thread))
                        // Ce qui défile dessous ne dépasse pas des coins.
                        .background(alignment: .top) { Theme.chat.frame(height: Chapter.radius) }
                        .compositingGroup().shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                        .frame(maxWidth: 980 + 2 * Chapter.overhang).padding(.horizontal, 18 - Chapter.overhang)
                }
            }
            .padding(.top, scroll.rest).padding(.trailing, stuck.gutter).offset(y: stuck.push)
        }
    }
}
