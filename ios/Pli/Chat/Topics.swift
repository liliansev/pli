import PliKit
import SwiftUI

/// L'étiquette d'un sujet : à la taille de son titre, à sa couleur, sur le même axe que les jours. Ses messages suivent, sans rien autour.
struct TopicTag: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var thread: ThreadSummary
    /// On revient à ce sujet après un autre.
    var resumes = false
    var onReply: (() -> Void)?

    static let height: CGFloat = 34

    var body: some View {
        let hue = box.hues[thread.id] ?? 265
        let others = box.others(in: thread), name = subjectOf(thread)
        // Un service envoie un sujet par message : une couleur pour chacun n'aiderait plus à s'y retrouver.
        let isPlain = box.identity?.isService == true
        Menu { actions } label: {
            HStack(spacing: 8) {
                // Un objet qui commence par un emoji a déjà son image.
                if resumes || !name.startsWithEmoji { Image(systemName: resumes ? "arrow.turn.down.right" : "envelope.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(isPlain ? Theme.muted : Theme.onBand(hue)) }
                Text(name).font(.pli(14, 700)).layoutPriority(1)
                if !others.isEmpty { Text("avec \(others.map(firstName).joined(separator: ", "))").font(.pli(12, 500)).opacity(0.85) }
            }
            .lineLimit(1).padding(.horizontal, 14).frame(minHeight: Self.height).foregroundStyle(isPlain ? Theme.foreground : Theme.onBand(hue)).background(isPlain ? Theme.bubble : Theme.band(hue), in: .rect(cornerRadius: 14, style: .continuous)).contentShape(Rectangle().inset(by: -5))
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain).bubbleShadow().dynamicTypeSize(...DynamicTypeSize.accessibility1)
        // Jamais d'un bord à l'autre : c'est une étiquette, pas une barre.
        .padding(.horizontal, 32)
        .accessibilityLabel("Sujet : \(subjectOf(thread))\(resumes ? ", suite" : "")").accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var actions: some View {
        if box.isElsewhere { TopicFiling(box: box, thread: thread) } else {
            if let onReply {
                Section {
                    Button("Écrire dans ce sujet", systemImage: "arrowshape.turn.up.left", action: onReply)
                    Button("Écrire dans un nouveau sujet", systemImage: "plus.bubble") { app.writeAnew() }
                }
            }
            Section {
                TopicFiling(box: box, thread: thread)
                Button("Mettre ce sujet à la corbeille", systemImage: "trash", role: .destructive) { box.trash([thread]) }.tint(.red)
            }
        }
    }
}

/// Où ranger un sujet : l'archiver, le remettre dans Inbox, ou le sortir du spam et de la corbeille.
struct TopicFiling: View {
    var box: Mailbox
    var thread: ThreadSummary
    var body: some View {
        if box.isElsewhere { Button(box.view == "SPAM" ? "Pas un spam" : "Restaurer", systemImage: "arrow.uturn.backward") { box.view == "SPAM" ? box.notSpam([thread]) : box.untrash([thread]) } }
        else if thread.messages.contains(where: { $0.has("INBOX") }) { Button("Archiver ce sujet", systemImage: "archivebox") { box.archive([thread]) } }
        else { Button("Remettre dans Inbox", systemImage: "tray.and.arrow.down") { box.unarchive([thread]) } }
    }
}

private extension String {
    var startsWithEmoji: Bool {
        guard let first = first?.unicodeScalars, let sign = first.first else { return false }
        return sign.properties.isEmojiPresentation || (sign.properties.isEmoji && first.count > 1)
    }
}

/// Un sujet qui part à l'instant : son titre, déjà à sa place. Sa couleur vient avec lui.
struct NewTopicTag: View {
    var name: String
    var body: some View {
        let bare = stripSubjectPrefix(name)
        HStack(spacing: 8) {
            Image(systemName: "envelope.fill").font(.system(size: 12, weight: .semibold))
            Text(bare.isEmpty ? "Sans objet" : bare).font(.pli(14, 700)).lineLimit(1)
        }
        .padding(.horizontal, 14).frame(minHeight: TopicTag.height).foregroundStyle(Theme.muted).background(Theme.bubble, in: .rect(cornerRadius: 14, style: .continuous)).bubbleShadow().padding(.horizontal, 32)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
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

/// Le sujet qu'on est en train de lire reste en haut quand son titre a défilé. Le suivant le pousse dehors.
struct FloatingTopic: View {
    var box: Mailbox
    var scroll: ChatScroll
    var onReply: (ThreadSummary) -> (() -> Void)?

    var body: some View {
        let stuck = scroll.stuck
        ZStack(alignment: .top) {
            // Un message passé derrière l'étiquette se lisait à moitié : il s'efface avant de l'atteindre.
            TopicVeil().offset(y: max(stuck?.push ?? 0, -ChatScroll.rest - TopicTag.height)).opacity(stuck == nil ? 0 : 1).animation(.easeOut(duration: 0.15), value: stuck == nil)
            if let stuck, let item = box.displayTimeline.first(where: { $0.id == stuck.id }) {
                TopicTag(box: box, thread: item.thread, resumes: item.resumes, onReply: onReply(item.thread))
                    .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
                    .padding(.horizontal, 16).padding(.top, ChatScroll.rest).offset(y: max(stuck.push, -ChatScroll.rest))
                    // Poussée dehors, elle s'efface avant d'atteindre le nom et l'avatar de l'en-tête.
                    .opacity(max(0, 1 + stuck.push / 12)).allowsHitTesting(stuck.push > -8)
            }
        }
    }
}

/// La couleur de la discussion, qui s'éclaircit sous l'étiquette. Pas une barre : elle n'a pas de bord.
private struct TopicVeil: View {
    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 0).background(Theme.chat.opacity(0.9), ignoresSafeAreaEdges: .top)
            LinearGradient(stops: [.init(color: Theme.chat.opacity(0.9), location: 0), .init(color: Theme.chat.opacity(0.9), location: 0.62), .init(color: Theme.chat.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: ChatScroll.rest + TopicTag.height + 26)
        }.frame(maxWidth: .infinity).allowsHitTesting(false).accessibilityHidden(true)
    }
}
