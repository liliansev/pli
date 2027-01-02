import PliKit
import SwiftUI

/// Un e-mail en grand par-dessus la discussion : qui, quand, et tout ce que la bulle abrège.
struct FullEmail: View {
    @Environment(AppModel.self) private var app
    private var textSize: Double { Look.shared.textSize }
    var box: Mailbox
    var message: Message
    var close: () -> Void
    @State private var tall: CGFloat = 320
    @Environment(\.colorScheme) private var scheme
    @State private var unfolded = false
    @State private var original = false
    /// Une longue liste de destinataires repousserait le message hors de la carte.
    @State private var showsEveryone = false
    private static let few = 6

    private var rows: [(String, [Address])] { [("De", [message.from]), ("Répondre à", Replying.detour(message, mine: box.mine)), ("À", message.to), ("Cc", message.cc), ("Cci", message.bcc)].filter { !$0.1.isEmpty } }

    var body: some View {
        let letter = Reader.letter(message)
        // Une photo glissée dans un simple message n'a plus sa place dans le texte : elle rejoint les pièces jointes.
        let pieces = box.pieces(of: message, inPlace: letter == nil || original)
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) { head; Spacer(minLength: 0); tools }.padding(.leading, 26).padding(.trailing, 16).padding(.top, 18).padding(.bottom, 14)
            Theme.border.frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let code = box.verificationCode(message) {
                        CodeCopy(code: code, paper: Theme.accent).padding(.horizontal, 26).padding(.top, 16)
                    }
                    if let letter, !original { reading(letter) } else { page }
                    if letter != nil { Button(original ? "Revenir à la version lisible" : "Voir la mise en page d’origine") { original.toggle() }.buttonStyle(.pliWord(Theme.muted)).font(.pli(12.5, 500)).padding(.horizontal, 26).padding(.vertical, 14) }
                    if !pieces.isEmpty { EnclosureCard(box: box, pieces: pieces, most: 340) { EmptyView() }.padding(.horizontal, 26).padding(.vertical, 16) }
                }.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
            }.frame(maxHeight: tall)
        }.frame(maxWidth: 760)
    }

    private var tools: some View {
        HStack(spacing: 2) {
            if !box.isElsewhere {
                // Petite fenêtre : le mot serait coupé, et le sujet aussi.
                if app.isSingle { tool("Répondre dans la discussion", "arrowshape.turn.up.left") { close(); reply() } }
                else { Button("Répondre", systemImage: "arrowshape.turn.up.left") { close(); reply() }.buttonStyle(.pliQuiet).fixedSize().tip("Répondre dans la discussion").padding(.trailing, 6) }
            }
            if let todo = box.sortingTodo { tool("C’est fait (E)", "checkmark.circle") { close(); box.finish(todo) }.keyboardShortcut("e", modifiers: []).padding(.trailing, 2) }
            else if isInInbox { tool("Archiver (E)", "archivebox") { close(); box.dismiss(box.selected, .archive) }.keyboardShortcut("e", modifiers: []).padding(.trailing, 2) }
            tool("Transférer", "arrowshape.turn.up.right") { close(); app.compose(forward: message) }
            if Reader.letter(message) == nil, !message.html.isEmpty, scheme == .dark, Look.shared.darkensMail {
                tool(app.plainMails.contains(message.id) ? "Adapter les couleurs au mode sombre" : "Voir les couleurs d’origine", "circle.lefthalf.filled") { app.toggleColors(message.id) }
            }
            if !box.mine.contains(message.from.email), !box.isElsewhere { tool("Créer une règle", "wand.and.stars") { close(); app.rule(for: message.from) } }
            CloseButton(keys: "Espace ou Échap", close: close).padding(.leading, 6)
        }
    }
    /// La discussion ouverte derrière est encore à traiter : on peut la ranger d'ici, et passer à la suivante.
    private var isInInbox: Bool { !box.isElsewhere && box.selection.count == 1 && box.timeline.contains { $0.id == message.id } && box.selected.contains { $0.threads.contains(where: \.inInbox) } }
    private func tool(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        IconButton(title: title, symbol: symbol, size: 30, action: run)
    }

    private func reply() {
        guard let key = box.openKey, box.timeline.contains(where: { $0.id == message.id }) else {
            let to = Replying.recipients(message, mine: box.mine)
            return app.compose(to: to.to + to.cc, from: box.sender(of: message.meta), subject: "Re: \(stripSubjectPrefix(message.subject))")
        }
        var reply = box.reply(key)
        (reply.target, reply.toAll) = (message, true)
        box.setReply(reply, key)
        app.showMain()
        app.focusReply += 1
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(message.subject.isEmpty ? "Sans objet" : message.subject).font(.pli(18, 700)).accessibilityAddTraits(.isHeader)
            let date = Dates.full(message.date)
            Text(date.capitalizedFirst).font(.pli(12.5)).foregroundStyle(Theme.muted)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 3) {
                ForEach(rows, id: \.0) { name, list in
                    GridRow {
                        Text(name).foregroundStyle(Theme.muted)
                        if list.count <= Self.few + 1 { Text(people(name, list)) }
                        else if showsEveryone { ScrollView { Text(people(name, list)).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 110) }
                        else {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(people(name, Array(list.prefix(Self.few))))
                                Button("et \(list.count - Self.few) autres") { showsEveryone = true }.buttonStyle(.pliWord(Theme.primary)).fontWeight(.semibold)
                            }
                        }
                    }
                }
            }.font(.pli(12.5)).padding(.top, 8)
        }.textSelection(.enabled)
    }
    private func people(_ row: String, _ list: [Address]) -> AttributedString {
        var out = AttributedString()
        for (i, person) in list.enumerated() {
            if i > 0 { out += AttributedString(", ") }
            var name = AttributedString(person.name.isEmpty ? person.email : person.name)
            if row == "De", !box.mine.contains(person.email) { name.foregroundColor = Theme.name(Hue.of(person.email)); name.font = .pli(12.5, 700) }
            out += name
            if !person.name.isEmpty { out += AttributedString(" <\(person.email)>") }
        }
        return out
    }

    @ViewBuilder private var page: some View {
        if message.html.isEmpty { Text(message.text).font(.pli(textSize)).textSelection(.enabled).padding(26) } else { MailWeb(box: box, message: message, full: true, entries: [[.copyText(message, box), .print(message, box)]]) }
    }

    /// Le message et sa signature d'abord. Ce qu'il cite est replié : c'est déjà dans la discussion.
    private func reading(_ letter: Letter) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if letter.segments.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                BubbleText(text: BubbleText.render(letter.segments, size: textSize + 1, color: Theme.Ink.bubble, link: Theme.Ink.link)).frame(maxWidth: 640, alignment: .leading)
            } else { Text(box.blank(message)).italic().foregroundStyle(Theme.muted) }
            if !letter.signature.isEmpty { SignatureText(segments: letter.signature, size: textSize - 0.5).frame(maxWidth: 640, alignment: .leading) }
            if !letter.history.isEmpty {
                Button { unfolded.toggle() } label: {
                    HStack(spacing: 6) {
                        Text(letter.history.count > 1 ? "\(letter.history.count) messages précédents" : "Message précédent")
                        Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .bold)).rotationEffect(.degrees(unfolded ? 180 : 0))
                    }.font(.pli(12.5, 600)).padding(.horizontal, 12).frame(height: 30).background(Theme.secondary, in: .rect(cornerRadius: 9)).contentShape(.rect)
                }.buttonStyle(.pliAction(9)).accessibilityValue(unfolded ? "ouvert" : "replié")
                if unfolded { history(letter.history) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 26).padding(.vertical, 20)
    }

    /// Les messages cités se lisent comme la discussion : les miens en jaune à droite, chacun des autres avec sa couleur.
    private func history(_ list: [Quoted]) -> some View {
        let known = [message.from] + message.to + message.cc + [Address(name: box.me.name, email: box.me.email)]
        return VStack(spacing: 10) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, quoted in
                let author = Reader.author(quoted, known: known)
                let fromMe = box.mine.contains(author.email.lowercased())
                VStack(alignment: .leading, spacing: 8) {
                    if !quoted.who.isEmpty || !quoted.when.isEmpty {
                        HStack(spacing: 9) {
                            if !quoted.who.isEmpty, !fromMe { Avatar(kind: .person, people: [author], size: 28).environment(\.trustsSenders, false) }
                            VStack(alignment: .leading, spacing: 0) {
                                if !quoted.who.isEmpty { Text(fromMe ? "Toi" : displayName(author)).font(.pli(12.5, 700)).foregroundStyle(fromMe ? Theme.onMine : Theme.name(Hue.of(author.email))) }
                                if !quoted.when.isEmpty { Text(quoted.when.capitalizedFirst).font(.pli(12)).foregroundStyle(fromMe ? Theme.mineMuted : Theme.muted) }
                            }
                        }
                    }
                    BubbleText(text: BubbleText.render(quoted.segments, size: textSize, color: fromMe ? Theme.Ink.mine : Theme.Ink.bubble, link: fromMe ? nil : Theme.Ink.link))
                }
                .padding(.horizontal, 14).padding(.vertical, 11).onPaper(fromMe)
                .background { BubbleShape(fromMe: fromMe, tail: true).fill(fromMe ? Theme.mine : Theme.bubble).bubbleShadow() }
                .frame(maxWidth: 560, alignment: fromMe ? .trailing : .leading).frame(maxWidth: .infinity, alignment: fromMe ? .trailing : .leading)
            }
        }.padding(12).background(Theme.chat, in: .rect(cornerRadius: 16))
    }
}

extension Entry {
    @MainActor static func copyText(_ message: Message, _ box: Mailbox) -> Entry {
        Entry("Copier le texte", "doc.on.doc") {
            NSPasteboard.copy(Reader.plain(message))
            box.say("Texte copié")
        }
    }
}
