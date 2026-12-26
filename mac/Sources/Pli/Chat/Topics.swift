import PliKit
import SwiftUI

/// Le bandeau d'un sujet : il ouvre un chapitre de la discussion, d'un bord à l'autre, à la couleur de ce sujet.
struct TopicBand: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var thread: ThreadSummary
    /// On revient à ce sujet après un autre : un rappel suffit.
    var resumes = false
    /// Le seul sujet de la discussion : rien à séparer, il se passe de feuille.
    var isAlone = false
    var onReply: (() -> Void)?
    @State private var over = false

    static func height(resumes: Bool) -> CGFloat { resumes ? 28 : 38 }

    var body: some View {
        let hue = box.hues[thread.id] ?? 265
        let others = box.others(in: thread)
        let shown = thread.messages.count { isShown($0, in: box.isElsewhere ? box.view : "ALL") }
        Menu { EntryList(groups: Self.entries(app, box, thread, onReply)) } label: {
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
            .lineLimit(1).foregroundStyle(Theme.onTint(hue)).padding(.horizontal, 14)
            .frame(maxWidth: .infinity).frame(height: Self.height(resumes: resumes))
            .background(Theme.tint(hue), in: .rect(topLeadingRadius: Chapter.radius, bottomLeadingRadius: isAlone ? Chapter.radius : 0, bottomTrailingRadius: isAlone ? Chapter.radius : 0, topTrailingRadius: Chapter.radius, style: .continuous)).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).onHover { over = $0 }
        .help("Actions sur ce sujet")
        .accessibilityLabel("Sujet : \(subjectOf(thread))\(resumes ? ", suite" : "")").accessibilityAddTraits(.isHeader)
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

/// La feuille de couleur d'un sujet, dessinée par morceaux derrière chacun de ses messages.
struct Chapter: ViewModifier {
    static let radius: CGFloat = 14
    /// Ce que la feuille dépasse des bulles, de chaque côté.
    static let overhang: CGFloat = 10
    var hue: Double?
    var opens = false
    var closes = false

    func body(content: Content) -> some View {
        content.padding(.bottom, closes ? 14 : 0).background {
            if let hue {
                let (top, bottom) = (opens ? Self.radius : 0, closes ? Self.radius : 0)
                UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
                    .fill(Theme.sheet(hue))
                    // Un point de recouvrement : aucun trait entre deux morceaux.
                    .padding(.bottom, closes ? 0 : -1).padding(.horizontal, -Self.overhang)
            }
        }
    }
}

/// Le sujet qu'on est en train de lire reste en haut quand son bandeau a défilé.
struct StuckTopic: View {
    var box: Mailbox
    var scroll: ChatScroll
    var isAlone: Bool
    var onReply: (ThreadSummary) -> (() -> Void)?

    var body: some View {
        if let stuck = scroll.stuck, let item = box.displayTimeline.first(where: { $0.id == stuck.id }) {
            TopicBand(box: box, thread: item.thread, resumes: item.resumes, isAlone: isAlone, onReply: onReply(item.thread))
                // Ce qui défile dessous ne dépasse pas des coins.
                .background(alignment: .top) { Theme.chat.frame(height: Chapter.radius) }
                .compositingGroup().shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                .offset(y: stuck.push)
        }
    }
}
