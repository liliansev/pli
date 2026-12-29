import PliKit
import SwiftUI

/// Le champ de réponse d'une discussion : ce qu'on écrit, et en dessous de quoi le compléter et l'envoyer.
struct ReplyBar: View {
    var box: Mailbox
    var key: String
    var focus: Int
    var size: CGFloat
    var scroll: ChatScroll
    /// Un seul sujet à l'écran.
    var isAlone = false
    var onSent: () -> Void
    @Environment(AppModel.self) private var app
    @State private var field: WritingField.Field?
    @State private var opening = false
    @State private var picksDay = false
    /// Le clavier est dans le message, ou dans l'objet d'un nouveau sujet.
    @State private var isTyping = false
    @FocusState private var isNaming: Bool
    /// Chaque incrément rend le clavier au message.
    @State private var turn = 0

    /// Du plus large au plus étroit. `tight` : les petits boutons n'ont plus que leur icône, mais le jaune dit encore tout ce qu'il fait.
    private enum Room { case full, short, tight, icons; var isBare: Bool { self == .tight || self == .icons } }
    private var isSorting: Bool { box.sorting != nil }

    var body: some View {
        let reply = box.reply(key)
        let text = Binding { box.replyText(key) } set: { box.setReplyText($0, key) }
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let target = reply.target { quoted(target, all: reply.toAll) } else if isNew(reply) { heading }
            detour
            WritingField(text: text, placeholder: reply.target == nil && isNew(reply) ? "Écrire ton message…" : "Répondre…", size: size, maxHeight: 190, minLines: 3, inset: NSSize(width: 0, height: 8), enterSends: box.preferences.enterSends, focus: turn, label: "Écrire un message", owner: key) {
                box.attach($0, key)
            } onSend: { other in send(archiving: !other) } onEscape: { leave() } onReady: { ready in Task { field = ready } } onKeys: { isTyping = $0 }
            .padding(.horizontal, 15).padding(.top, 3)
            if !reply.files.isEmpty {
                FileChips(names: reply.files.map { ($0.id.uuidString, $0.name, $0.mime, $0.data.count) }, tint: Theme.background) { id in update { $0.files.removeAll { $0.id.uuidString == id } } }.padding(.horizontal, 12).padding(.bottom, 6)
            }
            ViewThatFits(in: .horizontal) { tools(reply, .full); tools(reply, .short); tools(reply, .tight); tools(reply, .icons) }.padding(.horizontal, 6).padding(.bottom, 6)
        }
        // Un clic n'importe où dans le cadre, et on écrit.
        .background { Color.clear.contentShape(shape).onTapGesture { field?.window?.makeFirstResponder(field) } }
        .sheer(shape, plain: Theme.fill)
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 12).frame(maxWidth: 1000)
        // Un sujet commence par son objet, tant qu'il est vide.
        .onChange(of: focus) { let reply = box.reply(key); if reply.target == nil, isNew(reply), reply.subject.isEmpty { isNaming = true } else { turn += 1 } }
        .onChange(of: isTyping || isNaming) { _, has in if has { app.writingIn = key } else { rest() } }
        .onDisappear {
            rest()
            // Laissée sans rien écrire, la cloche ne suit rien.
            if box.reply(key).follow != nil, !hasBegun(box.reply(key)) { update { $0.follow = nil } }
        }
        .picksFollow(box, $picksDay, follow) { turn += 1 }
    }
    private var follow: Binding<Date?> { Binding { box.reply(key).follow } set: { date in update { $0.follow = date } } }
    private func rest() { if app.writingIn == key { app.writingIn = nil } }
    /// Échap retire d'abord la citation, puis rend le clavier.
    private func leave() {
        if box.reply(key).target != nil { update { $0.target = nil } }
        else if app.isSingle, !isSorting { box.close() }
        else { app.focusList += 1 }
    }

    /// Quelque chose est commencé : la suite est d'envoyer, pas de ranger.
    private func hasBegun(_ reply: Reply) -> Bool { !box.replyText(key).allSatisfy(\.isWhitespace) || !reply.files.isEmpty || reply.target != nil || isNew(reply) }

    private func tools(_ reply: Reply, _ room: Room) -> some View {
        let begun = hasBegun(reply) || app.justSent == key, open = isSorting || begun || box.openKey != key ? nil : box.current
        let plans = open.map { box.todos(of: $0).isEmpty } == true, shelves = open != nil && box.canArchive
        return HStack(spacing: 2) {
            IconButton(title: "Joindre un fichier", symbol: "paperclip", size: 32) { Task { box.attach(await LocalFile.choose(for: key), key) } }
            EmojiButton(size: 32) { field }
            // Il faut un message pour en attendre la réponse, et quelqu'un d'autre pour la donner.
            if key != "self", hasBegun(reply) || reply.follow != nil { FollowButton(box: box, date: follow, picks: $picksDay, isBare: room.isBare) }
            if begun, reply.target == nil, !isNew(reply), goesElsewhere { topic.padding(.leading, 4) }
            if let draft { resume(draft, room).padding(.leading, 4) }
            Spacer(minLength: 8)
            // Tant qu'on lit, ce qui range la discussion. Dès qu'on écrit, de quoi envoyer.
            if let open, plans || shelves {
                HStack(spacing: 6) {
                    if plans { gesture("À faire", "checklist", "T", room) { app.plan([open]) } }
                    if shelves { let ends = box.endsTodo(open); gesture(ends ? "Archiver et cocher" : "Archiver", "archivebox", "E", room, tip: ends ? "Archiver et cocher la tâche" : plans ? nil : "Archiver, la tâche reste dans À faire") { box.dismiss([open], .archive) } }
                }.padding(.trailing, 4)
            } else {
                sending(begun, room)
            }
        }.frame(minHeight: 34)
    }
    /// Envoyer range aussi la discussion, comme pendant le tri, et le bouton le dit. À côté, de quoi envoyer sans la ranger.
    /// Une tâche à cocher y attend, ou elle n'est pas dans Inbox : envoyer, et rien d'autre.
    /// Suivi, il n'y a plus qu'un bouton : attendre une réponse, c'est ne plus garder la discussion sous les yeux.
    private func sending(_ begun: Bool, _ room: Room) -> some View {
        let chooses = begun && box.canArchive(replying: key), archives = chooses || isSorting && !box.staysAfterReply
        let ready = box.canSend(key), onEnter = box.preferences.enterSends, open = chooses ? box.current : nil
        let follows = box.reply(key).follow.flatMap { FollowButton.day($0, now: box.clock()) }
        let help: String? = follows.map { "Envoyer\(archives ? ", archiver" : "") et suivre : sans réponse, il revient \(Dates.moment($0, now: box.clock()))" } ?? open.flatMap { box.endsTodo($0) ? "Envoyer, archiver et cocher la tâche" : box.todos(of: $0).isEmpty ? nil : "Envoyer et archiver, la tâche reste dans À faire" }
        return HStack(spacing: 6) {
            if chooses, follows == nil {
                Button { if app.justSent == nil { send(archiving: false) } } label: {
                    face("paperplane", room.isBare ? nil : "Envoyer") { if room == .full { Text(onEnter ? "⌘↩" : "⇧⌘↩").font(.pli(11.5, 600)).foregroundStyle(Theme.muted).accessibilityHidden(true) } }
                }.buttonStyle(.pliTouch(9)).disabled(!ready).tip("Envoyer, la discussion reste dans Inbox (\(onEnter ? "⌘↩" : "⇧⌘↩"))").accessibilityLabel("Envoyer, la discussion reste dans Inbox")
            }
            SendButton(enabled: ready, archives: archives, follows: follows != nil, room: !begun && !isSorting || room == .icons ? .icon : room == .full ? .full : archives || follows != nil ? .title : .icon, key: onEnter ? "↩" : "⌘↩", help: help,
                       other: chooses && follows != nil ? "Envoyer et suivre, sans archiver (\(onEnter ? "⌘↩" : "⇧⌘↩"))" : nil, from: box.notable(box.sender(key))) { if app.justSent == nil { send(archiving: true) } }
        }
    }
    private func gesture(_ title: String, _ symbol: String, _ letter: String, _ room: Room, tip: String? = nil, _ run: @escaping () -> Void) -> some View {
        Button { if app.justSent == nil { run() } } label: {
            face(symbol, room.isBare ? nil : title) {
                // Dans le champ, une lettre s'écrit.
                if room == .full, !isTyping { Text(letter).font(.pli(11.5, 600)).foregroundStyle(Theme.muted).accessibilityHidden(true) }
            }
        }.buttonStyle(.pliTouch(9)).tip("\(tip ?? title) (\(letter))").accessibilityLabel(tip ?? title)
    }
    private func face(_ symbol: String, _ title: String?, @ViewBuilder _ more: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
            if let title { Text(title).font(.pli(12.5, 600)) }
            more()
        }.lineLimit(1).fixedSize().padding(.horizontal, 10).frame(height: 28).background(Theme.background, in: .rect(cornerRadius: 9, style: .continuous)).contentShape(.rect)
    }

    /// L'expéditeur demande qu'on lui réponde ailleurs. C'est courant, et c'est aussi comme ça qu'on détourne une réponse : autant le voir.
    @ViewBuilder private var detour: some View {
        let list = box.detour(key).map(\.email)
        if !list.isEmpty {
            (Text("La réponse ira à ") + Text(list.joined(separator: ", ")).fontWeight(.semibold).foregroundStyle(Theme.foreground) + Text(", pas à l’adresse de l’expéditeur."))
                .font(.pli(12)).foregroundStyle(Theme.muted).lineLimit(2).padding(.horizontal, 15).padding(.top, 10).textSelection(.enabled)
        } else if let one = box.onlyReader(key) {
            (Text("La réponse ira à ") + Text(displayName(one)).fontWeight(.semibold).foregroundStyle(Theme.foreground) + Text(" seulement, comme le dernier message."))
                .font(.pli(12)).foregroundStyle(Theme.muted).lineLimit(2).padding(.horizontal, 15).padding(.top, 10)
        }
    }

    private func update(_ change: (inout Reply) -> Void) {
        var next = box.reply(key)
        change(&next)
        box.setReply(next, key)
    }
    private func send(archiving: Bool) {
        guard box.canSend(key) else { return }
        if let early = LocalFile.stillReading(for: key) { box.say(early); return }
        app.sent(from: key)
        Task {
            await box.sendReply(key, archiving: archiving)
            onSent()
            // Toujours là pendant le tri : une tâche attend. Le clavier revient aux gestes, qui savent la cocher. Rangée, il passe à la suivante.
            if box.sorting?.at == key ? !box.canSend(key) : box.sorting == nil && box.openKey != key { app.focusList += 1 }
        }
    }

    private func quoted(_ message: Message, all: Bool) -> some View {
        let readers = box.readers(of: message, all: all).map(firstName)
        return HStack(spacing: 10) {
            Capsule().fill(Theme.primary).frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text("Réponse à \(box.mine.wrote(message.meta) ? "ton message" : displayName(message.from))\(all ? "" : ", en privé")\(readers.isEmpty ? "" : ", avec \(readers.joined(separator: ", "))")").font(.pli(12.5, 600))
                Text(message.snippet).font(.pli(12.5)).foregroundStyle(Theme.muted)
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            IconButton(title: "Annuler la réponse", symbol: "xmark") { update { $0.target = nil } }
        }.fixedSize(horizontal: false, vertical: true).padding(.leading, 15).padding(.trailing, 8).padding(.top, 10)
    }

    /* --- Le brouillon --- */

    /// Commencé ici ou dans Gmail, il attend sa suite.
    private var draft: DraftSummary? {
        guard box.openKey == key else { return nil }
        return box.current.flatMap { box.draft(for: $0) } ?? box.draft(key: key)
    }
    private func resume(_ draft: DraftSummary, _ room: Room) -> some View {
        let bare = stripSubjectPrefix(draft.message.subject), text = draft.message.snippet.isEmpty ? bare : draft.message.snippet
        return Button { opening = true; Task { await app.resume(draft); opening = false } } label: {
            face("doc.text", room.isBare ? nil : opening ? "Ouverture…" : room == .full ? "Reprendre le brouillon" : "Brouillon")
        }
        .buttonStyle(.pliTouch(9)).disabled(opening).tip(text.isEmpty ? "Reprendre ton brouillon" : "Ton brouillon : « \(text) »").accessibilityLabel("Reprendre le brouillon").accessibilityValue(text)
    }

    /* --- Le sujet --- */

    private var threads: [ThreadSummary] { box.openKey == key ? box.current?.threads ?? [] : [] }
    /// Rien à quoi répondre, ou l'envie de parler d'autre chose : le message a besoin d'un objet.
    private func isNew(_ reply: Reply) -> Bool { reply.topic == .new || box.openKey == key && threads.isEmpty }

    private var heading: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                TextField("Objet du nouveau sujet", text: Binding { box.reply(key).subject } set: { subject in update { $0.subject = subject } })
                    .textFieldStyle(.plain).font(.pli(13.5, 650)).accessibilityLabel("Objet du nouveau sujet")
                    .focused($isNaming).onSubmit { turn += 1 }.onExitCommand { leave() }
                if !threads.isEmpty { IconButton(title: "Revenir au sujet en cours", symbol: "xmark") { update { $0.topic = .latest }; turn += 1 } }
            }.frame(height: 38)
            Theme.border.frame(height: 1)
        }.padding(.leading, 15).padding(.trailing, 8).padding(.top, 2)
    }

    /// Un échange à plusieurs dit qui d'autre lira la réponse.
    private func title(_ thread: ThreadSummary) -> String {
        let others = box.others(in: thread)
        return others.isEmpty ? subjectOf(thread) : "\(subjectOf(thread)), avec \(others.map(firstName).joined(separator: ", "))"
    }

    /// Le sujet de la réponse est déjà écrit au-dessus de ses messages. On ne le redit que s'il n'est pas celui qu'on a sous les yeux : choisi exprès, ou plus bas que ce qu'on lit.
    private var goesElsewhere: Bool {
        guard let last = threads.last?.id, let goal = box.topic(key)?.id else { return false }
        if goal != last { return true }
        // Un message part à l'instant dans un autre sujet : la suite n'ira pas dessous, même si elle a l'air de le suivre.
        if let sent = box.outbox.last(where: { $0.key == key && $0.input.reaction == nil }), sent.input.replyToId.flatMap({ id in threads.first { $0.messages.contains { $0.id == id } }?.id }) != goal { return true }
        guard scroll.isAway, !isAlone else { return false }
        return scroll.floating.flatMap { id in box.displayTimeline.first { $0.id == id }?.thread.id } != goal
    }
    /// Le sujet qui reçoit la réponse, à changer d'ici.
    private var topic: some View {
        let now = box.topic(key), name = now.map(title) ?? "Nouveau sujet"
        return Hug(limit: 240) {
            Menu {
                Picker("Répondre dans le sujet", selection: Binding { now?.id ?? "" } set: { id in update { $0.topic = .thread(id) } }) {
                    ForEach(Array(threads.reversed().prefix(20))) { Text(title($0)).tag($0.id) }
                }.pickerStyle(.inline)
                Divider()
                Button("Nouveau sujet", systemImage: "plus.bubble") { app.writeAnew(box) }
            } label: {
                HStack(spacing: 6) {
                    if box.identity?.isService != true, let hue = now.flatMap({ box.hues[$0.id] }) { Circle().fill(Theme.name(hue)).frame(width: 8, height: 8) }
                    Text(name).font(.pli(12.5, 600)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.muted)
                }.padding(.horizontal, 8).frame(height: 28).contentShape(.rect).accessibilityElement(children: .combine)
            }
            .menuStyle(.button).buttonStyle(.pliTouch(9)).menuIndicator(.hidden)
        }.tip("Le sujet qui recevra ta réponse : « \(name) »").accessibilityLabel("Sujet de la réponse").accessibilityValue(name)
    }
}
