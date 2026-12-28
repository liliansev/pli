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
    /// Le clavier est dans le message, ou dans l'objet d'un nouveau sujet.
    @State private var isTyping = false
    @FocusState private var isNaming: Bool
    /// Chaque incrément rend le clavier au message.
    @State private var turn = 0

    private enum Room { case full, short, icons }
    private var isSorting: Bool { box.sorting != nil }

    var body: some View {
        let reply = box.reply(key)
        let text = Binding { box.replyText(key) } set: { box.setReplyText($0, key) }
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let target = reply.target { quoted(target, all: reply.toAll) } else if isNew(reply) { heading }
            detour
            WritingField(text: text, placeholder: reply.target == nil && isNew(reply) ? "Écrire ton message…" : "Répondre…", size: size, maxHeight: 190, minLines: isSorting ? 3 : 1, inset: NSSize(width: 0, height: 8), enterSends: box.preferences.enterSends, focus: turn, label: "Écrire un message") {
                if $0.isEmpty { box.say(LocalFile.refused) } else { box.addFiles($0, key) }
            } onSend: { send() } onEscape: { leave() } onReady: { ready in Task { field = ready } } onKeys: { isTyping = $0 }
            .padding(.horizontal, 15).padding(.top, 3)
            if !reply.files.isEmpty {
                FileChips(names: reply.files.map { ($0.id.uuidString, $0.name, $0.mime, $0.data.count) }, tint: Theme.background) { id in update { $0.files.removeAll { $0.id.uuidString == id } } }.padding(.horizontal, 12).padding(.bottom, 6)
            }
            ViewThatFits(in: .horizontal) { tools(reply, .full); tools(reply, .short); tools(reply, .icons) }.padding(.horizontal, 6).padding(.bottom, 6)
        }
        // Un clic n'importe où dans le cadre, et on écrit.
        .background { shape.fill(Theme.fill).onTapGesture { field?.window?.makeFirstResponder(field) } }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 12).frame(maxWidth: 1000)
        // Un sujet commence par son objet, tant qu'il est vide.
        .onChange(of: focus) { let reply = box.reply(key); if reply.target == nil, isNew(reply), reply.subject.isEmpty { isNaming = true } else { turn += 1 } }
        .onChange(of: isTyping || isNaming) { _, has in if has { app.writingIn = key } else { rest() } }
        .onDisappear { rest() }
    }
    private func rest() { if app.writingIn == key { app.writingIn = nil } }
    /// Échap retire d'abord la citation, puis rend le clavier.
    private func leave() {
        if box.reply(key).target != nil { update { $0.target = nil } }
        else if app.isSingle, !isSorting { box.close() }
        else { app.focusList += 1 }
    }

    private func tools(_ reply: Reply, _ room: Room) -> some View {
        HStack(spacing: 2) {
            IconButton(title: "Joindre un fichier", symbol: "paperclip", size: 32) { Task { let (files, problem) = await LocalFile.choose(); box.addFiles(files, key); if let problem { box.say(problem) } } }
            EmojiButton(size: 32) { field }
            if reply.target == nil, !isNew(reply), goesElsewhere { topic.padding(.leading, 4) }
            if let draft { resume(draft, room).padding(.leading, 4) }
            Spacer(minLength: 8)
            // Pendant le tri, envoyer range aussi la discussion, sauf si une tâche y attend : le bouton le dit.
            SendButton(enabled: box.canSend(key), title: isSorting && room == .full ? box.staysAfterReply ? "Envoyer" : "Envoyer et archiver" : nil, key: box.preferences.enterSends ? "↩" : "⌘↩") { send() }
        }
    }

    /// L'expéditeur demande qu'on lui réponde ailleurs. C'est courant, et c'est aussi comme ça qu'on détourne une réponse : autant le voir.
    @ViewBuilder private var detour: some View {
        let list = box.detour(key).map(\.email)
        if !list.isEmpty {
            (Text("La réponse ira à ") + Text(list.joined(separator: ", ")).fontWeight(.semibold).foregroundStyle(Theme.foreground) + Text(", pas à l’adresse de l’expéditeur."))
                .font(.pli(12)).foregroundStyle(Theme.muted).lineLimit(2).padding(.horizontal, 15).padding(.top, 10).textSelection(.enabled)
        }
    }

    private func update(_ change: (inout Reply) -> Void) {
        var next = box.reply(key)
        change(&next)
        box.setReply(next, key)
    }
    private func send() {
        Task {
            await box.sendReply(key)
            onSent()
            // Toujours là pendant le tri : une tâche attend. Le clavier revient aux gestes, qui savent la cocher.
            if box.sorting?.at == key, !box.canSend(key) { app.focusList += 1 }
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
            HStack(spacing: 6) {
                Image(systemName: "doc.text").font(.system(size: 12, weight: .medium))
                if room != .icons { Text(opening ? "Ouverture…" : room == .full ? "Reprendre le brouillon" : "Brouillon").font(.pli(12.5, 600)) }
            }.lineLimit(1).fixedSize().padding(.horizontal, 10).frame(height: 28).background(Theme.background, in: .rect(cornerRadius: 9, style: .continuous)).contentShape(.rect)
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
                    if let hue = now.flatMap({ box.hues[$0.id] }) { Circle().fill(Theme.name(hue)).frame(width: 8, height: 8) }
                    Text(name).font(.pli(12.5, 600)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.muted)
                }.padding(.horizontal, 8).frame(height: 28).contentShape(.rect).accessibilityElement(children: .combine)
            }
            .menuStyle(.button).buttonStyle(.pliTouch(9)).menuIndicator(.hidden)
        }.tip("Le sujet qui recevra ta réponse : « \(name) »").accessibilityLabel("Sujet de la réponse").accessibilityValue(name)
    }
}
