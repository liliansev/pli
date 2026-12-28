import PliKit
import SwiftUI

/// Les messages d'une discussion, du plus ancien au plus récent. Sert à la discussion et au tri.
struct ChatMessages: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var key: String
    /// Le moteur l'a ouverte. Dit par l'écran qui la montre : lue ici, au tri, la réponse arrivait parfois avant que la vue n'écoute, et la discussion restait vide.
    var isOpen: Bool
    var scroll: ChatScroll
    /// On peut écrire d'ici.
    var canWrite: Bool
    /// Ouvre le clavier dans la réponse.
    var write: () -> Void
    @State private var flash: String?

    private var kind: ConversationKind { box.identity?.kind ?? .person }
    private var outgoing: [Pending] { box.outbox.filter { $0.key == key && $0.input.reaction == nil } }
    /// Le blanc entre deux sujets.
    private static let gap: CGFloat = 26

    var body: some View {
        // Mesurer avant de composer le texte, dès la première image de la discussion.
        GeometryReader { area in
            let room = max(80, min(area.size.width, 760) - 28)
            if isOpen {
                ScrollView {
                    content(room: room, height: max(0, area.size.height - 26))
                        .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: 760).frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .bottom)
                        .background(ScrollMark(scroll: scroll))
                }
                .scrollDismissesKeyboard(.interactively).scrollEdgeEffectStyle(.soft, for: .all)
                .onChange(of: area.size) { scroll.resized() }
            }
        }
        .overlay(alignment: .top) { FloatingTopic(box: box, scroll: scroll, onReply: answer) }
        .overlay(alignment: .bottomTrailing) {
            if scroll.isAway {
                Button { scroll.toBottom() } label: { Image(systemName: "arrow.down").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.foreground).frame(width: 46, height: 46) }
                    .buttonStyle(.plain).glassEffect(.overChat.interactive(), in: .circle).accessibilityLabel("Aller au dernier message").padding(14).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: scroll.isAway)
        .background { Theme.chat.ignoresSafeArea() }
        .onAppear {
            scroll.start(at: box.aim)
            scroll.firstNew = box.firstUnread
            scroll.onEnd = { box.reachEnd() }
        }
        .onChange(of: box.firstUnread) { _, id in scroll.firstNew = id; scroll.resized() }
        .onChange(of: outgoing.map(\.id)) { old, now in if now.count > old.count { scroll.toBottom() } }
        .onChange(of: app.jump) { _, now in
            guard let now, isOpen, let id = now.message.flatMap({ box.reach(message: $0, in: now.thread) }) ?? box.reach(now.thread) else { return }
            app.jump = nil
            // Un sujet plus ancien n'est à l'écran qu'au tour suivant.
            Task { try? await Task.sleep(for: .milliseconds(120)); scroll.show(id); await blink(id) }
        }
        .task(id: box.aim.flatMap { id in box.timeline.first { $0.id == id }?.message?.id }) {
            if let aim = box.aim, box.timeline.contains(where: { $0.id == aim && $0.message != nil }) { await blink(aim) }
        }
    }

    private func blink(_ id: String) async {
        try? await Task.sleep(for: .milliseconds(300))
        flash = id
        try? await Task.sleep(for: .milliseconds(450))
        flash = nil
    }

    @ViewBuilder private func content(room: CGFloat, height: CGFloat) -> some View {
        let items = box.displayTimeline, leaving = outgoing
        let loading = box.isLoadingConversation || items.count < box.timeline.count
        if let error = box.conversationError, box.timeline.isEmpty, leaving.isEmpty {
            EmptyState(title: "La discussion ne se charge pas", text: error, action: "Réessayer") { box.retryConversation() }.frame(minHeight: height)
        } else if items.isEmpty, leaving.isEmpty {
            if loading { ChatLoading().frame(maxWidth: .infinity, minHeight: height) }
            else {
                EmptyState(title: kind == .me ? "Ton bloc-notes" : "Premier message", text: kind == .me ? "Envoie-toi un lien, une idée ou un fichier : il arrivera dans ta boîte." : "Écris à \(box.identity?.title ?? "") : le message partira par e-mail.").frame(minHeight: height)
            }
        } else {
            VStack(spacing: 0) {
                if box.hasOlder {
                    Button(box.loadingOlder ? "Chargement…" : "Voir les échanges plus anciens") { scroll.holdPlace(); Task { await box.showOlder() } }
                        .buttonStyle(.word).font(.pli(15, 600)).disabled(box.loadingOlder).padding(.horizontal, 16).background(Theme.bubble, in: .capsule).bubbleShadow().padding(.vertical, 8)
                }
                let last = box.timeline.last?.id
                let openers = items.reduce(into: [String]()) { $0.append($1.opens ? $1.id : $0.last ?? $1.id) }
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    row(item, room: room, isFirst: i == 0, isLast: item.id == last, height: height)
                        .background { if item.closes { ScrollMark(scroll: scroll, id: openers[i], role: .end) } }
                }
                if loading, items.last?.id != last { ChatLoading().frame(height: 40) }
                departing(leaving, after: items.last?.thread.id, room: room, space: height - 80)
                if box.hasFailedBodies {
                    HStack(spacing: 12) { Text("Certains messages ne se chargent pas."); Button("Réessayer") { box.retryConversation() }.buttonStyle(.word).fontWeight(.bold) }
                        .font(.pli(14)).padding(.horizontal, 16).background(Theme.bubble, in: .rect(cornerRadius: 18)).bubbleShadow().padding(.top, 12)
                }
            }
        }
    }

    private func row(_ item: TimelineItem, room: CGFloat, isFirst: Bool, isLast: Bool, height: CGFloat) -> some View {
        let parsed = item.message.map(Reader.body)
        // Un e-mail seul dans son sujet, et qui l'affiche lui-même : son titre n'est pas redit au-dessus. Entre personnes, l'étiquette reste.
        let isTitled = item.opens && item.closes && !item.resumes && (parsed == .rich || box.identity?.isService == true) && item.message.map(Reader.showsSubject) == true
        let isTagged = item.opens && !isTitled, isMarked = item.day != nil || item.id == box.firstUnread
        // Le jour, le sujet et l'heure se lisent avec le début de l'e-mail, sans défiler.
        let above: CGFloat = (item.day == nil ? 0 : 46) + (item.id == box.firstUnread ? 46 : 0) + (isTagged ? TopicTag.height : 0) + (item.opens && !isFirst ? Self.gap : 0) + 10
        return VStack(spacing: 0) {
            if item.opens {
                if !isFirst { Color.clear.frame(height: Self.gap) }
                marks(item)
                if isTagged { PlacedTopic(box: box, item: item, scroll: scroll, onReply: answer(item.thread)) }
            } else { marks(item) }
            Bubble(box: box, item: item, parsed: parsed, isGroup: item.isShared, isLast: isLast, space: height - above - 40, room: room, isFlashing: flash == item.id, isTitled: isTitled) { message, all in
                var reply = box.reply(key)
                (reply.target, reply.toAll) = (message, all)
                box.setReply(reply, key)
                write()
            } jump: { id in scroll.show(id); Task { await blink(id) } } hold: { scroll.hold(item.id, folding: $0) } holdFoot: { scroll.holdFoot(item.id) }
                .padding(.top, isTitled ? (isMarked ? 2 : 0) : item.opens ? 10 : item.head ? 12 : 4)
        }
        .background(ScrollMark(scroll: scroll, id: item.id))
    }

    /// Le jour et le début des nouveautés. Ils passent devant le titre d'un sujet qui commence avec eux.
    @ViewBuilder private func marks(_ item: TimelineItem) -> some View {
        if let day = item.day { Text(day.prefix(1).uppercased() + day.dropFirst()).font(.pli(13, 600)).foregroundStyle(Theme.muted).padding(.vertical, 12).accessibilityAddTraits(.isHeader) }
        if item.id == box.firstUnread {
            Text("Nouveaux messages").font(.pli(13, 700)).foregroundStyle(Theme.onSignal).padding(.horizontal, 13).padding(.vertical, 5).background(Theme.signal, in: .capsule).padding(.vertical, 10)
        }
    }

    private func answer(_ thread: ThreadSummary) -> (() -> Void)? {
        guard canWrite else { return nil }
        return {
            var reply = box.reply(key)
            (reply.topic, reply.target) = (.thread(thread.id), nil)
            box.setReply(reply, key)
            write()
        }
    }

    /// Un message en partance s'écrit déjà sous le titre de son sujet.
    private func departing(_ list: [Pending], after: String?, room: CGFloat, space: CGFloat) -> some View {
        let topics = list.map(topic)
        return ForEach(Array(list.enumerated()), id: \.element.id) { i, pending in
            let thread = topics[i], isNew = pending.input.replyToId == nil
            let opens = thread == nil || thread?.id != (i == 0 ? after : topics[i - 1]?.id)
            VStack(spacing: 0) {
                if opens, let thread { TopicTag(box: box, thread: thread, resumes: true, onReply: answer(thread)) }
                if isNew { NewTopicTag(name: pending.input.subject) }
                PendingBubble(box: box, pending: pending, room: room, space: space, hold: { scroll.hold(pending.id.uuidString, folding: $0) }) { if box.recallToReply(pending.id) { write() } }
                    .background(ScrollMark(scroll: scroll, id: pending.id.uuidString)).padding(.top, 10)
            }.padding(.top, opens && (i > 0 || after != nil) ? Self.gap : 0)
        }
    }
    private func topic(_ pending: Pending) -> ThreadSummary? {
        pending.input.replyToId.flatMap { id in box.current?.threads.first { $0.messages.contains { $0.id == id } } }
    }
}

/// Ne retarder que l'indicateur, jamais le contenu déjà là.
private struct ChatLoading: View {
    @State private var visible = false
    var body: some View {
        ProgressView().accessibilityLabel("Chargement des messages").opacity(visible ? 1 : 0)
            .task { try? await Task.sleep(for: .milliseconds(200)); if !Task.isCancelled { visible = true } }
    }
}
