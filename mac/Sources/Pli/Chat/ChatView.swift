import PliKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Le message qu'on vient de retrouver s'éclaire un instant. À part : lui seul se redessine, pas toute la discussion.
@MainActor @Observable final class Flash { var id: String? }
struct Flashing: ViewModifier {
    var flash: Flash
    var id: String
    func body(content: Content) -> some View {
        let isLit = flash.id == id
        content.brightness(isLit ? -0.12 : 0).animation(.easeInOut(duration: 0.35), value: isLit)
    }
}
private struct ToBottom: View {
    var scroll: ChatScroll
    var body: some View {
        Button { scroll.toBottom() } label: { Image(systemName: "arrow.down").font(.system(size: 14, weight: .semibold)).frame(width: 36, height: 36).sheer(.circle, plain: Theme.background).shadow(color: .black.opacity(Sheer.isOn ? 0 : 0.18), radius: 5, y: 2) }
            .buttonStyle(.pliAction(18)).tip("Aller au dernier message").accessibilityLabel("Aller au dernier message").padding(16)
            .opacity(scroll.isAway ? 1 : 0).disabled(!scroll.isAway).animation(.easeOut(duration: 0.15), value: scroll.isAway)
    }
}

private extension View {
    /// Quelques boutons au pied de la discussion, sur le même plateau.
    func tray() -> some View { padding(.horizontal, Sheer.isOn ? 7 : 0).padding(.vertical, Sheer.isOn ? 7 : 10).sheer(.rect(cornerRadius: 17, style: .continuous)).stopsClicks().padding(.top, Sheer.isOn ? 8 : 0).padding(.bottom, Sheer.isOn ? 12 : 0) }
}

