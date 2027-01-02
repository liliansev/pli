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
    /// Lors d’un saut, indiquer le message dans la marge sans assombrir la bulle.
    @State private var marked: String?
    @State private var hasShown = false
    @State private var rendered: Set<String> = []
    /// Combien de messages sont posés, depuis le dernier. Une longue discussion s'ouvre sur sa fin ; le reste se pose au-dessus, sans se voir.
    @State private var posed = Self.first
    private static let first = 24, step = 10
    /// La hauteur de la discussion sans le clavier : le dernier message s'y mesure.
    @State private var rest: CGFloat?
    @State private var isSettled = false

    private var kind: ConversationKind { box.identity?.kind ?? .person }
    private var outgoing: [Pending] { box.outbox.filter { $0.key == key && $0.input.reaction == nil } }
    var body: some View {
        let all = box.displayTimeline
        let opening = opening(all)
        // Mesurer avant de composer le texte, dès la première image de la discussion.
        GeometryReader { area in
            let room = max(80, min(area.size.width, 760) - 28)
            if isOpen {
                ScrollView {
                    content(all, room: room, height: max(0, area.size.height - 26), space: max(0, (rest ?? area.size.height) - 26))
                        .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: 760).frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .bottom)
                        .background(ScrollMark(scroll: scroll))
                }
                // Même un fil très court doit permettre de rabattre la réponse
                // sans avoir à glisser jusqu’au bord inférieur du clavier.
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .scrollBounceBehavior(.always, axes: .vertical)
                .scrollDismissesKeyboard(.immediately)
                .onChange(of: area.size) { scroll.resized() }
                // Le clavier prend de la place, mais il ne recoupe pas le message auquel on répond.
                .onChange(of: area.size.height, initial: true) { _, now in if !isSettled || now > rest ?? 0 { rest = now } }
            }
        }
        .overlay(alignment: .top) { FloatingTopic(box: box, scroll: scroll, onReply: answer) }
        .overlay(alignment: .bottomTrailing) {
            ZStack {
                if scroll.isAway {
                    Button { scroll.toBottom() } label: { Image(systemName: "arrow.down").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.foreground).frame(width: 46, height: 46) }
                        .buttonStyle(.plain).glassEffect(.overChat.interactive(), in: .circle).accessibilityLabel("Aller au dernier message").padding(14).transition(.opacity)
                }
            }.animation(.easeOut(duration: 0.15), value: scroll.isAway)
        }
        // Le sujet flottant, les bulles et le bouton de retour en bas arrivent ensemble.
        // Une fois la lecture commencée, une mise à jour ne voile jamais la discussion.
        .opacity(hasShown ? 1 : 0)
        .allowsHitTesting(hasShown).accessibilityHidden(!hasShown)
        .overlay {
            if isOpen, !hasShown, opening == .waiting || opening == .page {
                ReadingProgress().accessibilityLabel("Chargement des messages")
            }
        }
        .background { Theme.chat.ignoresSafeArea() }
        .onPreferenceChange(RenderedMail.self) { ids in
            if !hasShown { rendered = ids }
        }
        .task(id: opening) {
            guard opening != .waiting, !hasShown else { return }
            // Une copie partielle reste lisible même si le réseau ou une image tarde.
            if opening == .partial || opening == .page {
                let limit: Duration = opening == .page ? MailWeb.previewTimeout + .milliseconds(200) : .milliseconds(450)
                do { try await Task.sleep(for: limit) } catch { return }
            }
            await scroll.place()
            guard !Task.isCancelled else { return }
            hasShown = true
        }
        .onAppear {
            scroll.start(at: box.aim)
            scroll.firstNew = box.firstUnread
            scroll.onEnd = { box.reachEnd() }
            // Une carte déjà prête, sans saut dans l’historique, remplace la
            // précédente dès la première image du tri.
            if opening == .ready, box.aim == nil, box.sorting != nil { hasShown = true }
        }
        .onChange(of: box.firstUnread) { _, id in scroll.firstNew = id; scroll.resized() }
        .onChange(of: outgoing.map(\.id)) { old, now in if now.count > old.count { scroll.toBottom() } }
        .onChange(of: app.jump) { _, now in
            guard let now, isOpen else { return }
            app.jump = nil
            guard let id = now.message.flatMap({ box.reach(message: $0, in: now.thread) }) ?? box.reach(now.thread) else { return }
            // Un sujet plus ancien vient peut-être d'arriver : il n'est à l'écran qu'au tour suivant.
            jump(id, waits: true)
        }
        // Les textes arrivent parfois après la liste des messages.
        .task(id: "\(isOpen) \(all.count)") { await poseRest() }
        .onChange(of: box.aim.flatMap { id in all.first { $0.id == id }?.id }, initial: true) { _, aim in
            if isOpen { marked = aim }
        }
        .task(id: marked) {
            guard marked != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            marked = nil
        }
    }

    private enum Opening { case waiting, partial, page, ready }

    /// Une ancienne réponse peut arriver avant celle qu’on est venu lire.
    /// Ne pas la présenter un instant en bas, puis la chasser de l’écran.
    private func opening(_ all: [TimelineItem]) -> Opening {
        guard isOpen else { return .waiting }
        guard !hasShown, outgoing.isEmpty, box.conversationError == nil else { return .ready }
        guard !all.isEmpty else { return box.isLoadingConversation || !box.timeline.isEmpty ? .waiting : .ready }
        let target = box.aim ?? box.firstUnread ?? box.timeline.last?.id
        guard let item = all.first(where: { $0.id == target }) else { return .partial }
        if let message = item.message, Reader.body(message) == .rich, !rendered.contains(item.id), !app.pages.hasPage(item.id) { return .page }
        // L’extrait préparé dans la liste peut aussi devancer ses voisins.
        // Seule la fin visible compte, pas tout l’historique.
        if all.count < box.timeline.count, !all.suffix(6).elementsEqual(box.timeline.suffix(6), by: { $0.id == $1.id }) {
            return .partial
        }
        return .ready
    }

    /// Par petits paquets, quand rien ne bouge : tout poser d'un coup fige l'écran.
    private func poseRest() async {
        guard isOpen else { return }
        // L'arrivée de la discussion d'abord.
        if !isSettled { try? await Task.sleep(for: .milliseconds(450)) }
        guard !Task.isCancelled else { return }
        isSettled = true
        while !Task.isCancelled, box.openKey == key, posed < box.displayTimeline.count {
            if !scroll.isMoving {
                let all = box.displayTimeline, count = max(posed, needed(all)) + Self.step
                // Lus d'avance, hors du fil de l'écran.
                let next = all.suffix(count).prefix(Self.step).compactMap(\.message)
                await Task.detached(priority: .userInitiated) { for message in next { _ = Reader.body(message) } }.value
                guard !Task.isCancelled else { return }
                if !scroll.isMoving {
                    scroll.hold()
                    posed = max(posed, count)
                }
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        scroll.letGo()
    }
    /// Jusqu'au premier message non lu, ou jusqu'à celui qu'on vient voir, avec un peu de ce qui précède.
    private func needed(_ items: [TimelineItem]) -> Int {
        let at = items.firstIndex { $0.id == box.firstUnread || $0.id == box.aim }
        return at.map { items.count - $0 + 6 } ?? 0
    }
    /// Un message cité est parfois plus haut que ce qui est posé.
    private func jump(_ id: String, waits: Bool = false) {
        let waits = waits || posed < box.displayTimeline.count
        posed = .max
        Task {
            if waits { try? await Task.sleep(for: .milliseconds(120)) }
            scroll.show(id)
            marked = id
        }
    }

    @ViewBuilder private func content(_ all: [TimelineItem], room: CGFloat, height: CGFloat, space: CGFloat) -> some View {
        let items = Array(all.suffix(max(posed, needed(all)))), leaving = outgoing
        let loading = box.isLoadingConversation || all.count < box.timeline.count
        if let error = box.conversationError, box.timeline.isEmpty, leaving.isEmpty {
            EmptyState(title: "La discussion ne se charge pas", text: error, action: "Réessayer") { box.retryConversation() }.frame(minHeight: height)
        } else if items.isEmpty, leaving.isEmpty {
            if loading {
                Color.clear.frame(minHeight: height)
                    .overlay { if hasShown { ReadingProgress().accessibilityLabel("Chargement des messages") } }
            } else {
                EmptyState(title: kind == .me ? "Ton bloc-notes" : "Premier message", text: kind == .me ? "Envoie-toi un lien, une idée ou un fichier : il arrivera dans ta boîte." : "Écris à \(box.identity?.title ?? "") : le message partira par e-mail.").frame(minHeight: height)
            }
        } else {
            VStack(spacing: 0) {
                if box.hasOlder, items.count == all.count {
                    Button(box.loadingOlder ? "Chargement…" : "Voir les échanges plus anciens") { scroll.holdPlace(); Task { await box.showOlder() } }
                        .buttonStyle(.word).font(.pli(14, 600)).disabled(box.loadingOlder).padding(.horizontal, 16).background(Theme.bubble, in: .capsule).bubbleShadow().padding(.vertical, 8)
                }
                let last = box.timeline.last?.id, new = box.firstUnread
                let openers = Array(all.reduce(into: [String]()) { $0.append($1.opens ? $1.id : $0.last ?? $1.id) }.suffix(items.count))
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    ChatRow(facts: .init(item: item, opener: openers[i], room: room, space: item.id == last ? space : nil, isFirst: i == 0, isNew: item.id == new, isMarked: marked == item.id), box: box, scroll: scroll, onReply: answer, reply: { message, all in
                        var reply = box.reply(key)
                        (reply.target, reply.toAll) = (message, all)
                        box.setReply(reply, key)
                        write()
                    }, jump: { jump($0) }).equatable()
                }
                if loading, items.last?.id != last { ReadingProgress().accessibilityLabel("Chargement des messages").frame(height: 40) }
                departing(leaving, after: items.last?.thread.id, room: room, space: space - 80)
                if box.hasFailedBodies {
                    HStack(spacing: 12) { Text("Certains messages ne se chargent pas."); Button("Réessayer") { box.retryConversation() }.buttonStyle(.word).fontWeight(.bold) }
                        .font(.pli(13)).padding(.horizontal, 16).background(Theme.bubble, in: .rect(cornerRadius: 18)).bubbleShadow().padding(.top, 12)
                }
            }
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
            }.padding(.top, opens && (i > 0 || after != nil) ? ChatRow.gap : 0)
        }
    }
    private func topic(_ pending: Pending) -> ThreadSummary? {
        pending.input.replyToId.flatMap { id in box.current?.threads.first { $0.messages.contains { $0.id == id } } }
    }
}

