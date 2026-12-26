import PliKit
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    @Environment(AppModel.self) private var app
    private var textSize: Double { Look.shared.textSize }
    var box: Mailbox
    var conversationKey: String
    @State private var scroll = ChatScroll()
    @State private var writing = false
    @State private var focus = 0
    @State private var dropping = false
    @State private var flash: String?
    @State private var peek: Any?
    /// À l'étroit, le nom passe avant : les libellés restent dans le menu et sous la touche L.
    @State private var isTight = false
    private var reminder: Reminder? { box.current.flatMap(box.reminder) }

    private var kind: ConversationKind { box.identity?.kind ?? .person }
    /// Pendant le tri, le champ ne s'ouvre qu'une fois « Répondre » choisi.
    private var canWrite: Bool { !box.isElsewhere && (kind != .channel && box.sorting == nil || writing || !box.replyText(conversationKey).isEmpty || !box.reply(conversationKey).files.isEmpty) }
    /// Un seul sujet : rien à séparer.
    private var isAlone: Bool { Set(box.displayTimeline.map(\.thread.id) + outgoing.compactMap { topic($0)?.id }).count < 2 }
    private var outgoing: [Pending] { box.outbox.filter { $0.key == conversationKey && $0.input.reaction == nil } }

    var body: some View {
        VStack(spacing: 0) {
            // La bande du titre reste pleine : les messages passent dessous sans la brouiller.
            Theme.border.frame(height: 1)
            messages
            bottom.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { app.footing = $0 }.background { Theme.background.ignoresSafeArea() }.overlay(alignment: .top) { Theme.border.frame(height: 1) }
        }
        .background { Backdrop(seed: conversationKey).ignoresSafeArea() }
        .overlay { if dropping { dropHint } }
        .overlay(alignment: .top) {
            GeometryReader { area in
                let band = area.safeAreaInsets.top
                heading.padding(.leading, app.isSingle || box.sorting != nil ? 128 : 16).padding(.trailing, headingEnd).frame(width: area.size.width, height: band, alignment: .leading).background(Theme.background).offset(y: -band)
            }
        }
        .onDrop(of: canWrite ? [.fileURL] : [], isTargeted: $dropping, perform: drop)
        .onGeometryChange(for: Bool.self) { $0.size.width < 460 } action: { isTight = $0 }
        .toolbar { toolbar }
        .onAppear {
            scroll.start(at: box.aim)
            scroll.firstNew = box.firstUnread
            scroll.onEnd = { box.reachEnd() }
            peek = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in MainActor.assumeIsolated { opens(event) } ? nil : event }
        }
        .onDisappear { peek.map(NSEvent.removeMonitor); peek = nil }
        .onChange(of: isAlone, initial: true) { _, alone in scroll.rest = alone ? 8 : 0; scroll.settle() }
        .onChange(of: box.firstUnread) { _, id in scroll.firstNew = id; scroll.settle() }
        .onChange(of: app.focusReply) { write() }
        .onChange(of: app.focusList) { if box.sorting != nil { writing = false } }
        .onChange(of: app.placeShown.count) {
            let place = app.placeShown
            guard let goal = place.message.map({ box.reach(message: $0, in: place.thread) }) ?? box.reach(place.thread) else { return }
            scroll.show(goal)
            Task { await blink(goal) }
        }
        .onChange(of: outgoing.count) { old, now in if now > old { scroll.toBottom() } }
        .task(id: box.aim.flatMap { id in box.timeline.first { $0.id == id }?.message?.id }) {
            if let aim = box.aim, box.timeline.contains(where: { $0.id == aim && $0.message != nil }) { await blink(aim) }
        }
    }

    /// Avec qui on parle, dans la bande du titre. Les boutons de la barre d'outils occupent la droite.
    private var heading: some View {
        HStack(spacing: 10) {
            Avatar(kind: kind, people: box.identity?.people ?? [], isService: box.identity?.isService ?? false, size: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(box.identity?.title ?? "").font(.pli(14, 700))
                Text(subtitle).font(.pli(11.5)).foregroundStyle(Theme.muted)
            }.lineLimit(1)
        }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private var subtitle: String {
        switch kind {
        case .group: "\((box.identity?.people.count ?? 0) + 1) participants"
        case .me: "Les messages que tu t’envoies"
        default: box.identity?.people.first?.email ?? ""
        }
    }

    /// Espace ouvre en grand le message sous la souris, comme Coup d'œil. Dans un texte commencé, c'est une espace ; la carte ouverte se referme de la même touche.
    private func opens(_ event: NSEvent) -> Bool {
        guard event.isBareSpace, app.isFront, !app.isCovered, !app.showsFilters, app.question == nil, box.openKey == conversationKey else { return false }
        if let field = event.window?.firstResponder as? NSTextView, field.isEditable, !field.string.isEmpty || field.hasMarkedText() { return false }
        if let file = Files.pointed { if !event.isARepeat { file.show() }; return true }
        guard let id = scroll.pointed(besides: app.panel == nil ? 0 : SideView.width), let message = box.displayTimeline.first(where: { $0.id == id })?.message else { return false }
        if !event.isARepeat { app.view(message) }
        return true
    }
    private func write() {
        guard !box.isElsewhere else { return }
        writing = true
        Task { focus += 1 }
    }
    private func blink(_ id: String) async {
        try? await Task.sleep(for: .milliseconds(300))
        flash = id
        try? await Task.sleep(for: .milliseconds(450))
        flash = nil
    }
    private func drop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                let files = LocalFile.read([url])
                Task { @MainActor in if files.isEmpty { box.say(LocalFile.refused) } else { box.addFiles(files, conversationKey) } }
            }
        }
        write()
        return true
    }
    private var dropHint: some View {
        RoundedRectangle(cornerRadius: 16).fill(Theme.background.opacity(0.94)).strokeBorder(Theme.primary, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            .overlay { Label("Dépose tes fichiers pour les joindre", systemImage: "paperclip").font(.pli(16, 700)) }.padding(10).allowsHitTesting(false)
    }

    /* --- Barre d'outils --- */

    /// La place des boutons à droite du nom. Le tri en montre deux ou trois de moins : ses gestes sont en bas.
    private var headingEnd: CGFloat {
        let all: CGFloat = isTight ? 218 : 290
        return all - (canArchive && box.sorting == nil ? 0 : 36) - (box.sorting == nil ? 0 : isTight ? 36 : 72)
    }
    private var canArchive: Bool { box.current.map { !box.isElsewhere && box.scope($0).contains(where: \.inInbox) } == true }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        // Sans ce ressort, les boutons se collent au nom dès que la barre latérale n'a plus sa colonne.
        if #available(macOS 26, *) { ToolbarSpacer(.flexible, placement: .primaryAction) }
        ToolbarItemGroup(placement: .primaryAction) {
            // Barre du haut : elle passe au-dessus du voile d'une carte ouverte, on l'éteint donc avec le reste.
            let covered = app.isCovered, isSorting = box.sorting != nil
            if let conversation = box.current {
                let threads = box.scope(conversation)
                if canArchive, !isSorting { Button("Archiver", systemImage: "archivebox") { box.dismiss([conversation], .archive) }.help("Archiver (E)").disabled(covered) }
                if !box.isElsewhere, !isSorting {
                    Button("Me le rappeler", systemImage: reminder == nil ? "clock" : "clock.fill") { app.remind([conversation]) }.help(reminder == nil ? "Me le rappeler plus tard (B)" : "Modifier le rappel (B)").disabled(covered)
                }
                if !box.isElsewhere, !isTight, !isSorting { Button("À faire", systemImage: "checklist") { app.plan(conversation) }.help("À faire (T)").disabled(covered) }
                if !threads.isEmpty, !box.isElsewhere, !isTight { Button("Libellés", systemImage: "tag") { app.label([conversation]) }.help("Libellés (L)").disabled(covered) }
                Menu("Autres actions", systemImage: "ellipsis.circle") { EntryList(groups: app.entries([conversation])) }.menuIndicator(.hidden).help("Autres actions").disabled(covered)
            }
            filesButton.disabled(covered)
            Button("Infos", systemImage: app.panel == .info ? "info.circle.fill" : "info.circle") { app.toggle(.info) }.help("Infos et sujets (⌘I)").disabled(covered)
        }
    }

    /// Le nombre dit s'il y a quelque chose à chercher avant même d'ouvrir le volet.
    private var filesButton: some View {
        let count = box.pieces.shown.count
        // Tant que des messages plus anciens restent à lire, ce nombre n'est qu'un début.
        let partial = box.pieces.isKnown ? box.pieces.hasMore : box.hasOlder
        return Button { app.toggle(.files) } label: {
            HStack(spacing: 3) {
                Image(systemName: "paperclip").font(.system(size: 15, weight: app.panel == .files ? .bold : .regular))
                if count > 0 { Text(count > 99 ? "99+" : partial ? "\(count)+" : "\(count)").font(.pli(12, 650)).monospacedDigit() }
            }.padding(.horizontal, 5).foregroundStyle(app.panel == .files ? Theme.foreground : Theme.muted)
        }
        // Avec un nombre à côté du trombone, macOS lui dessinait un cadre que les autres n'ont pas.
        .buttonStyle(.borderless)
        .help("Pièces jointes (⇧⌘I)").accessibilityLabel(count == 0 ? "Pièces jointes" : plural(count, "pièce jointe", "pièces jointes"))
        .accessibilityAddTraits(app.panel == .files ? .isSelected : [])
    }

    /* --- Messages --- */

    private var messages: some View {
        // Mesurer avant de composer le texte, dès la première image de la discussion.
        GeometryReader { area in
            let room = max(80, min(area.size.width, 1016) - 36 - 28)
            if box.openKey == conversationKey {
                ScrollView {
                    content(room: room, height: max(0, area.size.height - 24))
                        .frame(maxWidth: 980).padding(.horizontal, 18).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .bottom)
                        .background(ScrollMark(scroll: scroll))
                }
            }
        }
        .overlay(alignment: .top) {
            FloatingTopic(box: box, scroll: scroll, isAlone: isAlone, onReply: answer)
        }
        .overlay(alignment: .bottomTrailing) {
            Button { scroll.toBottom() } label: { Image(systemName: "arrow.down").font(.system(size: 14, weight: .semibold)).frame(width: 36, height: 36).background(Theme.background, in: .circle).shadow(color: .black.opacity(0.18), radius: 5, y: 2) }
                .buttonStyle(.plain).help("Aller au dernier message").accessibilityLabel("Aller au dernier message").padding(16)
                .opacity(scroll.isAway ? 1 : 0).disabled(!scroll.isAway).animation(.easeOut(duration: 0.15), value: scroll.isAway)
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
                    Button(box.loadingOlder ? "Chargement…" : "Voir les échanges plus anciens") { scroll.holdPlace(); Task { await box.showOlder() } }.buttonStyle(.plain).font(.pli(12.5, 600)).disabled(box.loadingOlder).chip().padding(.vertical, 8)
                }
                let last = box.timeline.last?.id
                let leaving = outgoing
                let next = leaving.first.flatMap(topic)?.id
                // Une fois pour toute la discussion, pas à chaque message.
                let alone = isAlone
                let openers = items.reduce(into: [String]()) { $0.append($1.opens ? $1.id : $0.last ?? $1.id) }
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    row(item, room: room, isAlone: alone, isFirst: i == 0, isLast: item.id == last, closes: item.closes && !(i == items.count - 1 && next == item.thread.id), height: height)
                        .background { if item.closes { ScrollMark(scroll: scroll, id: openers[i], role: .end) } }
                }
                if loading, items.last?.id != box.timeline.last?.id { ChatLoading().frame(height: 32) }
                departing(leaving, after: items.last?.thread.id, room: room, isAlone: alone)
                if box.hasFailedBodies {
                    HStack(spacing: 10) { Text("Certains messages ne se chargent pas."); Button("Réessayer") { box.retryConversation() }.buttonStyle(.plain).fontWeight(.bold) }.font(.pli(12.5)).chip().padding(.top, 12)
                }
            }
        }
    }

    private func row(_ item: TimelineItem, room: CGFloat, isAlone: Bool, isFirst: Bool, isLast: Bool, closes: Bool, height: CGFloat) -> some View {
        let parsed = item.message.map(Reader.body)
        // Le jour, le sujet et l'heure se lisent avec le début de l'e-mail, sans défiler.
        let above: CGFloat = (item.day == nil ? 0 : 42) + (item.id == box.firstUnread ? 42 : 0) + (item.opens ? (isAlone ? TopicTag.height : TopicBand.height(resumes: item.resumes)) + (isFirst ? 0 : Self.gap) : 0) + 10
        return VStack(spacing: 0) {
            if item.opens {
                if !isFirst { Color.clear.frame(height: Self.gap) }
                marks(item)
            }
            VStack(spacing: 0) {
                if item.opens {
                    if isAlone { PlacedTopic(box: box, item: item, scroll: scroll, onReply: answer(item.thread)) }
                    else { TopicBand(box: box, thread: item.thread, resumes: item.resumes, onReply: answer(item.thread)).background(ScrollMark(scroll: scroll, id: item.id, role: .band)).padding(.horizontal, -Chapter.overhang) }
                } else { marks(item) }
                Bubble(box: box, item: item, parsed: parsed, isGroup: item.isShared, isLast: isLast, space: height - above - 22 - 14, room: room, size: textSize, isFlashing: flash == item.id) { message, all in
                    var reply = box.reply(conversationKey)
                    (reply.target, reply.toAll) = (message, all)
                    box.setReply(reply, conversationKey)
                    write()
                } jump: { id in scroll.show(id); Task { await blink(id) } }
                    .padding(.top, item.head || item.opens ? 10 : 2)
            }
            .modifier(Chapter(hue: isAlone ? nil : box.hues[item.thread.id], opens: item.opens, closes: closes))
        }
        .modifier(ShowMessage(scroll: scroll, id: item.id, rich: parsed == .rich))
    }
    /// Le blanc entre deux sujets.
    private static let gap: CGFloat = 26

    /// Le jour et le début des nouveautés. Ils passent devant le titre d'un sujet qui commence avec eux.
    @ViewBuilder private func marks(_ item: TimelineItem) -> some View {
        if let day = item.day { Text(day.prefix(1).uppercased() + day.dropFirst()).font(.pli(11.5, 600)).foregroundStyle(Theme.muted).chip().padding(.vertical, 10).accessibilityAddTraits(.isHeader) }
        if item.id == box.firstUnread {
            HStack(spacing: 10) {
                Theme.primary.opacity(0.35).frame(height: 1)
                Text("Nouveaux messages").font(.pli(12, 700)).foregroundStyle(Theme.onSignal).fixedSize().padding(.horizontal, 11).padding(.vertical, 3).background(Theme.signal, in: .capsule)
                Theme.primary.opacity(0.35).frame(height: 1)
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

    /// Un message en partance s'écrit déjà dans le cadre de son sujet.
    private func departing(_ list: [Pending], after: String?, room: CGFloat, isAlone: Bool) -> some View {
        let topics = list.map(topic)
        return ForEach(Array(list.enumerated()), id: \.element.id) { i, pending in
            let thread = topics[i]
            let opens = i == 0 ? thread?.id != after || thread == nil : thread?.id != topics[i - 1]?.id
            let closes = i == list.count - 1 || topics[i + 1]?.id != thread?.id
            VStack(spacing: 0) {
                if opens, let thread, !isAlone { TopicBand(box: box, thread: thread, resumes: true, onReply: answer(thread)).padding(.horizontal, -Chapter.overhang) }
                PendingBubble(box: box, pending: pending, room: room, size: textSize) { if box.recallToReply(pending.id) { write() } }.padding(.top, 10)
            }
            .modifier(Chapter(hue: isAlone ? nil : thread.flatMap { box.hues[$0.id] }, opens: opens, closes: closes))
            .padding(.top, opens && (i > 0 || after != nil) ? Self.gap : 0)
        }
    }
    private func topic(_ pending: Pending) -> ThreadSummary? {
        pending.input.replyToId.flatMap { id in box.current?.threads.first { $0.messages.contains { $0.id == id } } }
    }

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
                bar {
                    Button(box.view == "SPAM" ? "Pas un spam" : "Restaurer") { if box.view == "SPAM" { box.notSpam(box.scope(conversation)) } else { box.untrash(box.scope(conversation)) } }
                    Button("Supprimer définitivement…", role: .destructive) { app.askDestroy([conversation]) }.buttonStyle(.pliQuiet)
                }
            }
        } else if canWrite {
            VStack(spacing: 0) {
                reminding
                planning
                if let conversation = box.current, let draft = box.draft(for: conversation) ?? box.draft(key: conversationKey) { DraftBar(draft: draft) }
                ReplyBar(box: box, key: conversationKey, focus: focus, size: textSize) { scroll.toBottom() }.frame(maxWidth: .infinity)
            }
        } else if box.sorting != nil { VStack(spacing: 0) { reminding; planning }.padding(.bottom, reminder == nil && !isPlanned ? 0 : 8).frame(maxWidth: .infinity) }
        else { VStack(spacing: 0) { reminding; planning; channelBar } }
    }
    @ViewBuilder private var reminding: some View {
        if let conversation = box.current, let reminder { ReminderBar(box: box, conversation: conversation, reminder: reminder) }
    }
    private var isPlanned: Bool { box.current.map { !box.todos(of: $0).isEmpty } == true }
    @ViewBuilder private var planning: some View {
        if let conversation = box.current, !box.isElsewhere { let list = box.todos(of: conversation); if !list.isEmpty { TodoBar(box: box, list: list) } }
    }
    private func bar(@ViewBuilder _ content: () -> some View) -> some View { HStack(spacing: 8, content: content).buttonStyle(.pli).padding(.vertical, 10).frame(maxWidth: .infinity) }

    /// Une newsletter ne se lit pas comme une conversation : on propose les gestes utiles à la place du clavier.
    private var channelBar: some View {
        // À l'étroit, les icônes seules : leur nom reste dans l'infobulle et pour VoiceOver.
        ViewThatFits(in: .horizontal) { channelButtons.fixedSize(); channelButtons.labelStyle(.iconOnly) }.frame(maxWidth: .infinity)
    }
    private var channelButtons: some View {
        HStack(spacing: 4) {
            if let conversation = box.current, box.scope(conversation).contains(where: \.inInbox) { Button("Archiver", systemImage: "archivebox") { box.dismiss([conversation], .archive) }.buttonStyle(.pli).help("Archiver (E)") }
            if let leave = unsubscribe { Button("Se désabonner…", systemImage: "bell.slash") { askLeave(leave) }.help("Se désabonner…") }
            if let sender = box.identity?.people.first { Button("Créer une règle…", systemImage: "wand.and.stars") { app.rule(for: sender) }.help("Ranger tout seul les e-mails de cet expéditeur") }
            Button("Répondre", systemImage: "arrowshape.turn.up.left") { write() }.help("Répondre")
        }.buttonStyle(.pliQuiet).padding(.vertical, 10)
    }
    private var unsubscribe: Unsubscribe? {
        let sender = box.identity?.people.first?.email
        return box.timeline.last { $0.message?.unsubscribe != nil && $0.meta.from.email == sender }?.message?.unsubscribe
    }
    private func askLeave(_ leave: Unsubscribe) {
        let name = box.identity?.title ?? "ce canal"
        if let url = leave.url.flatMap(URL.init(string:)) {
            app.ask("Se désabonner de \(name) ?", "La page de désabonnement de l’expéditeur va s’ouvrir dans ton navigateur (\(url.host() ?? "")).", "Ouvrir la page", destructive: false) { NSWorkspace.shared.open(url) }
        } else if let mailto = leave.mailto {
            // L'expéditeur choisit ce texte, et il part à mon nom : il se lit avant.
            let mail = Mailbox.unsubscribing(mailto)
            app.ask("Se désabonner de \(name) ?", "Cet e-mail partira de ton adresse à \(mail?.to.first?.email ?? "l’expéditeur").\n\nObjet : \(mail?.subject ?? "")\nTexte : \((mail?.text ?? "").prefix(300))", "Envoyer la demande", destructive: false) { Task { await box.unsubscribe(mailto: mailto) } }
        }
    }
}