struct ChatView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.cover) private var cover
    @Environment(MailPages.self) private var pages: MailPages?
    private var textSize: Double { Look.shared.textSize }
    var box: Mailbox
    var conversationKey: String
    var isTight = false
    var inset: CGFloat = 0
    @State private var scroll = ChatScroll()
    @State private var writing = false
    @State private var focus = 0
    @State private var dropping = false
    @State private var flash = Flash()
    @State private var peek: Any?
    /// La souris est sur le nom, ou sur le bas : ce qui passe dessous n'y réagit pas.
    @State private var onName = false
    @State private var onFoot = false

    private var kind: ConversationKind { box.identity?.kind ?? .person }
    /// Pendant le tri, le champ ne s'ouvre qu'une fois « Répondre » choisi.
    private var canWrite: Bool { !box.isElsewhere && (kind != .channel && box.sorting == nil || writing || box.hasReplyText(conversationKey) || !box.reply(conversationKey).files.isEmpty) }
    /// Un seul sujet : rien à séparer.
    private var isAlone: Bool { Set(box.displayTimeline.map(\.thread.id) + outgoing.compactMap { topic($0)?.id ?? (startsTopic($0) ? $0.id.uuidString : nil) }).count < 2 }
    private var outgoing: [Pending] { box.outbox.filter { $0.key == conversationKey && $0.input.reaction == nil } }

    var body: some View {
        let sheer = Sheer.isOn
        // Les messages passent sous le nom et sous la zone d'écriture, qui flottent. Sans le verre, une bande pleine les y cache.
        messages.behind(onName || onFoot)
            .overlay(alignment: .top) { if !sheer { Theme.border.frame(height: 1) } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottom.covers($onFoot).frame(maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { app.footing = $0 }
                    .background { if !sheer { Theme.background.ignoresSafeArea() } }.overlay(alignment: .top) { if !sheer { Theme.border.frame(height: 1) } }
            }
        .background { Backdrop.Shared(seed: conversationKey) }
        .overlay { if dropping, cover?.isBehind != true { DropVeil() } }
        .titleBand {
            heading.covers($onName).padding(.leading, headingStart).padding(.trailing, headingEnd)
        }
        .onDrop(of: canWrite ? [.fileURL] : [], isTargeted: $dropping) { cover?.isBehind != true && drop($0) }
        .onAppear {
            scroll.start(at: box.aim)
            scroll.firstNew = box.firstUnread
            scroll.onEnd = { box.reachEnd() }
            peek = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in MainActor.assumeIsolated { opens(event) } ? nil : event }
        }
        .onDisappear { peek.map(NSEvent.removeMonitor); peek = nil }
        .onChange(of: box.firstUnread) { _, id in scroll.firstNew = id; scroll.settle() }
        .onChange(of: app.focusReply) { write() }
        .onChange(of: app.focusList) { if box.sorting != nil { writing = false } }
        .onChange(of: app.placeShown.count) {
            let place = app.placeShown
            guard let goal = place.message.map({ box.reach(message: $0, in: place.thread) }) ?? box.reach(place.thread) else { return }
            scroll.show(goal)
            Task { await blink(goal) }
        }
        .onChange(of: outgoing.map(\.status)) { old, now in if now.count > old.count { scroll.leave() } else { scroll.follow() } }
        .task(id: box.aim.flatMap { id in box.timeline.first { $0.id == id }?.message?.id }) {
            if let aim = box.aim, box.timeline.contains(where: { $0.id == aim && $0.message != nil }) { await blink(aim) }
        }
    }

    /// Avec qui on parle, dans la bande du titre. Les boutons de la barre d'outils occupent la droite.
    private var heading: some View {
        HStack(spacing: 10) {
            Avatar(kind: kind, people: box.identity?.people ?? [], isService: box.identity?.isService ?? false, size: 32)
                .overlay { if let sprint = box.sorting?.sprint, sprint.key == conversationKey { SprintRing(box: box, sprint: sprint).padding(-4.5).transition(.opacity) } }
            VStack(alignment: .leading, spacing: 0) {
                Text(box.identity?.title ?? "").font(.pli(15, 620))
                Text(subtitle).font(.pli(12)).foregroundStyle(Theme.muted).tip(identityLine)
            }.lineLimit(1)
        }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private var subtitle: String {
        guard let conversation = box.current, conversation.key == conversationKey else { return identityLine }
        var tags = box.labels.filter { $0.isUser && conversation.labelIds.contains($0.id) }.map(\.shortName)
        if conversation.starred { tags.insert("Favori", at: 0) }
        return tags.isEmpty ? identityLine : tags.joined(separator: " · ")
    }

    private var identityLine: String {
        switch kind {
        case .group: "\((box.identity?.people.count ?? 0) + 1) participants"
        case .me: "Les messages que tu t’envoies"
        default: box.identity?.people.first?.email ?? ""
        }
    }

    /// Espace ouvre en grand le message sous la souris, comme Coup d'œil, ou le dernier quand elle est ailleurs. Dans un texte commencé, c'est une espace ; la carte ouverte se referme de la même touche.
    private func opens(_ event: NSEvent) -> Bool {
        guard event.isBareSpace, app.isFront, !app.isCovered, !app.showsFilters, app.question == nil, box.openKey == conversationKey else { return false }
        if let field = event.window?.firstResponder as? NSTextView, field.isEditable, !field.string.isEmpty || field.hasMarkedText() { return false }
        let keys = event.window?.firstResponder, atRest = keys is NSTableView || keys is NSWindow || keys === event.window?.contentView || (keys as? NSTextView)?.isEditable == false
        // Un bouton que Tab a atteint garde sa touche, où que soit la souris.
        if NSApp.isFullKeyboardAccessEnabled, !atRest, !(keys is NSTextView), !(keys is WKWebView) { return false }
        if let file = Files.pointed { if !event.isARepeat { file.show() }; return true }
        // Sans la souris, un champ vide garde son espace.
        guard let id = scroll.pointed(besides: app.panel == nil ? 0 : SideView.column) ?? (atRest ? box.displayTimeline.last?.id : nil),
              let message = box.displayTimeline.first(where: { $0.id == id })?.message else { return false }
        if !event.isARepeat { app.view(message) }
        return true
    }
    private func write() {
        guard !box.isElsewhere else { return }
        scroll.stay()
        writing = true
        Task { focus += 1 }
    }
    private func blink(_ id: String) async {
        try? await Task.sleep(for: .milliseconds(300))
        flash.id = id
        try? await Task.sleep(for: .milliseconds(450))
        flash.id = nil
    }
    private func drop(_ providers: [NSItemProvider]) -> Bool {
        let key = conversationKey
        LocalFile.drop(providers, for: key) { [box] in box.attach($0, key) }
        write()
        return true
    }
    /// À gauche du nom : les boutons de la fenêtre, celui qui ramène en arrière, ou rien.
    private var headingStart: CGFloat {
        let hasExit = app.isSingle || box.sorting != nil || box.isHome
        // Deux verres voisins ne se touchent pas.
        return (!hasExit ? 16 : box.isHome && app.hasSidebar && !app.isSingle && box.sorting == nil ? 46 : 128) + (hasExit && Sheer.isOn ? 10 : 0)
    }
    /// La place des boutons à droite du nom. Le volet est sous eux : il a déjà fait leur place.
    private var headingEnd: CGFloat { max(12, (isTight ? 110 : 146) - inset) }

    /* --- Messages --- */

    static func room(for width: CGFloat) -> CGFloat { max(80, min(width, 1016) - 36 - 28) }

    private var messages: some View {
        // Mesurer avant de composer le texte, dès la première image de la discussion.
        GeometryReader { area in
            let room = Self.room(for: area.size.width)
            // Pendant le tri, l'avis du geste d'avant se pose en bas : sa place est gardée, il ne couvre jamais le dernier message.
            let foot: CGFloat = box.sorting == nil ? 12 : NoticeBar.height + 14
            if box.openKey == conversationKey {
                if box.sorting?.at == conversationKey { NextMail(box: box, width: Bubble.mailWidth(room)) }
                ScrollView {
                    content(room: room, height: max(0, area.size.height - 12 - foot))
                        .frame(maxWidth: 980).padding(.horizontal, 18).padding(.top, 12).padding(.bottom, foot)
                        .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .bottom)
                        .background(ScrollMark(scroll: scroll))
                        // Un clic à côté des messages quitte le champ : J, K et E répondent de nouveau.
                        .contentShape(.rect).onTapGesture { if NSApp.keyWindow?.firstResponder is WritingField.Field { app.focusList += 1 } }
                }
            }
        }
        .overlay(alignment: .top) {
            FloatingTopic(box: box, scroll: scroll, isAlone: isAlone, onReply: answer)
        }
        .overlay(alignment: .bottomTrailing) {
            ToBottom(scroll: scroll)
        }
    }

    @ViewBuilder private func content(room: CGFloat, height: CGFloat) -> some View {
        let items = box.displayTimeline
        let loading = box.isLoadingConversation || items.count < box.timeline.count
        if let error = box.conversationError, box.timeline.isEmpty, outgoing.isEmpty {
            LoadError(message: error) { box.retryConversation() }.background(Theme.background, in: .rect(cornerRadius: 18, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.border) }.frame(maxWidth: .infinity, minHeight: height)
        } else if items.isEmpty, outgoing.isEmpty {
            if loading { ChatLoading().frame(maxWidth: .infinity, minHeight: height) }
            else { firstMessage.frame(maxWidth: .infinity, minHeight: height) }
        } else {
            VStack(spacing: 0) {
                if box.hasOlder {
                    Button(box.loadingOlder ? "Chargement…" : "Voir les échanges plus anciens") { scroll.holdPlace(); Task { await box.showOlder() } }.buttonStyle(.pliWord).font(.pli(12.5, 600)).disabled(box.loadingOlder).chip().padding(.vertical, 8)
                }
                let last = box.timeline.last?.id
                let leaving = outgoing
                // Une fois pour toute la discussion, pas à chaque message.
                let alone = isAlone
                let openers = items.reduce(into: [String]()) { $0.append($1.opens ? $1.id : $0.last ?? $1.id) }
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    row(item, room: room, isAlone: alone, isFirst: i == 0, isLast: item.id == last, height: height)
                        .background { if item.closes { ScrollMark(scroll: scroll, id: openers[i], role: .end) } }
                }
                if loading, items.last?.id != box.timeline.last?.id { ChatLoading().frame(height: 32) }
                departing(leaving, after: items.last?.thread.id, room: room, space: height - 80, isAlone: alone)
                if box.hasFailedBodies {
                    HStack(spacing: 10) { Text("Certains messages ne se chargent pas."); Button("Réessayer") { box.retryConversation() }.buttonStyle(.pliWord).fontWeight(.bold) }.font(.pli(12.5)).chip().padding(.top, 12)
                }
            }
        }
    }

    private func row(_ item: TimelineItem, room: CGFloat, isAlone: Bool, isFirst: Bool, isLast: Bool, height: CGFloat) -> some View {
        let parsed = item.message.map(Reader.body)
        // Seul le dernier message propose la copie, même après un renvoi de code.
        let code = isLast ? item.message.flatMap { box.verificationCode($0) } : nil
        let reserved = code == nil ? 0 : CodeCopy.minimumHeight + 10
        let prepared = parsed == .rich ? pages?.readySize(item.id, width: Bubble.mailWidth(room)) : nil
        // Un e-mail seul dans son sujet, et qui l'affiche lui-même : son titre n'est pas redit au-dessus. Entre personnes, l'étiquette reste.
        let isTitled = item.opens && item.closes && !item.resumes && (parsed == .rich || box.identity?.isService == true) && item.message.map(Reader.showsSubject) == true
        // Le jour, le sujet et l'heure se lisent avec le début de l'e-mail, sans défiler.
        let above: CGFloat = (item.day == nil ? 0 : 42) + (item.id == box.firstUnread ? 42 : 0) + (item.opens ? (isTitled ? 0 : TopicTag.height) + (isFirst ? 0 : Self.gap) : 0) + 10
        return VStack(spacing: 0) {
            if item.opens {
                if !isFirst { Color.clear.frame(height: Self.gap) }
                marks(item)
            }
            if isTitled {} else if item.opens { PlacedTopic(box: box, item: item, scroll: scroll, isAlone: isAlone, onReply: answer(item.thread)) } else { marks(item) }
            if let code {
                CodeCopy(code: code).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
            }
            Bubble(box: box, item: item, parsed: parsed, isGroup: item.isShared, isLast: isLast, space: height - above - 22 - 14 - reserved, room: room, size: textSize, flash: flash, isTitled: isTitled, prepared: prepared) { message, all in
                var reply = box.reply(conversationKey)
                (reply.target, reply.toAll) = (message, all)
                box.setReply(reply, conversationKey)
                write()
            } jump: { id in scroll.show(id); Task { await blink(id) } } hold: { scroll.hold(item.id, folding: $0) } holdFoot: { scroll.holdFoot(item.id) }
                .padding(.top, code != nil ? 8 : isTitled && item.day != nil ? 0 : item.head || item.opens ? 10 : 2)
        }
        .modifier(ShowMessage(scroll: scroll, id: item.id, rich: parsed == .rich, ready: prepared != nil))
    }
    /// Le blanc entre deux sujets.
    private static let gap: CGFloat = 32

    /// Le jour et le début des nouveautés. Ils passent devant le titre d'un sujet qui commence avec eux.
    @ViewBuilder private func marks(_ item: TimelineItem) -> some View {
        if let day = item.day { Text(day.capitalizedFirst).font(.pli(11.5, 600)).foregroundStyle(Theme.muted).chip().padding(.vertical, 10).accessibilityAddTraits(.isHeader) }
        if item.id == box.firstUnread {
            HStack(spacing: 10) {
                Theme.border.frame(height: 1)
                Text("Nouveaux messages").font(.pli(12, 550)).foregroundStyle(Theme.muted).fixedSize().padding(.vertical, 3).background(Theme.chat, in: .rect(cornerRadius: 4))
                Theme.border.frame(height: 1)
            }.padding(.vertical, 10)
        }
    }

    private func answer(_ thread: ThreadSummary) -> (() -> Void)? {
        guard canWrite || box.sorting != nil else { return nil }
        return {
            var reply = box.reply(conversationKey)
            (reply.topic, reply.target) = (.thread(thread.id), nil)
            box.setReply(reply, conversationKey)
            write()
        }
    }

    /// Un message en partance s'écrit déjà sous le titre de son sujet.
    private func departing(_ list: [Pending], after: String?, room: CGFloat, space: CGFloat, isAlone: Bool) -> some View {
        let topics = list.map(topic)
        return ForEach(Array(list.enumerated()), id: \.element.id) { i, pending in
            let thread = topics[i]
            let opens = thread == nil || thread?.id != (i == 0 ? after : topics[i - 1]?.id)
            VStack(spacing: 0) {
                if opens, let thread, !isAlone { TopicTag(box: box, thread: thread, resumes: true, isAlone: false, onReply: answer(thread)) }
                if startsTopic(pending) { NewTopicTag(name: pending.input.subject) }
                PendingBubble(box: box, pending: pending, room: room, space: space, size: textSize, hold: { scroll.hold(pending.id.uuidString, folding: $0) }) { if box.recallToReply(pending.id) { write() } }
                    .background(ScrollMark(scroll: scroll, id: pending.id.uuidString, role: .leaving)).padding(.top, 10)
            }
            .padding(.top, opens && (i > 0 || after != nil) ? Self.gap : 0)
        }
    }
    private func topic(_ pending: Pending) -> ThreadSummary? {
        pending.input.replyToId.flatMap { id in box.current?.threads.first { $0.messages.contains { $0.id == id } } }
    }

    private func startsTopic(_ pending: Pending) -> Bool { pending.input.replyToId == nil }

    private var firstMessage: some View {
        VStack(spacing: 4) {
            Text(kind == .me ? "Ton bloc-notes" : "Premier message").font(.pli(13.5, 700))
            Text(kind == .me ? "Envoie-toi un lien, une idée ou un fichier : il arrivera dans ta boîte." : "Écris à \(box.identity?.title ?? "") : le message partira par e-mail.").font(.pli(12.5)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }.padding(.horizontal, 20).padding(.vertical, 14).frame(maxWidth: 290).background(Theme.background, in: .rect(cornerRadius: 16)).bubbleShadow()
    }

    /* --- Bas de la discussion --- */

    @ViewBuilder private var bottom: some View {
        if box.isElsewhere {
            if let conversation = box.current {
                HStack(spacing: 8) {
                    Button(box.view == "SPAM" ? "Pas un spam" : "Restaurer") { if box.view == "SPAM" { box.notSpam(box.scope(conversation)) } else { box.untrash(box.scope(conversation)) } }
                    Button("Supprimer définitivement…", role: .destructive) { app.askDestroy([conversation]) }
                }.buttonStyle(.pliQuiet).tray()
            }
        } else if canWrite {
            VStack(spacing: 0) {
                if box.isOffline { offline }
                planning
                ReplyBar(box: box, key: conversationKey, focus: focus, size: textSize, scroll: scroll, isAlone: isAlone) { scroll.leave() }.frame(maxWidth: .infinity)
            }
        } else if box.sorting != nil { planning.padding(.bottom, isPlanned ? 8 : 0).frame(maxWidth: .infinity) }
        else { VStack(spacing: 0) { planning; channelBar } }
    }
    /// Écrire reste possible : ce qu'on envoie attend sur ce Mac.
    private var offline: some View {
        Label { Text("Hors connexion. Ta réponse partira au retour du réseau.").lineLimit(1).minimumScaleFactor(0.85) } icon: { Image(systemName: "wifi.slash") }
            .font(.pli(12.5, 550)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).frame(height: 32).sheer(.rect(cornerRadius: 12, style: .continuous), plain: Theme.fill).padding(.horizontal, 16).padding(.top, 8).frame(maxWidth: 1000)
    }
    private var isPlanned: Bool { box.current.map { !box.todos(of: $0).isEmpty } == true }
    @ViewBuilder private var planning: some View {
        if let conversation = box.current, !box.isElsewhere { let list = box.todos(of: conversation); if !list.isEmpty { TodoBar(box: box, list: list) } }
    }

    /// Une newsletter ne se lit pas comme une conversation : on propose les gestes utiles à la place du clavier.
    private var channelBar: some View {
        // À l'étroit, les icônes seules : leur nom reste dans l'infobulle et pour VoiceOver.
        ViewThatFits(in: .horizontal) { channelButtons.fixedSize().tray(); channelButtons.labelStyle(.iconOnly).tray() }
            // Rangés à gauche : « Archiver » est au même endroit d'une newsletter à l'autre, quels que soient les boutons qui suivent.
            .frame(maxWidth: 968, alignment: .leading).padding(.horizontal, 16).frame(maxWidth: .infinity)
    }
    private var channelButtons: some View {
        HStack(spacing: 4) {
            if let conversation = box.current, box.scope(conversation).contains(where: \.inInbox) { Button("Archiver", systemImage: "archivebox") { box.dismiss([conversation], .archive) }.tip("Archiver (E)") }
            if let conversation = box.current, !isPlanned { Button("À faire", systemImage: "checklist") { app.plan([conversation]) }.tip("À faire (T)") }
            if let found = unsubscribe, let leave = found.unsubscribe { Button("Se désabonner…", systemImage: "bell.slash") { app.askLeave(leave, box.identity?.title ?? "ce canal", from: box.sender(of: found.meta)) }.tip("Se désabonner…") }
            if let sender = box.identity?.people.first { Button("Créer une règle…", systemImage: "wand.and.stars") { app.rule(for: sender) }.tip("Ranger tout seul les e-mails de cet expéditeur") }
            Button("Répondre", systemImage: "arrowshape.turn.up.left") { write() }.tip("Répondre")
        }.buttonStyle(.pliQuiet)
    }
    private var unsubscribe: Message? {
        let sender = box.identity?.people.first?.email
        return box.timeline.last { $0.message?.unsubscribe != nil && $0.meta.from.email == sender }?.message
    }
}

