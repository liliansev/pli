import PliKit
import SwiftUI

/// Ceux qui attendent un mot de moi. Le premier est ouvert : ce qu'il demande, et de quoi lui répondre sans quitter l'accueil. Une fois répondu, le suivant s'ouvre.
struct AnswersList: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var title: String
    var items: [Home.Item]
    /// Le premier s'ouvre tout seul. Sinon, un clic l'ouvre.
    var opensFirst = true
    /// Monte pour écrire au premier.
    var focus = 0
    /// Combien en montrer, et la place de chaque texte, pour que l'accueil tienne à l'écran.
    var few = HomeFit.most
    var fit = HomeFit()
    @State private var chosen: String?
    @State private var all = false
    @State private var writes = 0

    /// Celui qu'on a choisi, celui à qui on avait commencé à répondre, ou le premier.
    private var current: String? {
        if let chosen, items.contains(where: { $0.id == chosen }) { return chosen }
        return (items.first { box.hasReplyText($0.id) } ?? (opensFirst ? items.first : nil))?.id
    }

    var body: some View {
        let now = current, fit = now != nil && !opensFirst ? fit.opened : fit
        VStack(alignment: .leading, spacing: 2) {
            HomeTitle(text: title, count: items.count) {
                if items.count > few { Button(all ? "Réduire" : "Tout voir") { all.toggle() }.buttonStyle(.pliWord).font(.pli(12.5, 600)).foregroundStyle(Theme.primary) }
            }
            ForEach(all ? items : shown(now)) { item in
                if item.id == now { AnswerBox(box: box, item: item, fit: fit, focus: writes, onSent: next).id(item.id).transition(.opacity) }
                else { HomeRow(box: box, item: item, lines: fit.lines) { choose(item) }.transition(.opacity) }
            }
        }
        .animation(still ? nil : .snappy(duration: 0.24), value: now)
        .onChange(of: focus) { if now != nil { writes += 1 } }
        // R sur une personne éclairée : c'est elle qui s'ouvre.
        .onChange(of: app.pointer.answering) { _, id in if let item = items.first(where: { $0.id == id }) { app.pointer.answering = nil; choose(item) } }
        .onChange(of: box.givenBack.count) { chosen = box.givenBack.last }
    }

    /// Les premiers, et celui qui est ouvert même s'il vient plus loin.
    private func shown(_ now: String?) -> [Home.Item] {
        let first = items.prefix(few)
        guard let now, !first.contains(where: { $0.id == now }), let open = items.first(where: { $0.id == now }) else { return Array(first) }
        return first.dropLast() + [open]
    }
    private func choose(_ item: Home.Item) { chosen = item.id; write() }
    /// Le champ du suivant n'existe qu'une fois la carte ouverte.
    private func write() { Task { try? await Task.sleep(for: .milliseconds(60)); writes += 1 } }
    private func next() {
        chosen = nil
        if current != nil, opensFirst { write() } else { app.focusList += 1 }
    }
}
/// Une personne, son message, et le champ pour lui répondre.
private struct AnswerBox: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var item: Home.Item
    var fit = HomeFit()
    var focus: Int
    var onSent: () -> Void
    @State private var sending = false
    @State private var question: Mailbox.Question?
    @State private var field: WritingField.Field?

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
                writing
                if box.hasReplyText(item.id) { CommitmentHint(box: box, text: box.replyText(item.id)) }
            }
        }
        .padding(.top, 4).padding(.bottom, 8)
        .task(id: item.message.id) { question = await box.question(item) }
        .animation(still ? nil : .easeOut(duration: 0.16), value: question)
    }

    /// Qui, et son message avec ce qu'il demande en plus foncé : un seul bloc, qui s'éclaire et se clique d'une pièce. Il ouvre la discussion, au complet.
    private var received: some View {
        let parts = fit.trim(question?.parts ?? [Excerpt.Part(text: item.text, hit: true)])
        let who = isChase ? "Toi : " : item.conversation.kind == .group ? "\(firstName(item.message.from)) : " : ""
        return Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 11) {
                    Avatar(kind: item.conversation.kind, people: item.conversation.people, isService: item.conversation.isService, size: 34, ring: Theme.fill)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 8) { Text(name).font(.pli(15, 700)); if item.isQuick { QuickMark() } }
                        Text(about).font(.pli(12.5)).foregroundStyle(Theme.muted)
                    }.lineLimit(1)
                }.padding(.trailing, 66)
                parts.reduce(Text(who).foregroundStyle(Theme.muted)) { $0 + Text($1.text).fontWeight($1.hit ? .semibold : .regular).foregroundStyle($1.hit ? Theme.foreground : Theme.foreground.opacity(0.78)) }
                    .font(.pli(14.5)).lineSpacing(2.5).lineLimit(fit.quote).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.top, 9).padding(.bottom, 11)
            .litGround(app.pointer.row == .waiting(item.id), radius: 14, always: true)
        }
        .buttonStyle(.pliTouch(14, veil: 0)).tip("Ouvrir la discussion")
        .accessibilityLabel("Ouvrir la discussion avec \(name)").accessibilityValue(about + ". " + who + parts.map(\.text).joined())
        // Hors du bouton : cliquer dessus n'ouvre pas la discussion.
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 2) {
                IconButton(title: "\(item.plan) (T)", symbol: item.todo == nil ? "checklist" : "clock", size: 30) { app.plan(item) }
                IconButton(title: item.done, symbol: "checkmark", size: 30) { box.settle(item) }
            }.padding(.top, 11).padding(.trailing, 8)
        }
        .lights(.waiting(item.id))
        .contextMenu { EntryList(groups: app.entries(item)) }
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
                WritingField(text: text, placeholder: isChase ? "Relancer \(name)…" : "Répondre à \(name)…", size: 14, maxHeight: 128, inset: NSSize(width: 0, height: 8), enterSends: box.preferences.enterSends, focus: focus,
                             label: isChase ? "Relancer \(name)" : "Répondre à \(name)", owner: key) {
                    // Un fichier se joint là où on le voit : dans la discussion, avec ce qui est déjà écrit.
                    box.attach($0, key)
                    if !$0.files.isEmpty { open() }
                } onSend: { other in send(archiving: other) } onEscape: { app.focusList += 1 } onReady: { ready in Task { field = ready } }
                PhraseMenu(box: box, text: text).padding(.bottom, 2)
            }
            // Sur une seule ligne, l'arrondi fait toute la hauteur : « continuous » y laisserait un trait à chaque bout.
            .padding(.leading, 14).padding(.trailing, 4).overlay { RoundedRectangle(cornerRadius: 17, style: .circular).strokeBorder(Theme.border) }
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

/// Une question courte : deux minutes devraient suffire.
struct QuickMark: View {
    var body: some View {
        HStack(spacing: 3) { Image(systemName: "timer").font(.system(size: 9.5, weight: .semibold)); Text("Rapide") }.font(.pli(11, 650)).foregroundStyle(Theme.primary)
            .padding(.horizontal, 6).frame(height: 17).background(Theme.primary.opacity(0.12), in: .capsule).fixedSize().tip("Une question courte : 2 minutes devraient suffire")
    }
}
