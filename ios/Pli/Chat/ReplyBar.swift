import PliKit
import SwiftUI

/// Le bas d'une discussion. Tant qu'on lit : répondre, noter, ranger. Dès qu'on écrit : de quoi envoyer.
struct ReplyBar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    var key: String
    var scroll: ChatScroll
    /// Chaque incrément ouvre le clavier.
    var focus: Int
    /// Le message est parti. Vrai : la discussion a quitté Inbox avec lui.
    var onSent: (_ archived: Bool) -> Void
    /// Range la discussion. Absent : on ne range pas d'ici.
    var onArchive: (() -> Void)?
    /// Le clavier s'est refermé.
    var onRest: () -> Void = {}
    @FocusState private var part: Part?
    @State private var isSending = false
    @State private var isPicking = false
    @State private var isOpening = false
    private enum Part { case subject, text }
    private var isAttaching: Bool { app.attaching.contains(key) }

    var body: some View {
        let reply = box.reply(key), begun = hasBegun(reply), writes = begun || part != nil || isPicking || isAttaching
        let card = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let target = reply.target { quoted(target, all: reply.toAll) } else if isNew(reply) { heading }
            detour
            HStack(alignment: .bottom, spacing: 8) {
                field(reply, writes).glassEffect(writes ? .identity : .overChat.interactive(), in: .rect(cornerRadius: 22, style: .continuous))
                if !writes { resting }
            }
            if writes {
                if !reply.files.isEmpty {
                    FileChips(names: reply.files.map { ($0.id.uuidString, $0.name, $0.mime, $0.data.count) }, local: reply.files) { id in update { $0.files.removeAll { $0.id.uuidString == id } } }.padding(.top, 8)
                }
                // Les boutons d'envoi restent sous le pouce : la place va au texte.
                tools(begun).padding(.top, 2).dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
        .padding(writes ? 8 : 0).glassEffect(writes ? .overChat : .identity, in: card)
        .padding(.horizontal, writes ? 8 : 14).padding(.top, 10).padding(.bottom, 8).frame(maxWidth: 760).frame(maxWidth: .infinity)
        .motion(.snappy(duration: 0.2), value: writes)
        .onChange(of: focus) { part = isNew(box.reply(key)) && box.reply(key).target == nil && box.reply(key).subject.isEmpty ? .subject : .text }
        .onChange(of: part) { _, now in
            if now != nil { return scroll.stay() }
            guard !isSending, !isPicking else { return }
            // Refermé sans rien écrire : il n'y a rien à suivre.
            if box.reply(key).follow != nil, !hasBegun(box.reply(key)) { update { $0.follow = nil } }
            onRest()
        }
        .onChange(of: isPicking) { _, now in if !now { part = .text } }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in scroll.resized() }
    }

    /// Quelque chose est commencé : la suite est d'envoyer, pas de ranger.
    private func hasBegun(_ reply: Reply) -> Bool { !box.replyText(key).allSatisfy(\.isWhitespace) || !reply.files.isEmpty || reply.target != nil || isNew(reply) || isSending }
    /// Rien à quoi répondre, ou l'envie de parler d'autre chose : le message a besoin d'un objet.
    private func isNew(_ reply: Reply) -> Bool { reply.topic == .new || box.openKey == key && threads.isEmpty && !box.isLoadingConversation }
    /// Tant que la discussion se charge, on ne sait pas dans quel sujet répondre : partie trop tôt, la réponse en ouvrait un autre.
    private var canSend: Bool { box.canSend(key) && !isSending && !isAttaching && !(box.openKey == key && box.isLoadingConversation) }
    private var threads: [ThreadSummary] { box.openKey == key ? box.current?.threads ?? [] : [] }

    private func field(_ reply: Reply, _ writes: Bool) -> some View {
        let text = Binding<String> { box.replyText(key) } set: { box.setReplyText($0, key) }
        let hint = isNew(reply) && reply.target == nil ? "Écrire ton message…" : "Répondre…"
        let lines: ClosedRange<Int> = writes ? 2...(size.isAccessibilitySize ? 4 : 9) : 1...1
        return TextField("", text: text, prompt: Text(hint).foregroundStyle(Theme.muted), axis: .vertical)
            .font(.pli(16)).lineLimit(lines).focused($part, equals: Part.text).accessibilityLabel("Écrire un message").accessibilityInputLabels(["Répondre", "Écrire un message", "Message"])
            .padding(.horizontal, writes ? 10 : 17).padding(.vertical, writes ? 8 : 11).frame(minHeight: 44).contentShape(.rect).onTapGesture { part = .text }
    }

    /* --- Au repos --- */

    @ViewBuilder private var resting: some View {
        if let draft { round("Reprendre le brouillon", isOpening ? "ellipsis" : "doc.text") { resume(draft) } }
        if box.openKey == key, let open = box.current {
            if box.todos(of: open).isEmpty { round("À faire", "checklist") { app.plan(open) } }
            if box.canArchive, let onArchive { round(box.endsTodo(open) ? "Archiver et cocher la tâche" : "Archiver", "archivebox", onArchive) }
        }
    }
    private func round(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.foreground).frame(width: 44, height: 44).contentShape(.circle) }
            .buttonStyle(.plain).glassEffect(.overChat.interactive(), in: .circle).accessibilityLabel(title).accessibilityInputLabels(title.hasPrefix("Archiver") ? ["Archiver"] : [title])
    }
    /// Commencé ici ou dans Gmail, il attend sa suite.
    private var draft: DraftSummary? {
        guard box.openKey == key else { return nil }
        return box.current.flatMap { box.draft(for: $0) } ?? box.draft(key: key)
    }
    private func resume(_ draft: DraftSummary) {
        guard !isOpening else { return }
        isOpening = true
        Task {
            let id = await box.compose(draft: draft.id)
            isOpening = false
            if let id { app.resume(id, ifHere: box.openKey == key) }
        }
    }

    /* --- En écrivant --- */

    private func tools(_ begun: Bool) -> some View {
        HStack(spacing: 4) {
            AttachButton(busy: Binding { app.attaching.contains(key) } set: { if $0 { app.attaching.insert(key) } else { app.attaching.remove(key) } }, isPicking: $isPicking) { box.addFiles($0, key) } fail: { box.say($0) }.padding(.leading, -6)
            if key != "self" { FollowButton(box: box, date: Binding { box.reply(key).follow } set: { day in update { $0.follow = day } }, isPicking: $isPicking) }
            if begun, box.reply(key).target == nil, !isNew(box.reply(key)), goesElsewhere { topic }
            Spacer(minLength: 4)
            sending
        }
    }
    /// Envoyer range aussi la discussion, et le bouton le dit. À côté, de quoi envoyer sans la ranger.
    /// Une tâche à cocher y attend, ou elle n'est pas dans Inbox : envoyer, et rien d'autre.
    /// Suivie, elle reviendra d'elle-même : la ranger va de soi, un seul bouton suffit.
    private var sending: some View {
        let follows = box.reply(key).follow != nil, puts = box.canArchive(replying: key), chooses = puts && !follows, archives = puts || box.sorting != nil && !box.staysAfterReply, ready = canSend
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { if chooses { plain(ready, isShort: false) }; send(archives, follows, ready, isShort: false) }
            HStack(spacing: 8) { if chooses { plain(ready, isShort: true) }; send(archives, follows, ready, isShort: false) }
            HStack(spacing: 8) { if chooses { plain(ready, isShort: true) }; send(archives, follows, ready, isShort: true) }
        }
    }
    private func plain(_ ready: Bool, isShort: Bool) -> some View {
        Button { send(archiving: false) } label: { Group { if isShort { Image(systemName: "paperplane") } else { Text("Envoyer").fixedSize() } }.font(.pli(15, 600)).padding(.horizontal, 14).frame(minHeight: 44).contentShape(.rect) }
            .buttonStyle(.press).foregroundStyle(ready ? Theme.foreground : Theme.muted).disabled(!ready).accessibilityLabel("Envoyer, la discussion reste dans Inbox")
    }
    private func send(_ archives: Bool, _ follows: Bool, _ ready: Bool, isShort: Bool) -> some View {
        let title = follows ? "Envoyer et suivre" : archives ? "Envoyer et archiver" : "Envoyer"
        return Button { send(archiving: true) } label: {
            Group { if isShort { Image(systemName: archives && !follows ? "archivebox.fill" : "paperplane.fill") } else { Text(title).fixedSize() } }.font(.pli(15, 700)).padding(.horizontal, 16).frame(minHeight: 38)
                .foregroundStyle(ready ? Theme.onSignal : Theme.muted).background(ready ? Theme.signal : Theme.fill, in: .capsule).frame(minHeight: 44).contentShape(.rect)
        }.buttonStyle(.press).disabled(!ready).accessibilityLabel(follows && archives ? "Envoyer, archiver et suivre" : title).accessibilityInputLabels([title, "Envoyer"])
    }
    private func send(archiving: Bool) {
        guard canSend else { return }
        let archived = archiving && box.canArchive(replying: key)
        isSending = true
        part = nil
        Task {
            await box.sendReply(key, archiving: archiving)
            isSending = false
            if !box.canSend(key) { onSent(archived) }
        }
    }

    private func update(_ change: (inout Reply) -> Void) {
        var next = box.reply(key)
        change(&next)
        box.setReply(next, key)
    }

    /* --- À qui, et dans quel sujet --- */

    /// L'expéditeur demande qu'on lui réponde ailleurs. C'est courant, et c'est aussi comme ça qu'on détourne une réponse : autant le voir.
    @ViewBuilder private var detour: some View {
        let list = box.detour(key).map(\.email)
        if !list.isEmpty {
            Text("La réponse ira à \(Text(list.joined(separator: ", ")).fontWeight(.semibold).foregroundStyle(Theme.foreground)), pas à l’adresse de l’expéditeur.")
                .font(.pli(13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6).padding(.bottom, 8)
        }
    }
    private func quoted(_ message: Message, all: Bool) -> some View {
        let readers = box.readers(of: message, all: all).map(firstName)
        return HStack(spacing: 12) {
            Capsule().fill(Theme.primary).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Réponse à \(box.mine.wrote(message.meta) ? "ton message" : displayName(message.from))\(all ? "" : ", en privé")\(readers.isEmpty ? "" : ", avec \(readers.joined(separator: ", "))")").font(.pli(13, 600))
                Text(message.snippet).font(.pli(13)).foregroundStyle(Theme.muted)
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            cross("Annuler la réponse") { update { $0.aimAtAll() } }
        }.fixedSize(horizontal: false, vertical: true).padding(.leading, 6).padding(.bottom, 6)
    }
    private var heading: some View {
        HStack(spacing: 6) {
            TextField("Objet du nouveau sujet", text: Binding { box.reply(key).subject } set: { subject in update { $0.subject = subject } })
                .font(.pli(15, 650)).focused($part, equals: .subject).submitLabel(.next).onSubmit { part = .text }.frame(minHeight: 44)
            if !threads.isEmpty { cross("Revenir au sujet en cours") { update { $0.topic = .latest }; part = .text } }
        }.padding(.leading, 10)
    }
    private func cross(_ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.muted).frame(width: 44, height: 44).contentShape(.rect) }.buttonStyle(.press).accessibilityLabel(title)
    }

    /// Le sujet de la réponse est déjà écrit au-dessus de ses messages. On ne le redit que s'il n'est pas celui qu'on a sous les yeux.
    private var goesElsewhere: Bool {
        guard let last = threads.last?.id, let goal = box.topic(key)?.id else { return false }
        if goal != last { return true }
        if let sent = box.outbox.last(where: { $0.key == key && $0.input.reaction == nil }), sent.input.replyToId.flatMap({ id in threads.first { $0.messages.contains { $0.id == id } }?.id }) != goal { return true }
        guard scroll.isAway, threads.count > 1 else { return false }
        return scroll.floating.flatMap { id in box.displayTimeline.first { $0.id == id }?.thread.id } != goal
    }
    /// Le sujet qui reçoit la réponse, à changer d'ici.
    private var topic: some View {
        let now = box.topic(key), name = now.map(subjectOf) ?? "Nouveau sujet"
        return Menu {
            Picker("Répondre dans le sujet", selection: Binding { now?.id ?? "" } set: { id in update { $0.topic = .thread(id) } }) {
                ForEach(Array(threads.reversed().prefix(20))) { Text(subjectOf($0)).tag($0.id) }
            }.pickerStyle(.inline)
            Button("Nouveau sujet", systemImage: "plus.bubble") { app.writeAnew() }
        } label: {
            HStack(spacing: 6) {
                if let hue = now.flatMap({ box.hues[$0.id] }) { Circle().fill(Theme.name(hue)).frame(width: 9, height: 9) }
                Text(name).font(.pli(13, 600)).lineLimit(1).frame(maxWidth: 90)
            }.fixedSize().foregroundStyle(Theme.foreground).frame(minHeight: 44).contentShape(.rect)
        }.accessibilityLabel("Sujet de la réponse").accessibilityValue(name)
    }
}

extension Reply {
    /// Plus de message visé : la réponse va de nouveau à tout le monde. « En privé » ne valait que pour lui.
    mutating func aimAtAll() { (target, toAll) = (nil, true) }
}

/// Répond sous le doigt, sans rien changer d'autre.
struct PressButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1).opacity(configuration.isPressed ? 0.7 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
extension ButtonStyle where Self == PressButton { static var press: PressButton { PressButton() } }