/// Un message à sa place : son jour, son sujet, sa bulle. Il ne se redessine que si ce qu'il montre a changé, pas quand un autre arrive.
private struct ChatRow: View, Equatable {
    struct Facts: Equatable {
        var item: TimelineItem
        /// Le premier message de son sujet.
        var opener: String
        var room: CGFloat
        /// Ce que la discussion montre d'un coup. Donné au dernier message seulement.
        var space: CGFloat?
        var isFirst: Bool
        /// Les nouveautés commencent ici.
        var isNew: Bool
        var isMarked: Bool
    }
    var facts: Facts
    var box: Mailbox
    var scroll: ChatScroll
    var onReply: (ThreadSummary) -> (() -> Void)?
    var reply: (Message, Bool) -> Void
    var jump: (String) -> Void
    nonisolated static func == (a: ChatRow, b: ChatRow) -> Bool { a.facts == b.facts }

    /// Le blanc entre deux sujets.
    static let gap: CGFloat = 26

    var body: some View {
        let item = facts.item, parsed = item.message.map(Reader.body)
        // Un e-mail seul dans son sujet, et qui l'affiche lui-même : son titre n'est pas redit au-dessus. Entre personnes, l'étiquette reste.
        let isTitled = item.opens && item.closes && !item.resumes && (parsed == .rich || box.identity?.isService == true) && item.message.map(Reader.showsSubject) == true
        let isTagged = item.opens && !isTitled, hasHeader = item.day != nil || facts.isNew
        // Seul le dernier message propose la copie. Si le service renvoie un
        // code, le précédent ne conserve pas un bouton concurrent au-dessus.
        let code = facts.space == nil ? nil : item.message.flatMap { box.verificationCode($0) }
        let reserved = code == nil ? 0 : CodeCopy.minimumHeight + 10
        // Le jour, le sujet et l'heure se lisent avec le début de l'e-mail, sans défiler.
        let above: CGFloat = (item.day == nil ? 0 : 46) + (facts.isNew ? 46 : 0) + (isTagged ? TopicTag.height : 0) + (item.opens && !facts.isFirst ? Self.gap : 0) + 10
        VStack(spacing: 0) {
            if item.opens, !facts.isFirst { Color.clear.frame(height: Self.gap) }
            marks
            if isTagged { PlacedTopic(box: box, item: item, scroll: scroll, onReply: onReply(item.thread)) }
            if let code {
                CodeCopy(code: code)
                    .frame(width: parsed == .rich ? min(facts.room, 620) : Bubble.share(facts.room))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
            }
            Bubble(box: box, item: item, parsed: parsed, space: facts.space.map { $0 - above - 40 - reserved }, room: facts.room, isMarked: facts.isMarked, isTitled: isTitled, reply: reply, jump: jump) { scroll.hold(item.id, folding: $0) } holdFoot: { scroll.holdFoot(item.id) }
                .padding(.top, code != nil ? 10 : isTitled ? (hasHeader ? 2 : 0) : item.opens ? 10 : item.head ? 12 : 4)
        }
        .background(ScrollMark(scroll: scroll, id: item.id))
        .background { if item.closes { ScrollMark(scroll: scroll, id: facts.opener, role: .end) } }
        // Le début de son sujet n'est pas encore posé : l'étiquette flotte déjà.
        .background(alignment: .top) { if facts.isFirst, !item.opens { ScrollMark(scroll: scroll, id: facts.opener, role: .lead).frame(height: TopicTag.height) } }
    }

    /// Le jour et le début des nouveautés. Ils passent devant le titre d'un sujet qui commence avec eux.
    @ViewBuilder private var marks: some View {
        if let day = facts.item.day { Text(day.capitalizedFirst).font(.pli(12, 600)).foregroundStyle(Theme.muted).padding(.vertical, 12).accessibilityAddTraits(.isHeader) }
        if facts.isNew {
            Text("Nouveaux messages").font(.pli(12, 700)).foregroundStyle(Theme.onSignal).padding(.horizontal, 13).padding(.vertical, 5).multilineTextAlignment(.center).pill(Theme.signal).padding(.vertical, 10).accessibilityAddTraits(.isHeader)
        }
    }
}
