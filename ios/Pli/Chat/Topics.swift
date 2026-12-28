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
        let others = box.others(in: thread)
        Menu { actions } label: {
            HStack(spacing: 8) {
                Image(systemName: resumes ? "arrow.turn.down.right" : "envelope.fill").font(.system(size: 12, weight: .semibold))
                Text(subjectOf(thread)).font(.pli(15, 700)).layoutPriority(1)
                if !others.isEmpty { Text("avec \(others.map(firstName).joined(separator: ", "))").font(.pli(13, 500)).opacity(0.85) }
            }
            .lineLimit(1).padding(.horizontal, 14).frame(minHeight: Self.height).foregroundStyle(Theme.onBand(hue)).background(Theme.band(hue), in: .rect(cornerRadius: 14, style: .continuous)).contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain).bubbleShadow().dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel("Sujet : \(subjectOf(thread))\(resumes ? ", suite" : "")").accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var actions: some View {
        if box.isElsewhere {
            Button(box.view == "SPAM" ? "Pas un spam" : "Restaurer", systemImage: "arrow.uturn.backward") { box.view == "SPAM" ? box.notSpam([thread]) : box.untrash([thread]) }
        } else {
            if let onReply {
                Section {
                    Button("Écrire dans ce sujet", systemImage: "arrowshape.turn.up.left", action: onReply)
                    Button("Écrire dans un nouveau sujet", systemImage: "plus.bubble") { app.writeAnew() }
                }
            }
            Section {
                if thread.messages.contains(where: { $0.has("INBOX") }) { Button("Archiver ce sujet", systemImage: "archivebox") { box.archive([thread]) } }
                else { Button("Remettre dans Inbox", systemImage: "tray.and.arrow.down") { box.unarchive([thread]) } }
                Button("Mettre ce sujet à la corbeille", systemImage: "trash", role: .destructive) { box.trash([thread]) }
            }
        }
    }
}

/// Un sujet qui part à l'instant : son titre, déjà à sa place. Sa couleur vient avec lui.
struct NewTopicTag: View {
    var name: String
    var body: some View {
        let bare = stripSubjectPrefix(name)
        HStack(spacing: 8) {
            Image(systemName: "envelope.fill").font(.system(size: 12, weight: .semibold))
            Text(bare.isEmpty ? "Sans objet" : bare).font(.pli(15, 700)).lineLimit(1)
        }
        .padding(.horizontal, 14).frame(minHeight: TopicTag.height).foregroundStyle(Theme.muted).background(Theme.bubble, in: .rect(cornerRadius: 14, style: .continuous)).bubbleShadow()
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
        if let stuck = scroll.stuck, let item = box.displayTimeline.first(where: { $0.id == stuck.id }) {
            TopicTag(box: box, thread: item.thread, resumes: item.resumes, onReply: onReply(item.thread))
                .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
                .padding(.horizontal, 16).padding(.top, ChatScroll.rest).offset(y: max(stuck.push, -ChatScroll.rest))
                // Poussée dehors, elle s'efface avant d'atteindre le nom et l'avatar de l'en-tête.
                .opacity(max(0, 1 + stuck.push / 12)).allowsHitTesting(stuck.push > -8)
        }
    }
}
