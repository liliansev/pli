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

    /// Rappeler ce qui précède la demande, ou son sujet si elle est seule.
    /// Les questions longues, coupées dans la liste, ont ici une deuxième ligne.
    private var context: String {
        guard let parts = question?.parts, let hit = parts.firstIndex(where: \.hit) else { return item.text }
        let before = parts[..<hit].map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        if before.count > 10 { return before }
        if item.text.count > 55 { return item.text }
        let subject = stripSubjectPrefix(item.message.subject)
        return subject.isEmpty ? item.text : subject
    }

    private var received: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(isChase ? "Relancer \(name)" : "Répondre à \(name)")
                    .font(.pli(15, 620)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Button(action: open) {
                    let unread = item.conversation.unread, files = question?.files ?? 0
                    let detail = unread > 1 ? "\(unread) non lus" : files > 0 ? plural(files, "fichier") : nil
                    Text(detail.map { $0 + " · Voir le fil" } ?? "Voir le fil")
                        .font(.pli(12.5, 500)).foregroundStyle(Theme.muted)
                }.buttonStyle(.pliWord).fixedSize().tip(about)
                .accessibilityLabel("Ouvrir la discussion avec \(name)")
            }
            Button(action: open) {
                Text(context).lineLimit(short ? 1 : 2).truncationMode(.head)
                    .font(.pli(14)).foregroundStyle(Theme.foreground.opacity(0.82))
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 11)
                    .overlay(alignment: .leading) { Theme.foreground.opacity(0.15).frame(width: 2) }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain).tip(about).contextMenu { EntryList(groups: app.entries(item)) }
            .accessibilityLabel(about + ". " + item.text)
        }
    }

    private var about: String {
        let now = box.now, subject = stripSubjectPrefix(item.message.subject)
        let date = Dates.list(item.message.date, now: now)
        return [isChase ? "Sans réponse depuis \(Dates.span(item.message.date, now: now))" : date.capitalizedFirst, subject.isEmpty ? nil : subject,
                question.flatMap { $0.files == 0 ? nil : plural($0.files, "fichier") }].compactMap { $0 }.joined(separator: " · ")
    }

    private var writing: some View {
        let key = item.id, text = Binding { box.replyText(key) } set: { value in
            var reply = box.reply(key)
            let topic: Reply.Topic = value.isEmpty ? .latest : .thread(item.message.threadId)
            if reply.topic != topic { reply.topic = topic; box.setReply(reply, key) }
            box.setReplyText(value, key)
        }
        return HStack(alignment: .bottom, spacing: 6) {
            HStack(alignment: .bottom, spacing: 2) {
                WritingField(text: text, placeholder: isChase ? "Écrire une relance…" : "Écrire une réponse…", size: 14, maxHeight: short ? 75 : 126, minLines: short ? 2 : 3, inset: NSSize(width: 0, height: 8), enterSends: box.preferences.enterSends, focus: focus,
                             label: isChase ? "Relancer \(name)" : "Répondre à \(name)", owner: key) {
                    // Un fichier se joint là où on le voit : dans la discussion, avec ce qui est déjà écrit.
                    box.attach($0, key)
                    if !$0.files.isEmpty { open() }
                } onSend: { other in send(archiving: other) } onEscape: { app.focusList += 1 }
                PhraseMenu(box: box, text: text).padding(.bottom, 2)
            }
            .padding(.leading, 12)
            // Une seule ligne, un seul bouton : l'autre touche est dans l'infobulle.
            let onEnter = box.preferences.enterSends, archives = box.canArchive(answering: item)
            SendButton(enabled: !sending && box.hasAnswer(item), key: onEnter ? "↩" : "⌘↩", from: box.notable(box.sender(answering: item))) { send(archiving: false) }
            .withOptions(when: box.hasAnswer(item)) {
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
        }
        .padding(.trailing, 6).padding(.vertical, 5)
        .background(Theme.foreground.opacity(0.025), in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.foreground.opacity(0.15)).allowsHitTesting(false) }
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
