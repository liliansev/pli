import PliKit
import SwiftUI

/// Une personne, son message, et le champ pour lui répondre.
struct AnswerBox: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var item: Home.Item
    var short: Bool
    var focus: Int
    var onSent: () -> Void
    @State private var sending = false
    @State private var question: Mailbox.Question?

    private var isChase: Bool { box.mine.wrote(item.message) }
    private var name: String { item.conversation.title }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            received
            if let detour = question?.detour, !detour.isEmpty {
                (Text("La réponse ira à ") + Text(detour.map(\.email).joined(separator: ", ")).fontWeight(.semibold).foregroundStyle(Theme.foreground) + Text(", pas à l’adresse de l’expéditeur."))
                    .font(.pli(12)).foregroundStyle(Theme.muted).lineLimit(2).textSelection(.enabled).padding(.horizontal, 10)
            }
            if box.isBegunElsewhere(item) {
                HStack(spacing: 10) {
                    Text("Ta réponse est commencée dans la discussion.").font(.pli(13)).foregroundStyle(Theme.muted).lineLimit(2)
                    Spacer(minLength: 0)
                    Button("Continuer", action: open).buttonStyle(.pli).fixedSize()
                }.padding(.leading, 10)
            } else {
                VStack(spacing: 0) {
                    writing
                    if box.hasReplyText(item.id) { CommitmentHint(box: box, text: box.replyText(item.id)) }
                }
            }
        }
        .task(id: item.message.id) { question = await box.question(item) }
    }

    /// L'objet a déjà sa ligne à côté de l'avatar. Seul le passage qui précède la question est utile ici.
    private var context: String {
        guard let parts = question?.parts, let hit = parts.firstIndex(where: \.hit) else { return "" }
        return parts[..<hit].map(\.text).joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private var received: some View {
        let conversation = item.conversation
        let subject = stripSubjectPrefix(item.message.subject)
        return VStack(alignment: .leading, spacing: short ? 6 : 14) {
            HStack(spacing: 12) {
                Avatar(kind: conversation.kind, people: conversation.people, isService: conversation.isService,
                       size: short ? 32 : 38, ring: Theme.background)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.pli(16, 620))
                    if !subject.isEmpty {
                        Text(subject).font(.pli(13.5)).foregroundStyle(Theme.muted)
                    }
                }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).tip(about)
                Button(action: open) {
                    let unread = conversation.unread, files = question?.files ?? 0
                    let detail = unread > 1 ? "\(unread) non lus" : files > 0 ? plural(files, "fichier") : nil
                    Text(detail.map { $0 + " · Voir le fil" } ?? "Voir le fil")
                        .font(.pli(13, 500)).foregroundStyle(Theme.muted)
                }.buttonStyle(.pliWord).fixedSize().tip(about)
                .accessibilityLabel("Ouvrir la discussion avec \(name)")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if !context.isEmpty, !short {
                        Text(context).font(.pli(15)).foregroundStyle(Theme.foreground.opacity(0.82))
                            .lineLimit(2).truncationMode(.head)
                    }
                    Text(item.text).font(.pli(short ? 16 : 19, 550)).textSelection(.enabled)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contextMenu { EntryList(groups: app.entries(item)) }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var about: String {
        let now = box.now, subject = stripSubjectPrefix(item.message.subject)
        let date = Dates.list(item.message.date, now: now)
        return [isChase ? "Sans réponse depuis \(Dates.span(item.message.date, now: now))" : date.capitalizedFirst, subject.isEmpty ? nil : subject,
                question.flatMap { $0.files == 0 ? nil : plural($0.files, "fichier") }].compactMap { $0 }.joined(separator: " · ")
    }

    /// Ne pas nommer une seule personne si le message part à plusieurs ou à une autre adresse.
    private var recipient: String? {
        guard !isChase, let question, question.detour.isEmpty, question.readers.count == 1,
              question.readers[0].email == item.message.from.email, item.conversation.kind == .person else { return nil }
        let first = firstName(item.message.from)
        return first.count <= 12 && !first.contains("@") ? first : nil
    }

    private var writing: some View {
        let key = item.id, text = Binding { box.replyText(key) } set: { value in
            var reply = box.reply(key)
            let topic: Reply.Topic = value.isEmpty ? .latest : .thread(item.message.threadId)
            if reply.topic != topic { reply.topic = topic; box.setReply(reply, key) }
            box.setReplyText(value, key)
        }
        let onEnter = box.preferences.enterSends, archives = box.canArchive(answering: item)
        let ready = box.hasAnswer(item)
        return VStack(spacing: 2) {
            WritingField(text: text, placeholder: isChase ? "Écrire une relance…" : "Répondre à \(name)…", size: 14.5,
                         inset: NSSize(width: 0, height: 5), enterSends: onEnter, focus: focus,
                         label: isChase ? "Relancer \(name)" : "Répondre à \(name)", owner: key) {
                box.attach($0, key)
                if !$0.files.isEmpty { open() }
            } onSend: { other in send(archiving: other) } onEscape: { app.focusList += 1 }
            .frame(height: short ? 34 : 51)
            .padding(.horizontal, 6)
            HStack(spacing: 13) {
                Button(item.plan, systemImage: item.todo == nil ? "checkmark.square" : "clock") { app.plan(item) }
                    .buttonStyle(.pliInlineAction)
                if box.isInInbox(item) {
                    Button("Archiver", systemImage: "archivebox") { box.dismiss(item, .archive) }.buttonStyle(.pliInlineAction)
                }
                Spacer(minLength: 0)
                PhraseMenu(box: box, text: text)
                SendButton(enabled: !sending && ready, room: ready ? .title : .icon, recipient: app.windowSize.width >= 700 ? recipient : nil, key: onEnter ? "↩" : "⌘↩", from: box.notable(box.sender(answering: item))) { send(archiving: false) }
                .withOptions(when: ready) {
                    if archives {
                        Button(box.endsTodo(answering: item) ? "Envoyer, archiver et cocher la tâche" : "Envoyer et archiver") { send(archiving: true) }
                    }
                    Button("Préparer un envoi avec suivi…") {
                        var reply = box.reply(key)
                        reply.topic = .thread(item.message.threadId)
                        reply.follow = ReminderTime.usual(now: box.clock(), waits: true)
                        box.setReply(reply, key)
                        open()
                    }
                }
            }.font(.pli(13, 500)).foregroundStyle(Theme.foreground.opacity(0.87))
        }
        .padding(.horizontal, 8).padding(.vertical, short ? 4 : 7)
        .background(Theme.field, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border).allowsHitTesting(false) }
        .tip(others.isEmpty ? "" : "Lue aussi par \(others)")
    }
    /// À plusieurs, qui d'autre lira la réponse.
    private var others: String { item.conversation.kind == .group ? "" : (question?.readers ?? []).filter { $0.email != item.message.from.email }.map(firstName).joined(separator: ", ") }

    private func send(archiving: Bool) {
        guard app.box === box, !sending, box.hasAnswer(item) else { return }
        if let early = LocalFile.stillReading(for: item.id) { box.say(early); return }
        sending = true
        Task {
            defer { sending = false }
            await box.answer(item, archiving: archiving)
            if app.box === box, box.replyText(item.id).isEmpty { onSent() }
        }
    }
    private func open() {
        box.open(item.conversation.key)
        // Le champ de réponse n'existe qu'une fois la discussion en place.
        Task { try? await Task.sleep(for: .milliseconds(120)); app.focusReply += 1 }
    }
}

/// Ce qu'on peut en faire sans répondre. Une relance est déjà une tâche : on la reporte, ou on cesse d'attendre.
extension Home.Item {
    var plan: String { todo == nil ? "À faire" : "Autre jour" }
    var done: String { todo == nil ? "C’est bon, retirer d’ici" : "C’est fait, ne plus attendre" }
}
