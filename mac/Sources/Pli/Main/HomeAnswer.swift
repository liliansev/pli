import PliKit
import SwiftUI

/// Ceux qui attendent un mot de moi. Le premier est ouvert : ce qu'il demande, et de quoi lui répondre sans quitter l'accueil. Une fois répondu, le suivant s'ouvre.
struct AnswersCard<Trailing: View>: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var title: String
    var items: [Home.Item]
    /// Le premier s'ouvre tout seul. Sinon, un clic l'ouvre.
    var opensFirst = true
    /// Monte pour écrire au premier.
    var focus = 0
    @ViewBuilder var trailing: Trailing
    @State private var chosen: String?
    @State private var all = false
    @State private var writes = 0
    /// Au-delà, la liste dépasserait ce qu'on lit d'un coup d'œil.
    private static var few: Int { 4 }

    /// Celui qu'on a choisi, celui à qui on avait commencé à répondre, ou le premier.
    private var current: String? {
        if let chosen, items.contains(where: { $0.id == chosen }) { return chosen }
        return (items.first { !box.replyText($0.id).isEmpty } ?? (opensFirst ? items.first : nil))?.id
    }

    var body: some View {
        let isWhole = all || items.count <= Self.few + 1, now = current
        HomeCard {
            HomeTitle(text: title, count: items.count) { trailing }
            ForEach(isWhole ? items : Array(items.prefix(Self.few))) { item in
                if item.id == now { AnswerBox(box: box, item: item, focus: writes, onSent: next).id(item.id).transition(.opacity) }
                else { HomeRow(box: box, item: item) { choose(item) }.transition(.opacity) }
            }
            if !isWhole { Button("Voir les \(items.count - Self.few) autres") { all = true }.buttonStyle(.pliQuiet) }
        }
        .animation(still ? nil : .snappy(duration: 0.24), value: now)
        .onChange(of: focus) { if now != nil { writes += 1 } }
        .onChange(of: box.givenBack.count) { chosen = box.givenBack.last }
    }

    private func choose(_ item: Home.Item) { chosen = item.id; write() }
    /// Le champ du suivant n'existe qu'une fois la carte ouverte.
    private func write() { Task { try? await Task.sleep(for: .milliseconds(60)); writes += 1 } }
    private func next() {
        chosen = nil
        if current != nil, opensFirst { write() } else { app.focusList += 1 }
    }
}
extension AnswersCard where Trailing == EmptyView {
    init(box: Mailbox, title: String, items: [Home.Item], opensFirst: Bool = true, focus: Int = 0) { self.init(box: box, title: title, items: items, opensFirst: opensFirst, focus: focus) { EmptyView() } }
}

