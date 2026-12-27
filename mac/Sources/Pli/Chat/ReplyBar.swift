import PliKit
import SwiftUI

/// Le champ de réponse d'une discussion, avec le sujet dans lequel elle partira.
struct ReplyBar: View {
    var box: Mailbox
    var key: String
    var focus: Int
    var size: CGFloat
    var onSent: () -> Void
    @Environment(AppModel.self) private var app
    @State private var field: WritingField.Field?

    var body: some View {
        let reply = box.reply(key)
        let text = Binding { box.replyText(key) } set: { box.setReplyText($0, key) }
        VStack(alignment: .leading, spacing: 7) {
            if let target = reply.target { quoted(target, all: reply.toAll) } else { topic(reply) }
            detour
            if !reply.files.isEmpty {
                FileChips(names: reply.files.map { ($0.id.uuidString, $0.name, $0.mime, $0.data.count) }) { id in update { $0.files.removeAll { $0.id.uuidString == id } } }
            }
            HStack(alignment: .bottom, spacing: 6) {
                IconButton(title: "Joindre un fichier", symbol: "paperclip", size: 34) { Task { let (files, problem) = await LocalFile.choose(); box.addFiles(files, key); if let problem { box.say(problem) } } }
                HStack(alignment: .bottom, spacing: 2) {
                    WritingField(text: text, placeholder: "Répondre…", size: size, maxHeight: 170, inset: NSSize(width: 0, height: 8), enterSends: box.preferences.enterSends, focus: focus, label: "Écrire un message") {
                        if $0.isEmpty { box.say(LocalFile.refused) } else { box.addFiles($0, key) }
                    } onSend: { send() } onEscape: {
                        if reply.target != nil { update { $0.target = nil } }
                        else if app.isSingle, box.sorting == nil { box.close() }
                        else { app.focusList += 1 }
                    } onReady: { ready in Task { field = ready } }
                    .help("Répondre (R ou Entrée)")
                    EmojiButton { field }.padding(.bottom, 3)
                }
                .padding(.leading, 14).padding(.trailing, 4).background(Theme.fill, in: .rect(cornerRadius: 17))
                SendButton(enabled: box.canSend(key)) { send() }
            }
        }
        .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 12).frame(maxWidth: 1000)
    }

    /// L'expéditeur demande qu'on lui réponde ailleurs. C'est courant, et c'est aussi comme ça qu'on détourne une réponse : autant le voir.
    @ViewBuilder private var detour: some View {
        let list = box.detour(key).map(\.email)
        if !list.isEmpty {
            (Text("La réponse ira à ") + Text(list.joined(separator: ", ")).fontWeight(.semibold).foregroundStyle(Theme.foreground) + Text(", pas à l’adresse de l’expéditeur."))
                .font(.pli(12)).foregroundStyle(Theme.muted).lineLimit(2).padding(.leading, 4).textSelection(.enabled)
        }
    }

    private func update(_ change: (inout Reply) -> Void) {
        var next = box.reply(key)
        change(&next)
        box.setReply(next, key)
    }
    private func send() { Task { await box.sendReply(key); onSent() } }

    private func quoted(_ message: Message, all: Bool) -> some View {
        let readers = box.readers(of: message, all: all).map(firstName)
        return HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("Réponse à \(box.mine.wrote(message.meta) ? "ton message" : displayName(message.from))\(all ? "" : ", en privé")\(readers.isEmpty ? "" : ", avec \(readers.joined(separator: ", "))")").font(.pli(12.5, 600))
                Text(message.snippet).font(.pli(12.5)).foregroundStyle(Theme.muted)
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 11).padding(.vertical, 6).background(Theme.fill, in: .rect(cornerRadius: 10))
            IconButton(title: "Annuler la réponse", symbol: "xmark") { update { $0.target = nil } }
        }
    }

    /// Un échange à plusieurs dit qui d'autre lira la réponse.
    private func title(_ thread: ThreadSummary) -> String {
        let others = box.others(in: thread)
        return others.isEmpty ? subjectOf(thread) : "\(subjectOf(thread)), avec \(others.map(firstName).joined(separator: ", "))"
    }

    @ViewBuilder private func topic(_ reply: Reply) -> some View {
        let threads = Array((box.current?.threads ?? []).reversed().prefix(20))
        let now = box.topic(key)
        HStack(spacing: 6) {
            if let hue = now.flatMap({ box.hues[$0.id] }) { Circle().fill(Theme.name(hue)).frame(width: 8, height: 8).accessibilityHidden(true) }
            Text("Sujet").font(.pli(12)).foregroundStyle(Theme.muted)
            if threads.isEmpty { Text("Nouveau sujet").font(.pli(12, 600)) } else { Menu {
                Picker("Répondre dans le sujet", selection: Binding { now?.id ?? "" } set: { id in update { $0.topic = .thread(id) } }) {
                    ForEach(threads) { Text(title($0)).tag($0.id) }
                }.pickerStyle(.inline)
                Divider()
                Button("Nouveau sujet", systemImage: "plus") { update { $0.topic = .new } }
            } label: {
                HStack(spacing: 5) {
                    Text(now.map(title) ?? "Nouveau sujet").font(.pli(12, 600)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.muted)
                }.padding(.horizontal, 6).frame(height: 24).contentShape(.rect).accessibilityElement(children: .combine)
            }
                .menuStyle(.button).buttonStyle(.pliTouch(7)).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true).padding(.leading, -4).help("Choisir le sujet de ta réponse").accessibilityLabel("Sujet de la réponse").accessibilityValue(now.map(title) ?? "Nouveau sujet") }
            if now == nil {
                TextField("Objet", text: Binding { box.reply(key).subject } set: { subject in update { $0.subject = subject } }).textFieldStyle(.plain).font(.pli(12.5, 500))
                    .padding(.horizontal, 9).frame(height: 26).background(Theme.fill, in: .rect(cornerRadius: 8)).accessibilityLabel("Objet du nouveau sujet")
            } else { Spacer(minLength: 0) }
        }.frame(height: 26).padding(.leading, 4)
    }
}
