import PliKit
import SwiftUI

/// Un e-mail en grand : qui, quand, et tout ce que la bulle abrège. Un e-mail mis en page s'agrandit à deux doigts.
struct FullEmail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    var message: Message
    /// Les adresses se montrent en touchant l'expéditeur.
    @State private var showsPeople = false
    @State private var original = false
    @State private var unfolded = false

    private var rows: [(String, [Address])] { [("De", [message.from]), ("Répondre à", Replying.detour(message, mine: box.mine)), ("À", message.to), ("Cc", message.cc), ("Cci", message.bcc)].filter { !$0.1.isEmpty } }

    var body: some View {
        let letter = original ? nil : Reader.letter(message)
        // Une photo glissée dans un simple message n'a plus sa place dans le texte : elle rejoint les pièces jointes.
        let pieces = box.pieces(of: message, inPlace: letter == nil)
        let isPage = letter == nil && !message.html.isEmpty
        NavigationStack {
            Group {
                if isPage {
                    VStack(spacing: 0) {
                        // Vingt destinataires dépliés ne chassent pas l'e-mail de l'écran.
                        Capped { head(titled: !Reader.showsSubject(message)) }
                        Theme.border.frame(height: 1)
                        MailWeb(box: box, message: message, isFull: true, isTall: .constant(false), sheet: .constant(nil))
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            head()
                            Theme.border.frame(height: 1)
                            if let letter { reading(letter) } else { Text(message.text).font(.pli(16)).lineSpacing(3).textSelection(.enabled).padding(20) }
                            if !pieces.isEmpty { EnclosureCard(box: box, pieces: pieces, most: 340) { EmptyView() }.padding(.horizontal, 16).padding(.bottom, 24) }
                        }
                    }
                }
            }
            .background(Theme.background).navigationBarTitleDisplayMode(.inline)
            // Une pièce jointe qui ne s'ouvre pas le dit ici, pas derrière la feuille.
            .safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar(box: box).padding(.vertical, box.notice == nil ? 0 : 8) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { dismiss() } label: { TopIcon("Fermer", "xmark") } }
                ToolbarItem(placement: .topBarTrailing) { Menu { menu } label: { TopIcon("Autres actions", "ellipsis") } }
                if !box.isElsewhere {
                    ToolbarSpacer(.flexible, placement: .bottomBar)
                    ToolbarItem(placement: .bottomBar) { Button("Répondre", systemImage: "arrowshape.turn.up.left", action: reply).labelStyle(.titleAndIcon).font(.pli(15, 650)) }
                }
            }
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Transférer", systemImage: "arrowshape.turn.up.right") { leave { app.write(forward: message) } }
        ShareLink("Partager le texte", item: Reader.plain(message))
        if Reader.letter(message) != nil, !message.html.isEmpty { Button(original ? "Revenir à la version lisible" : "Voir la mise en page d’origine", systemImage: "doc.richtext") { original.toggle() } }
        if original || Reader.letter(message) == nil, !message.html.isEmpty, scheme == .dark, Look.shared.darkensMail {
            Button(app.plainMails.contains(message.id) ? "Adapter les couleurs au mode sombre" : "Voir les couleurs d’origine", systemImage: "circle.lefthalf.filled") { app.plainMails.formSymmetricDifference([message.id]) }
        }
    }
    /// Une feuille n'en ouvre pas une autre tant qu'elle n'est pas partie.
    private func leave(_ run: @escaping () -> Void) {
        dismiss()
        Task { try? await Task.sleep(for: .milliseconds(450)); run() }
    }
    private func reply() {
        guard let key = box.openKey, box.timeline.contains(where: { $0.id == message.id }) else {
            let to = Replying.recipients(message, mine: box.mine)
            return leave { app.write(to: to.to + to.cc, subject: "Re: \(stripSubjectPrefix(message.subject))") }
        }
        var reply = box.reply(key)
        (reply.target, reply.toAll) = (message, true)
        box.setReply(reply, key)
        leave { app.focusReply += 1 }
    }

    /// Le titre, sauf si l'e-mail l'affiche lui-même juste dessous.
    private func head(titled: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if titled { Text(message.subject.isEmpty ? "Sans objet" : message.subject).font(.pli(18, 700)).lineLimit(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader) }
            Button { withAnimation(.snappy(duration: 0.2)) { showsPeople.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(displayName(message.from)).font(.pli(14, 650)).foregroundStyle(box.mine.contains(message.from.email) ? Theme.foreground : Theme.name(Hue.of(message.from.email)))
                    Text(Dates.list(message.date)).font(.pli(14)).foregroundStyle(Theme.muted)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.muted).rotationEffect(.degrees(showsPeople ? 180 : 0)).accessibilityHidden(true)
                }.lineLimit(1).frame(minHeight: 44).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityHint(showsPeople ? "Cacher les adresses" : "Voir les adresses")
            if showsPeople {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(rows, id: \.0) { name, list in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(name).font(.pli(12)).foregroundStyle(Theme.muted)
                            Text(list.prefix(20).map { $0.name.isEmpty ? $0.email : "\($0.name) <\($0.email)>" }.joined(separator: ", ") + (list.count > 20 ? " et \(list.count - 20) autres" : "")).font(.pli(14)).textSelection(.enabled)
                        }
                    }
                    let date = Dates.full(message.date)
                    Text(date.prefix(1).uppercased() + date.dropFirst()).font(.pli(12)).foregroundStyle(Theme.muted)
                }.fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 12)
    }

    /// Le message et sa signature d'abord. Ce qu'il cite est replié : c'est déjà dans la discussion.
    private func reading(_ letter: Letter) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if letter.segments.contains(where: { !$0.text.allSatisfy(\.isWhitespace) }) { BubbleText(id: "\(message.id)/grand", segments: letter.segments, size: 18).textSelection(.enabled) }
            else { Text(box.blank(message)).italic().foregroundStyle(Theme.muted) }
            if !letter.signature.isEmpty { SignatureText(id: "\(message.id)/grand", segments: letter.signature).textSelection(.enabled) }
            if !letter.history.isEmpty {
                Button(unfolded ? "Cacher ce qui précède" : letter.history.count > 1 ? "Voir les \(letter.history.count) messages précédents" : "Voir le message précédent") { unfolded.toggle() }.buttonStyle(.pli(.soft))
                if unfolded { history(letter.history) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
    }

    /// Les messages cités se lisent comme la discussion : les miens à droite, chacun des autres avec sa couleur.
    private func history(_ list: [Quoted]) -> some View {
        let known = [message.from] + message.to + message.cc + [Address(name: box.me.name, email: box.me.email)]
        return VStack(spacing: 12) {
            ForEach(Array(list.enumerated()), id: \.offset) { i, quoted in
                let author = Reader.author(quoted, known: known), fromMe = box.mine.contains(author.email.lowercased())
                VStack(alignment: .leading, spacing: 8) {
                    if !quoted.who.isEmpty || !quoted.when.isEmpty {
                        VStack(alignment: .leading, spacing: 1) {
                            if !quoted.who.isEmpty { Text(fromMe ? "Toi" : displayName(author)).font(.pli(13, 700)).foregroundStyle(fromMe ? Theme.onMine : Theme.name(Hue.of(author.email))) }
                            if !quoted.when.isEmpty { Text(quoted.when.prefix(1).uppercased() + quoted.when.dropFirst()).font(.pli(12)).foregroundStyle(fromMe ? Theme.mineMuted : Theme.muted) }
                        }
                    }
                    BubbleText(id: "\(message.id)/cité \(i)", segments: quoted.segments, size: 16, ink: fromMe ? Theme.onMine : Theme.foreground, link: fromMe ? Theme.onMine : Theme.link)
                }
                .padding(.horizontal, 14).padding(.vertical, 12).onPaper(fromMe)
                .background { BubbleShape(fromMe: fromMe, tail: true).fill(fromMe ? Theme.mine : Theme.bubble).bubbleShadow() }
                .frame(maxWidth: .infinity, alignment: fromMe ? .trailing : .leading)
            }
        }.padding(12).background(Theme.chat, in: .rect(cornerRadius: 20))
    }
}