/// Un brouillon commencé ici ou dans Gmail attend sa suite, sans qu'on aille le chercher dans son dossier.
private struct DraftBar: View {
    @Environment(AppModel.self) private var app
    var draft: DraftSummary
    @State private var busy = false
    var body: some View {
        let bare = stripSubjectPrefix(draft.message.subject)
        HStack {
            (Text("Brouillon : ").fontWeight(.semibold).foregroundStyle(Theme.destructive) + Text(draft.message.snippet.isEmpty ? (bare.isEmpty ? "vide" : bare) : draft.message.snippet)).font(.pli(12.5)).lineLimit(1)
            Spacer()
            Button(busy ? "Ouverture…" : "Reprendre") { busy = true; Task { await app.resume(draft); busy = false } }.buttonStyle(.plain).font(.pli(12.5, 700)).disabled(busy)
        }.padding(.horizontal, 12).frame(height: 32).background(Theme.fill, in: .rect(cornerRadius: 10)).padding(.horizontal, 16).padding(.top, 8).frame(maxWidth: 1000)
    }
}

/// WebKit mesure la page à sa vraie largeur, en place. Montrer ensemble la date,
/// le sujet et la bulle, dès cette première mesure. Le texte simple est déjà prêt.
private struct ShowMessage: ViewModifier {
    let scroll: ChatScroll
    let id: String
    let rich: Bool
    @State private var ready = false

    @ViewBuilder func body(content: Content) -> some View {
        if rich {
            content.opacity(ready ? 1 : 0).allowsHitTesting(ready).accessibilityHidden(!ready)
                .background { if ready { ScrollMark(scroll: scroll, id: id) } }
                .overlay { if !ready { ChatLoading() } }
                .onPreferenceChange(MailMeasured.self) { if $0 { ready = true } }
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
private struct ChatLoading: View {
    @State private var visible = false
    var body: some View {
        ProgressView().controlSize(.small).accessibilityLabel("Chargement des messages")
            .opacity(visible ? 1 : 0)
            .task {
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { visible = true }
            }
    }
}
