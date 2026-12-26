import PliKit
import SwiftUI

/// L'étiquette d'un sujet : à la taille de son titre, à sa couleur, sur le même axe que les jours.
struct TopicTag: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var thread: ThreadSummary
    /// On revient à ce sujet après un autre : un rappel suffit.
    var resumes = false
    var onReply: (() -> Void)?
    @State private var over = false

    static func height(resumes: Bool) -> CGFloat { resumes ? 26 : 30 }

    var body: some View {
        let hue = box.hues[thread.id] ?? 265
        let others = box.others(in: thread)
        let shown = thread.messages.count { isShown($0, in: box.isElsewhere ? box.view : "ALL") }
        Hug(limit: 400) {
            Menu { EntryList(groups: Self.entries(app, box, thread, onReply)) } label: {
                HStack(spacing: 7) {
                    // Au survol, l'icône annonce les actions sans que l'étiquette change de taille.
                    Image(systemName: over ? "ellipsis" : resumes ? "arrow.turn.down.right" : "envelope.fill").font(.system(size: resumes ? 10 : 11.5, weight: .semibold)).frame(width: 15)
                    Text(subjectOf(thread)).font(.pli(resumes ? 12 : 13.5, 700)).layoutPriority(1)
                    if !others.isEmpty { Text("avec \(others.map(firstName).joined(separator: ", "))").font(.pli(12, 500)).opacity(0.85) }
                    if resumes { Text("suite").font(.pli(11.5, 500)).opacity(0.85).fixedSize() }
                }
                .lineLimit(1).foregroundStyle(Theme.onBand(hue)).padding(.leading, 10).padding(.trailing, 13)
                .frame(height: Self.height(resumes: resumes))
                .background(Theme.band(hue), in: .rect(cornerRadius: 12, style: .continuous)).contentShape(.rect(cornerRadius: 12, style: .continuous))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        }
        .bubbleShadow().onHover { over = $0 }
        .help("\(subjectOf(thread))\n\(plural(shown, "message"))")
        .accessibilityLabel("Sujet : \(subjectOf(thread)), \(resumes ? "suite" : plural(shown, "message"))").accessibilityAddTraits(.isHeader)
    }

    static func entries(_ app: AppModel, _ box: Mailbox, _ thread: ThreadSummary, _ reply: (() -> Void)? = nil) -> [[Entry]] {
        if box.isElsewhere { return [[Entry("Remettre dans Inbox", "tray.and.arrow.down") { if box.view == "SPAM" { box.notSpam([thread]) } else { box.untrash([thread]) } }]] }
        let inbox = thread.messages.contains { $0.has("INBOX") }
        return [
            (reply.map { run in [Entry("Écrire dans ce sujet", "arrowshape.turn.up.left") { run() }] } ?? []) + [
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
        TopicTag(box: box, thread: item.thread, resumes: item.resumes, onReply: onReply)
            .background(ScrollMark(scroll: scroll, id: item.id, role: .band))
            .opacity(scroll.floating == item.id ? 0 : 1).accessibilityHidden(scroll.floating == item.id)
    }
}

/// Le papier peint prend la couleur du sujet, d'un bord à l'autre et sans contour. Un morceau derrière chaque message.
struct Chapter: ViewModifier {
    enum Edge { case none, fades, runs }
    var hue: Double?
    var opens = false
    /// `runs` : le dernier sujet garde sa couleur jusqu'en bas.
    var end = Edge.none

    func body(content: Content) -> some View {
        content.padding(.bottom, end == .fades ? Self.tail : 0).background {
            if let hue {
                let wash = Theme.wash(hue)
                VStack(spacing: 0) {
                    if opens { LinearGradient(colors: [wash.opacity(0), wash], startPoint: .top, endPoint: .bottom).frame(height: 44) }
                    wash
                    if end == .fades { LinearGradient(colors: [wash, wash.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 30) }
                }
                // La zone de défilement coupe ce qui dépasse.
                .padding(.bottom, end == .fades ? -Self.tail : end == .runs ? -400 : 0).padding(.horizontal, -3000)
            }
        }
    }
    private static let tail: CGFloat = 14
}

/// Le sujet qu'on est en train de lire flotte en haut quand son étiquette a défilé.
struct FloatingTopic: View {
    var box: Mailbox
    var scroll: ChatScroll
    var onReply: (ThreadSummary) -> (() -> Void)?

    var body: some View {
        if let stuck = scroll.stuck, let item = box.displayTimeline.first(where: { $0.id == stuck.id }) {
            TopicTag(box: box, thread: item.thread, resumes: item.resumes, onReply: onReply(item.thread))
                .compositingGroup().shadow(color: .black.opacity(0.16), radius: 6, y: 2)
                .padding(.top, ChatScroll.rest).padding(.trailing, stuck.gutter).offset(y: stuck.push)
        }
    }
}
