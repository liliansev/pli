import PliKit
import SwiftUI

/// L'étiquette d'un sujet : à la taille de son titre, à sa couleur, sur le même axe que les jours. Ses messages suivent, sans rien autour.
struct TopicTag: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var thread: ThreadSummary
    /// On revient à ce sujet après un autre.
    var resumes = false
    /// Un sujet parmi d'autres : ses pièces jointes ont leur propre bouton.
    var isAlone = true
    var onReply: (() -> Void)?
    @State private var over = false
    @State private var overClip = false

    static let height: CGFloat = 30

    var body: some View {
        let hue = box.hues[thread.id] ?? 265
        let others = box.others(in: thread)
        let shown = thread.messages.count { isShown($0, in: box.isElsewhere ? box.view : "ALL") }
        let files = isAlone || resumes ? 0 : box.pieces.shown.count { $0.thread == thread.id }
        // Un service envoie un sujet par message : une couleur pour chacun n'aiderait plus à s'y retrouver.
        let isPlain = box.identity?.isService == true, ink = isPlain ? Theme.foreground : Theme.onBand(hue)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Hug(limit: 460) {
            HStack(spacing: 0) {
                Menu { EntryList(groups: Self.entries(app, box, thread, onReply)) } label: {
                    HStack(spacing: 7) {
                        // Au survol, l'icône annonce les actions sans que l'étiquette change de taille.
                        Image(systemName: over ? "ellipsis" : resumes ? "arrow.turn.down.right" : "envelope.fill").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(isPlain ? Theme.muted : ink).frame(width: 15)
                        Text(subjectOf(thread)).font(.pli(13.5, 700)).layoutPriority(1)
                        if !others.isEmpty { Text("avec \(others.map(firstName).joined(separator: ", "))").font(.pli(12, 500)).opacity(0.85) }
                    }
                    .lineLimit(1).padding(.leading, 10).padding(.trailing, files > 0 ? 8 : 13).frame(height: Self.height).contentShape(.rect)
                    // Un seul arrêt pour VoiceOver : sinon chaque morceau du titre redit tout.
                    .accessibilityElement(children: .combine)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).pointed { over = $0 }
                .tip("\(subjectOf(thread))\n\(plural(shown, "message"))")
                .accessibilityLabel("Sujet : \(subjectOf(thread))\(resumes ? ", suite" : ""), \(plural(shown, "message"))").accessibilityAddTraits(.isHeader)
                if files > 0 { clip(files, ink).fixedSize() }
            }
            .foregroundStyle(ink).background(isPlain ? Theme.bubble : Theme.band(hue), in: shape).contentShape(shape)
        }
        .bubbleShadow()
    }

    /// Les fichiers de ce sujet, et eux seuls, dans le volet.
    private func clip(_ count: Int, _ ink: Color) -> some View {
        Button { app.show(.files, topic: thread.id) } label: {
            HStack(spacing: 3) { Image(systemName: "paperclip").font(.system(size: 11, weight: .semibold)); Text("\(count)").font(.pli(12, 650)).monospacedDigit() }
                .padding(.horizontal, 7).frame(height: 22)
                .background(ink.opacity(overClip ? 0.2 : 0.1), in: .rect(cornerRadius: 8, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).pointed { overClip = $0 }.padding(.trailing, 4)
        .tip("Voir les pièces jointes de ce sujet").accessibilityLabel("\(plural(count, "pièce jointe", "pièces jointes")) dans ce sujet")
    }

    static func entries(_ app: AppModel, _ box: Mailbox, _ thread: ThreadSummary, _ reply: (() -> Void)? = nil) -> [[Entry]] {
        if box.isElsewhere { return [[box.view == "SPAM" ? Entry("Pas un spam", "checkmark.shield") { box.notSpam([thread]) } : Entry("Restaurer", "arrow.uturn.backward") { box.untrash([thread]) }]] }
        let inbox = thread.messages.contains { $0.has("INBOX") }
        let files = box.pieces.shown.contains { $0.thread == thread.id } ? [Entry("Pièces jointes du sujet", "paperclip") { app.show(.files, topic: thread.id) }] : []
        return [
            (reply.map { run in [Entry("Écrire dans ce sujet", "arrowshape.turn.up.left") { run() }, Entry("Écrire dans un nouveau sujet", "plus.bubble") { app.writeAnew(box) }] } ?? []) + files + [
                Entry("Libellés du sujet…", "tag") { app.labelling = LabelRequest(threads: [thread]) },
                inbox ? Entry("Archiver ce sujet", "archivebox") { box.archive([thread]) } : Entry("Remettre dans Inbox", "tray.and.arrow.down") { box.unarchive([thread]) },
            ],
            [Entry("Mettre ce sujet à la corbeille", "trash", destructive: true) { box.trash([thread]) }],
        ]
    }
}

/// Un sujet qui part à l'instant : son titre, déjà à sa place. Sa couleur vient avec lui.
struct NewTopicTag: View {
    var name: String
    var body: some View {
        let bare = stripSubjectPrefix(name)
        Hug(limit: 460) {
            HStack(spacing: 7) {
                Image(systemName: "envelope.fill").font(.system(size: 11.5, weight: .semibold)).frame(width: 15)
                Text(bare.isEmpty ? "Sans objet" : bare).font(.pli(13.5, 700)).lineLimit(1)
            }.padding(.leading, 10).padding(.trailing, 13).frame(height: TopicTag.height)
        }
        .foregroundStyle(Theme.muted).background(Theme.bubble, in: .rect(cornerRadius: 12, style: .continuous)).bubbleShadow()
        .accessibilityElement(children: .combine).accessibilityLabel("Nouveau sujet : \(bare.isEmpty ? "sans objet" : bare)").accessibilityAddTraits(.isHeader)
    }
}

/// Un contenu à sa propre largeur, coupé au-delà d'une limite.
struct Hug: Layout {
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
    var isAlone: Bool
    var onReply: (() -> Void)?
    var body: some View {
        TopicTag(box: box, thread: item.thread, resumes: item.resumes, isAlone: isAlone, onReply: onReply)
            .background(ScrollMark(scroll: scroll, id: item.id, role: .band))
            .opacity(scroll.floating == item.id ? 0 : 1).accessibilityHidden(scroll.floating == item.id)
    }
}

/// Le sujet qu'on est en train de lire reste en haut quand son titre a défilé. Le suivant le pousse dehors.
struct FloatingTopic: View {
    var box: Mailbox
    var scroll: ChatScroll
    var isAlone: Bool
    var onReply: (ThreadSummary) -> (() -> Void)?

    var body: some View {
        if let stuck = scroll.stuck, let item = box.displayTimeline.first(where: { $0.id == stuck.id }) {
            TopicTag(box: box, thread: item.thread, resumes: item.resumes, isAlone: isAlone, onReply: onReply(item.thread))
                // Un liseré de la couleur du fond : elle passe devant une bulle sans s'y coller.
                .background { RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.chat).padding(-3) }
                .compositingGroup().shadow(color: .black.opacity(0.16), radius: 6, y: 2)
                .padding(.horizontal, 18).padding(.top, ChatScroll.rest).padding(.trailing, stuck.gutter).offset(y: stuck.push)
        }
    }
}