/// WebKit mesure la page à sa vraie largeur, en place. Montrer ensemble la date,
/// le sujet et la bulle, dès cette première mesure. Le texte simple est déjà prêt.
private struct ShowMessage: ViewModifier {
    let scroll: ChatScroll
    let id: String
    let rich: Bool
    @State var ready: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if rich {
            content.opacity(ready ? 1 : 0).allowsHitTesting(ready).accessibilityHidden(!ready)
                // Le repère existe dès le départ, même si WebKit n’a pas fini.
                .background(ScrollMark(scroll: scroll, id: id))
                .overlay { if !ready { ChatLoading() } }
                .onPreferenceChange(MailMeasured.self) { measured in
                    guard measured, !ready else { return }
                    scroll.settle()
                    ready = true
                }
                .task(id: ready) {
                    guard !ready else { return }
                    // Si les images tardent, garder l'accès au sujet et aux pièces jointes.
                    try? await Task.sleep(for: .seconds(1))
                    if !Task.isCancelled { ready = true }
                }
        } else {
            content.background(ScrollMark(scroll: scroll, id: id))
        }
    }
}

/// Ne retarder que l'indicateur, jamais le contenu déjà disponible sur le Mac.
struct ChatLoading: View {
    @State private var visible = false
    var body: some View {
        Color.clear.frame(width: 18, height: 18)
            .overlay {
                if visible { ProgressView().controlSize(.small).accessibilityLabel("Chargement des messages") }
            }
            .task {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                if !Task.isCancelled { visible = true }
            }
            .onDisappear { visible = false }
    }
}