/// Une personne, son message, et le champ pour lui répondre.
private struct AnswerBox: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var item: Home.Item
    var focus: Int
    var onSent: () -> Void
    @State private var question: Mailbox.Question?
    @State private var field: WritingField.Field?

    private var isChase: Bool { box.mine.wrote(item.message) }
    private var name: String { item.conversation.title }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            head
            VStack(alignment: .leading, spacing: 8) {
                said
                if let detour = question?.detour, !detour.isEmpty {
                    (Text("La réponse ira à ") + Text(detour.map(\.email).joined(separator: ", ")).fontWeight(.semibold).foregroundStyle(Theme.foreground) + Text(", pas à l’adresse de l’expéditeur."))
                        .font(.pli(12)).foregroundStyle(Theme.muted).lineLimit(2).textSelection(.enabled)
                }
                if box.isBegunElsewhere(item) {
                    HStack(spacing: 10) {
                        Text("Ta réponse est commencée dans la discussion.").font(.pli(13)).foregroundStyle(Theme.muted).lineLimit(2)
                        Spacer(minLength: 0)
                        Button("Continuer", action: open).buttonStyle(.pli).fixedSize()
                    }
                } else { writing }
            }.padding(.leading, 45)
        }
        .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 8)
        .task(id: item.message.id) { question = await box.question(item) }
        .animation(still ? nil : .easeOut(duration: 0.16), value: question)
    }

    private var head: some View {
        HStack(spacing: 6) {
            Button(action: open) {
                HStack(spacing: 11) {
                    Avatar(kind: item.conversation.kind, people: item.conversation.people, isService: item.conversation.isService, size: 34, ring: Theme.background)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 8) { Text(item.conversation.title).font(.pli(15, 700)); if item.isQuick { QuickMark() } }
                        Text(about).font(.pli(12.5)).foregroundStyle(Theme.muted)
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }.padding(.vertical, 4).contentShape(.rect)
            }.buttonStyle(.pliTouch(10, spread: 6)).tip("Ouvrir la discussion").accessibilityLabel("Ouvrir la discussion avec \(item.conversation.title)")
            HStack(spacing: 2) {
                if !isChase { IconButton(title: "À faire", symbol: "checklist", size: 30) { app.plan(item.conversation, message: item.message, only: item.threads) } }
                IconButton(title: "Me le rappeler", symbol: "clock", size: 30) { app.remind([item.conversation], only: item.threads) }
                IconButton(title: "C’est bon, retirer d’ici", symbol: "checkmark", size: 30) { box.settle(item) }
            }
        }
    }
    private var about: String {
        let now = box.clock(), subject = stripSubjectPrefix(item.message.subject)
        return [isChase ? "Sans réponse depuis \(Dates.span(item.message.date, now: now))" : Dates.list(item.message.date, now: now), subject.isEmpty ? nil : subject,
                question.flatMap { $0.files == 0 ? nil : plural($0.files, "fichier") }].compactMap { $0 }.joined(separator: " · ")
    }

    /// Son message, avec ce qu'il demande en plus foncé. Un clic ouvre la discussion, au complet.
    private var said: some View {
        let parts = question?.parts ?? [Excerpt.Part(text: item.text, hit: true)]
        let who = isChase ? "Toi : " : item.conversation.kind == .group ? "\(firstName(item.message.from)) : " : ""
        return Button(action: open) {
            parts.reduce(Text(who).foregroundStyle(Theme.muted)) { $0 + Text($1.text).fontWeight($1.hit ? .semibold : .regular).foregroundStyle($1.hit ? Theme.foreground : Theme.foreground.opacity(0.78)) }
                .font(.pli(14.5)).lineSpacing(2.5).lineLimit(9).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 10).background(Theme.fill, in: .rect(cornerRadius: 16, style: .continuous)).contentShape(.rect(cornerRadius: 16))
        }.buttonStyle(.pliTouch(16)).tip("Ouvrir la discussion").accessibilityLabel(who + parts.map(\.text).joined())
    }

    private var writing: some View {
        let key = item.id, text = Binding { box.replyText(key) } set: { box.setReplyText($0, key) }
        return HStack(alignment: .bottom, spacing: 6) {
            HStack(alignment: .bottom, spacing: 2) {
                WritingField(text: text, placeholder: isChase ? "Relancer \(name)…" : "Répondre à \(name)…", size: 14, maxHeight: 128, inset: NSSize(width: 0, height: 8), enterSends: box.preferences.enterSends, focus: focus,
                             label: isChase ? "Relancer \(name)" : "Répondre à \(name)") {
                    // Un fichier se joint là où on le voit : dans la discussion, avec ce qui est déjà écrit.
                    if $0.isEmpty { box.say(LocalFile.refused) } else { box.addFiles($0, key); open() }
                } onSend: { send() } onEscape: { app.focusList += 1 } onReady: { ready in Task { field = ready } }
                EmojiButton { field }.padding(.bottom, 3)
            }
            .padding(.leading, 14).padding(.trailing, 4).overlay { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Theme.border) }
            SendButton(enabled: box.hasAnswer(item)) { send() }
        }
        .tip(others.isEmpty ? "" : "Lue aussi par \(others)")
    }
    /// À plusieurs, qui d'autre lira la réponse.
    private var others: String { item.conversation.kind == .group ? "" : (question?.readers ?? []).filter { $0.email != item.message.from.email }.map(firstName).joined(separator: ", ") }

    private func send() {
        guard box.hasAnswer(item) else { return }
        Task { await box.answer(item); if box.replyText(item.id).isEmpty { onSent() } }
    }
    private func open() {
        box.open(item.conversation.key)
        // Le champ de réponse n'existe qu'une fois la discussion en place.
        Task { try? await Task.sleep(for: .milliseconds(120)); app.focusReply += 1 }
    }
}

/// Une question courte : deux minutes devraient suffire.
struct QuickMark: View {
    var body: some View {
        HStack(spacing: 3) { Image(systemName: "timer").font(.system(size: 9.5, weight: .semibold)); Text("Rapide") }.font(.pli(11, 650)).foregroundStyle(Theme.primary)
            .padding(.horizontal, 6).frame(height: 17).background(Theme.primary.opacity(0.12), in: .capsule).fixedSize().tip("Une question courte : 2 minutes devraient suffire")
    }
}
