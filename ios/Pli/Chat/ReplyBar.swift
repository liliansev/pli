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
    @FocusState private var part: ReplyField?
    @AppStorage("pli.classicReply") private var classic = false
    @State private var reduced = false
    @State private var isSending = false
    @AppStorage("pli.sendHintSeen") private var hintSeen = false
    @AppStorage("pli.demo.sendHintSeen") private var demoHintSeen = false
    @State private var isPicking = false
    @State private var isOpening = false
    private var isAttaching: Bool { app.attaching.contains(key) }

    var body: some View {
        let reply = box.reply(key), begun = hasBegun(reply)
        let writes = part != nil || isPicking || isAttaching || isSending || (begun && !reduced)
        let card = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if writes {
                if classic { classicHeading }
                else if let headers = reply.headers { summary(headers) }
                else {
                    if let target = reply.target { quoted(target, all: reply.toAll) } else if isNew(reply) { heading }
                    detour
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                field(reply, writes).glassEffect(writes ? .identity : .overChat.interactive(), in: .rect(cornerRadius: 22, style: .continuous))
                if writes {
                    Button(action: reduce) {
                        Image(systemName: "chevron.down").font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.muted).frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.press).accessibilityLabel("Réduire la réponse")
                    .accessibilityHint("Revenir à la discussion en gardant la réponse en cours")
                    .disabled(isSending || isAttaching).frame(maxHeight: .infinity, alignment: .top)
                } else { resting }
            }
            .fixedSize(horizontal: false, vertical: true)
            if writes {
                if !reply.files.isEmpty {
                    FileChips(names: reply.files.map { ($0.id.uuidString, $0.name, $0.mime, $0.data.count) }, local: reply.files) { id in update { $0.files.removeAll { $0.id.uuidString == id } } }.padding(.top, 8)
                }
                PromiseHint(box: box, text: box.replyText(key))
                if let error = reply.headers?.error, !classic || part == .text || part == .subject {
                    Text(error).font(.pli(13, 500)).foregroundStyle(Theme.destructive).lineLimit(2).padding(.horizontal, 10)
                }
                if !classic, reply.headers == nil, begun, reply.target == nil, !isNew(reply), goesElsewhere { topic }
                if !classic, !(box.me.demo ? demoHintSeen : hintSeen), canSend, box.sorting == nil, box.canArchive(replying: key) {
                    Text("Maintiens « Envoyer » pour archiver aussi.")
                        .font(.pli(12, 500)).foregroundStyle(Theme.muted)
                        .padding(.horizontal, 10).padding(.top, 6)
                }
                tools.padding(.top, 2).dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
        .padding(writes ? 8 : 0).glassEffect(writes ? .overChat : .identity, in: card)
        .simultaneousGesture(DragGesture(minimumDistance: 16, coordinateSpace: .global).onEnded { value in
            let delta = value.translation
            if delta.height > max(32, abs(delta.width)) { reduce() }
        }, isEnabled: writes && !classic)
        .padding(.horizontal, writes ? 8 : 14).padding(.top, 10).padding(.bottom, 8).frame(maxWidth: 760).frame(maxWidth: .infinity)
        .motion(.snappy(duration: 0.2), value: writes)
        .onChange(of: focus) { reduced = false; part = isNew(box.reply(key)) && box.reply(key).target == nil && box.reply(key).subject.isEmpty ? .subject : .text }
        .onChange(of: part) { _, now in
            if now != nil { reduced = false; return scroll.stay() }
            guard !isSending, !isPicking else { return }
            rest()
        }
        .onChange(of: isPicking) { _, now in if !now { part = .text } }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in scroll.resized() }
    }

    /// La réponse reste attachée à la discussion, même une fois les outils rangés.
    private func reduce() {
        guard !isSending, !isPicking, !isAttaching else { return }
        if part != nil { part = nil } else { rest() }
    }

    private func rest() {
        reduced = true
        if box.reply(key).follow != nil, !hasBegun(box.reply(key)) { update { $0.follow = nil } }
        onRest()
    }

    private func hasBegun(_ reply: Reply) -> Bool { !box.replyText(key).allSatisfy(\.isWhitespace) || !reply.files.isEmpty || reply.target != nil || reply.headers != nil || isNew(reply) || isSending }
    /// Rien à quoi répondre, ou l'envie de parler d'autre chose : le message a besoin d'un objet.
    private func isNew(_ reply: Reply) -> Bool { reply.topic == .new || box.openKey == key && threads.isEmpty && !box.isLoadingConversation }
    /// Tant que la discussion se charge, on ne sait pas dans quel sujet répondre : partie trop tôt, la réponse en ouvrait un autre.
    private var canSend: Bool { box.canSend(key) && !isSending && !isAttaching && !(box.openKey == key && box.isLoadingConversation) && (!classic || box.replyHeaders(key) != nil) }
    private var threads: [ThreadSummary] { box.openKey == key ? box.current?.threads ?? [] : [] }

    private func field(_ reply: Reply, _ writes: Bool) -> some View {
        let text = Binding<String> { box.replyText(key) } set: { box.setReplyText($0, key) }
        let hint = !writes && hasBegun(reply) ? "Reprendre la réponse…" : isNew(reply) && reply.target == nil ? "Écrire ton message…" : "Répondre…"
        let composing: ClosedRange<Int> = part == .text && !size.isAccessibilitySize ? (reply.files.isEmpty ? 3...5 : 2...3) : 2...2
        let lines: ClosedRange<Int> = writes ? (classic ? composing : 2...(size.isAccessibilitySize ? 4 : 9)) : 1...1
        return TextField("", text: text, prompt: Text(hint).foregroundStyle(Theme.muted), axis: .vertical)
            .font(.pli(16)).lineLimit(lines).focused($part, equals: .text).accessibilityLabel("Écrire un message").accessibilityInputLabels(["Répondre", "Écrire un message", "Message"])
            .padding(.horizontal, writes ? 10 : 17).padding(.vertical, writes ? 8 : 11).frame(minHeight: 44)
            .overlay(alignment: .trailing) {
                if !writes, !reply.files.isEmpty { Image(systemName: "paperclip").foregroundStyle(Theme.muted).accessibilityLabel("Pièce jointe") }
            }
            .padding(.trailing, !writes && !reply.files.isEmpty ? 12 : 0)
            .contentShape(.rect).onTapGesture { part = .text }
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

    private var tools: some View {
        HStack(spacing: 4) {
            AttachButton(busy: Binding { app.attaching.contains(key) } set: { if $0 { app.attaching.insert(key) } else { app.attaching.remove(key) } }, isPicking: $isPicking) { box.addFiles($0, key) } fail: { box.say($0) }.padding(.leading, -6)
            PhraseButton(box: box, text: Binding { box.replyText(key) } set: { box.setReplyText($0, key) }) { part = .text }
            if key != "self" { FollowButton(box: box, date: Binding { box.reply(key).follow } set: { day in update { $0.follow = day } }, isPicking: $isPicking) }
            Button { changeMode() } label: {
                Image(systemName: classic ? "envelope.fill" : "envelope").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(classic ? Theme.primary : Theme.foreground)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.press).disabled(isSending)
            .accessibilityLabel(classic ? "Réponse rapide" : "Édition classique")
            .accessibilityHint(classic ? "Masquer les champs du mail" : "Modifier les destinataires et l’objet ici")
            Spacer(minLength: 4)
            sending
        }
    }
    private var sending: some View {
        let inSort = box.sorting?.at == key && !box.staysAfterReply
        return SendButton(ready: canSend, archives: inSort, alternative: inSort || box.canArchive(replying: key), send: send)
    }
    private func send(archiving: Bool) {
        guard canSend, app.box === box, box.openKey == key else { return }
        if box.sorting == nil, box.canArchive(replying: key) {
            if box.me.demo { demoHintSeen = true } else { hintSeen = true }
        }
        let archived = archiving && box.canArchive(replying: key)
        isSending = true
        part = nil
        Task {
            if box.sorting?.at == key, !archiving, !box.staysAfterReply {
                await box.sendKeepingDuringSort(key)
            } else {
                await box.sendReply(key, archiving: archiving)
            }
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

    private func changeMode() {
        part = .text
        scroll.stay()
        withMotion(.snappy(duration: 0.22)) { classic.toggle() }
    }

    @ViewBuilder private var classicHeading: some View {
        if let headers = box.replyHeaders(key) {
            let fields = Binding { box.replyHeaders(key) ?? headers } set: { value in
                guard value != box.replyHeaders(key) else { return }
                update { $0.headers = value }
            }
            ReplyHeading(box: box, fields: fields, part: $part, hasFiles: !box.reply(key).files.isEmpty)
        } else if box.isLoadingConversation {
            ReadingProgress().frame(height: 44)
        } else {
            Button("Recharger les destinataires") { box.retryConversation() }.buttonStyle(.word)
        }
    }

    /// La réponse rapide ne doit jamais cacher des destinataires ajoutés en mode classique.
    private func summary(_ fields: ReplyHeaders) -> some View {
        let recipients = fields.to.isEmpty ? (fields.cc.isEmpty ? fields.bcc : fields.cc) : fields.to
        return Button { changeMode() } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(recipients.isEmpty ? "Ajouter un destinataire" : recipients).lineLimit(1).truncationMode(.middle)
                    if !fields.cc.isEmpty { Text("Cc \(readTypedAddresses(fields.cc).valid.count)").fixedSize() }
                    if !fields.bcc.isEmpty { Text("Cci \(readTypedAddresses(fields.bcc).valid.count)").fixedSize() }
                }.font(.pli(13, 600))
                Text(fields.subject.isEmpty ? "Sans objet" : fields.subject).font(.pli(13)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 10)
        }.buttonStyle(.press).accessibilityHint("Modifier les destinataires et l’objet")
    }

    /// L'expéditeur demande qu'on lui réponde ailleurs. C'est courant, et c'est aussi comme ça qu'on détourne une réponse : autant le voir.
    @ViewBuilder private var detour: some View {
        let list = box.detour(key).map(\.email)
        if !list.isEmpty { aim(list.joined(separator: ", "), ", pas à l’adresse de l’expéditeur.") }
        // Dans un groupe, le dernier message n'était que pour moi : la réponse aussi reste entre nous.
        else if let one = box.onlyReader(key) { aim(displayName(one), " seulement, comme le dernier message.") }
    }
    private func aim(_ reader: String, _ rest: String) -> some View {
        Text("La réponse ira à \(Text(reader).fontWeight(.semibold).foregroundStyle(Theme.foreground))\(rest)")
            .font(.pli(13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6).padding(.bottom, 8)
    }
    private func quoted(_ message: Message, all: Bool) -> some View {
        let readers = box.readers(of: message, all: all).map(firstName)
        return HStack(spacing: 12) {
            Capsule().fill(Theme.primary).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Réponse à \(box.mine.wrote(message.meta) ? "ton message" : displayName(message.from))\(all ? "" : ", en privé")\(readers.isEmpty ? "" : ", avec \(readers.joined(separator: ", "))")").font(.pli(13, 600))
                Text(message.snippet).font(.pli(13)).foregroundStyle(Theme.muted)
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            // « En privé » ne valait que pour ce message : le moteur l'oublie avec lui.
            cross("Annuler la réponse") { update { $0.target = nil } }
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
