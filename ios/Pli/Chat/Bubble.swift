import PliKit
import SwiftUI
import UIKit

private let reactionEmojis = ["👍", "❤️", "😂", "😮", "🙏", "🎉"]

/// Un message. Un appui long donne ce qu'on peut en faire.
struct Bubble: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    var item: TimelineItem
    var parsed: MessageBody?
    /// Ce que la discussion montre d'un coup, sous le titre du dernier message : c'est lui qu'on vient lire. Rien pour les autres.
    var space: CGFloat?
    /// Largeur disponible dans la discussion.
    var room: CGFloat
    var isMarked: Bool
    /// Cet e-mail porte lui-même le titre de son sujet : aucune étiquette au-dessus, donc ses actions sont ici.
    var isTitled = false
    var reply: (Message, Bool) -> Void
    var jump: (String) -> Void
    /// La bulle va changer de hauteur ; vrai quand elle se replie.
    var hold: (Bool) -> Void
    /// Seule sa signature va se montrer, ou se cacher.
    var holdFoot: () -> Void
    /// Ce message est déplié dans la discussion.
    @State private var isOpen = false
    /// Un e-mail mis en page dit lui-même s'il dépasse : seule sa page connaît sa hauteur.
    @State private var isTall: Bool?
    /// La place qu'il avait en étant le dernier : l'arrivée d'une réponse ne le replie pas sous les yeux.
    @State private var stays: CGFloat?
    /// Le fond de l'e-mail, prolongé jusqu'au pied de la bulle.
    @State private var sheet: Color?

    /// La plus grande largeur d'un message écrit.
    static func share(_ room: CGFloat) -> CGFloat { min(room * 0.84, 560) }

    private var fromMe: Bool { box.mine.wrote(item.meta) }
    private var isGroup: Bool { item.isShared }
    /// Dans un groupe, le premier message d'une suite porte le nom de qui l'écrit.
    private var isNamed: Bool { isGroup && !fromMe && item.head }
    /// En sombre, un e-mail mis en page n'a pas de cadre à ma couleur : il est à droite, avec sa coche.
    private var inked: Bool { fromMe && !(scheme == .dark && parsed == .rich) }
    private var trashed: Bool { box.view == "TRASH" && !box.isSearching }
    /// À qui d'autre que moi ce message est parti.
    private var others: [Address] { (item.meta.to + item.meta.cc).filter { !box.mine.contains($0.email) && $0.email != item.meta.from.email } }
    /// Dans un groupe, un message qui n'est allé qu'à une personne.
    private var isPrivate: Bool { isGroup && others.count == (fromMe ? 1 : 0) && !item.meta.to.isEmpty && !item.meta.bulk }
    private var starred: Bool { item.meta.has("STARRED") }

    var body: some View {
        let pieces = item.message.map { box.pieces(of: $0, inPlace: parsed == .rich) } ?? Pieces()
        VStack(alignment: fromMe ? .trailing : .leading, spacing: 5) {
            let speaks = speaks(pieces)
            if speaks { bubble(parsed, pieces) }
            if !pieces.isEmpty { enclosures(pieces, alone: !speaks) }
        }
        .overlay(alignment: fromMe ? .bottomTrailing : .bottomLeading) { reactions }
        .overlay(alignment: fromMe ? .trailing : .leading) {
            Capsule().fill(Theme.vivid).frame(width: 3).padding(.vertical, 4)
                .offset(x: fromMe ? 9 : -9).opacity(isMarked ? 1 : 0)
                .animation(.easeOut(duration: 0.18), value: isMarked)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: fromMe ? .trailing : .leading)
        .padding(.bottom, item.reactions.isEmpty ? 0 : 26)
    }

    /// Un dernier message prend ce qui reste une fois ses pièces jointes posées dessous : elles aussi se voient sans défiler.
    private func crop(_ pieces: Pieces, _ most: CGFloat, _ margin: CGFloat) -> Crop {
        (space ?? stays).map { .roomy($0 - min(EnclosureCard<EmptyView>.height(pieces, most), 230) - margin) } ?? .small
    }
    /// Un message qui n'apporte que des fichiers n'a pas de bulle vide au-dessus d'eux.
    private func speaks(_ pieces: Pieces) -> Bool {
        guard !pieces.isEmpty, case .text(let text) = parsed else { return true }
        return !text.plain.isEmpty || text.forwarded || item.quoted != nil || box.mine.usurped(item.meta)
    }

    /* --- Contenu --- */

    /// Ce qu'il faut savoir d'un message avant de dessiner sa bulle.
    private struct Plan {
        var isRich: Bool
        /// Rien que des émojis : ils se montrent en grand, sans bulle.
        var bare: String?
        /// Sa plus grande largeur.
        var most: CGFloat
        var sign: [Segment]
        var crop: Crop
        /// Un message écrit, trop long pour se montrer en entier.
        var isCut: Bool
        /// Ses images attendent mon accord.
        var waits: Bool
        var hasTail: Bool
        /// L'heure se pose au bout de sa dernière ligne.
        var endsWithTime: Bool
    }
    private func plan(_ parsed: MessageBody?, _ pieces: Pieces) -> Plan {
        let isRich = parsed == .rich, plain: MessageBody.Plain? = if case .text(let text) = parsed { text } else { nil }
        let bare = plain.flatMap { $0.emojiOnly && pieces.isEmpty && item.quoted == nil ? $0.plain : nil }
        let most = isRich ? min(room, 620) : Self.share(room)
        // La mienne, je la connais.
        let sign = fromMe ? [] : item.message.map(Reader.signature) ?? []
        let crop = crop(pieces, most, isRich ? 0 : 40)
        let isCut = bare == nil && plain.map { crop.isExceeded(by: $0.plain, item.id, width: most - 24) } == true
        return Plan(
            isRich: isRich, bare: bare, most: most, sign: sign, crop: crop, isCut: isCut,
            waits: isRich && item.message.map { ShowImages.isNeeded(for: $0, box, app) } == true,
            // Une carte n'est pas une parole : pas de pointe.
            hasTail: item.tail && pieces.isEmpty && !isRich,
            endsWithTime: plain.map { !$0.plain.isEmpty && !$0.forwarded } == true && bare == nil && !isCut && sign.isEmpty && !isPrivate)
    }

    private func bubble(_ parsed: MessageBody?, _ pieces: Pieces) -> some View {
        let plan = plan(parsed, pieces), hasPaper = plan.bare == nil, shape = BubbleShape(fromMe: fromMe, tail: plan.hasTail)
        let tall = isTall ?? (plan.isRich && (app.pages.size(item.id, width: plan.most)?.shown ?? 0) > plan.crop.most)
        return BubbleLayout(most: plan.most) {
            if isNamed { Text(displayName(item.meta.from)).font(.pli(13, 600)).foregroundStyle(Theme.name(Hue.of(item.meta.from.email))).padding(.horizontal, 12).padding(.top, 9) }
            if box.mine.usurped(item.meta) { Label("Porte ton adresse, mais ne vient pas de ton compte", systemImage: "exclamationmark.shield").font(.pli(13, 550)).foregroundStyle(Theme.muted).padding(.horizontal, 12).padding(.top, 10) }
            if let quoted = item.quoted { quote(quoted) }
            if let message = item.message, let parsed { content(message, parsed, plan, pieces, tall: tall) }
            else { Text(item.meta.snippet.isEmpty ? "Message indisponible" : item.meta.snippet).font(.pli(16)).lineLimit(3).padding(.horizontal, 12).padding(.top, 10) }
            if isOpen, !plan.sign.isEmpty { SignatureText(id: item.id, segments: plan.sign).padding(.horizontal, 12).padding(.top, 12) }
            if plan.isRich, let message = item.message, tall {
                mailFoot(message, waits: plan.waits).fillsBubble()
            } else if plan.waits, let message = item.message {
                foot { wide in ShowImages(box: box, message: message, isShort: !wide) }.fillsBubble()
            }
            else if plan.isCut { foot { _ in Button(isOpen ? "Voir moins" : "Voir plus", action: unfold) }.fillsBubble() }
            else if !plan.sign.isEmpty { foot { _ in Button(isOpen ? "Voir moins" : "Voir plus") { holdFoot(); isOpen.toggle() } }.fillsBubble() }
            else if !plan.endsWithTime { stamp.foregroundStyle(hasPaper && inked ? Theme.mineMuted : Theme.muted).padding(.horizontal, plan.isRich ? MailWeb.inset : 12).padding(.top, 3).padding(.bottom, 9).trailingInBubble() }
        }
        .fixedSize(horizontal: false, vertical: true)
        // L'heure au bout de la dernière ligne, dans le coin : une réponse courte tient sur une seule ligne.
        .overlay(alignment: .bottomTrailing) { if plan.endsWithTime { stamp.foregroundStyle(inked ? Theme.mineMuted : Theme.muted).padding(.trailing, 12).padding(.bottom, 6) } }
        .foregroundStyle(inked && hasPaper ? Theme.onMine : Theme.foreground).onPaper(inked && hasPaper)
        .background { if hasPaper { shape.fill(inked ? Theme.mine : sheet ?? Theme.bubble).bubbleShadow() } }
        .contentShape(.contextMenuPreview, shape)
        .contextMenu { if let message = item.message { menu(message) } }
        .accessibilityActions { if let message = item.message { deeds(message) } }
        .onChange(of: space, initial: true) { if let space { stays = space } }
        .accessibilityElement(children: .contain).accessibilityLabel("\(fromMe ? "Toi" : displayName(item.meta.from)), \(Dates.full(item.meta.date))")
    }

    private func unfold() {
        hold(isOpen)
        isOpen.toggle()
    }

    /// Le chevron garde sa place au centre, même quand les images apparaissent.
    private func mailFoot(_ message: Message, waits: Bool) -> some View {
        HStack(spacing: 4) {
            HStack(spacing: 0) {
                if waits {
                    ViewThatFits(in: .horizontal) {
                        ShowImages(box: box, message: message).fixedSize()
                        ShowImages(box: box, message: message, isShort: true)
                    }
                }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity)
            Button(action: unfold) {
                Image(systemName: "chevron.down").font(.system(size: 16, weight: .semibold))
                    .rotationEffect(.degrees(isOpen ? 180 : 0)).motion(.easeInOut(duration: 0.18), value: isOpen)
                    .frame(width: 44, height: 44)
            }
            .foregroundStyle(inked ? Theme.onMine : Theme.primary)
            .accessibilityLabel(isOpen ? "Voir moins" : "Lire en entier")
            stamp.fixedSize().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .buttonStyle(.word).font(.pli(14, 650)).foregroundStyle(inked ? Theme.mineMuted : Theme.muted)
        .padding(.horizontal, MailWeb.inset).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func quote(_ quoted: MessageMeta) -> some View {
        Button { jump(quoted.id) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(displayName(quoted.from)).font(.pli(13, 600))
                Text(quoted.snippet).font(.pli(13)).opacity(0.8).lineLimit(2).multilineTextAlignment(.leading)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8).background(.primary.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous)).contentShape(.rect)
        }.buttonStyle(.plain).frame(minWidth: 190).padding([.horizontal, .top], 6).fillsBubble().accessibilityLabel("Répond à \(displayName(quoted.from)) : \(quoted.snippet)")
    }

    @ViewBuilder private func content(_ message: Message, _ parsed: MessageBody, _ plan: Plan, _ pieces: Pieces, tall: Bool) -> some View {
        switch parsed {
        case .rich:
            // La page à lire démarre dès le premier tracé, avant la mesure du défilement.
            let target = box.aim ?? box.firstUnread ?? box.timeline.last?.id
            let first = item.quoted == nil && !isNamed && !box.mine.usurped(item.meta)
            MailWeb(box: box, message: message, width: plan.most, crop: plan.crop, expanded: isOpen, isTall: Binding(get: { tall }, set: { isTall = $0 }), sheet: $sheet, rounding: first ? BubbleShape.radius : 0, isTarget: item.id == target, open: unfold).frame(width: plan.most)
        case .text(let text):
            if let bare = plan.bare { Text(bare).font(.system(size: 52)).padding(.horizontal, 4) }
            else if !text.plain.isEmpty {
                // Coupé, il garde cette hauteur. Et l'heure veut sa place au bout de la dernière ligne.
                let kept = plan.isCut && !isOpen ? plan.crop.kept : nil, tail = plan.endsWithTime ? StampSize.width(Dates.timeOf(item.meta.date), checked: fromMe, starred: starred) : 0
                BubbleText(id: item.id, segments: text.segments, ink: inked ? Theme.onMine : Theme.foreground, link: inked ? Theme.onMine : Theme.link, tail: tail)
                    .frame(height: kept, alignment: .top).clipped()
                    .overlay(alignment: .bottom) { if kept != nil { Veil(color: inked ? Theme.mine : Theme.bubble).environment(\.colorScheme, scheme).allowsHitTesting(false) } }
                    .padding(.horizontal, 12).padding(.top, isNamed && item.quoted == nil ? 3 : 8).padding(.bottom, tail > 0 ? 8 : 0)
            } else if pieces.isEmpty, !text.forwarded { Text(box.blank(message)).font(.pli(16)).italic().opacity(0.75).padding(.horizontal, 12).padding(.top, 10) }
            if text.forwarded {
                Button { app.reading = message } label: {
                    Label("Lire le message transféré", systemImage: "arrowshape.turn.up.right").font(.pli(14, 600)).padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).background(.primary.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous)).contentShape(.rect)
                }.buttonStyle(.plain).frame(minWidth: 250).padding([.horizontal, .top], 6).fillsBubble()
            }
        }
    }

    /// Sous la bulle, du même côté qu'elle. `alone` : rien d'autre ne dit de qui ni quand.
    private func enclosures(_ pieces: Pieces, alone: Bool) -> some View {
        let author = alone && isNamed ? item.meta.from : nil
        return EnclosureCard(box: box, pieces: pieces, most: Self.share(room), author: author) {
            if alone { let onPicture = pieces.files.isEmpty && author == nil; stamp.foregroundStyle(onPicture ? .white : Theme.muted).padding(.horizontal, onPicture ? 9 : 14).padding(.top, 2).padding(.bottom, onPicture ? 2 : 9) }
        }
        .contextMenu { if let message = item.message { menu(message) } }
    }

    /// La suite du message à gauche, l'heure dans son coin.
    private func foot(@ViewBuilder _ actions: @escaping (_ wide: Bool) -> some View) -> some View {
        func line(_ wide: Bool) -> some View {
            HStack(alignment: .center, spacing: 18) {
                HStack(spacing: 18) { actions(wide) }.buttonStyle(.word).font(.pli(14, 650)).foregroundStyle(inked ? Theme.onMine : Theme.primary).fixedSize()
                Spacer(minLength: 0)
                stamp.foregroundStyle(inked ? Theme.mineMuted : Theme.muted).fixedSize()
            }.padding(.horizontal, parsed == .rich ? MailWeb.inset : 12)
        }
        return ViewThatFits(in: .horizontal) { line(true); line(false) }.dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
    /// En privé, en favori, à quelle heure.
    private var stamp: some View {
        HStack(spacing: 5) {
            if isPrivate { Label("en privé", systemImage: "lock.fill").labelStyle(.titleAndIcon).font(.pli(12, 600)) }
            if starred { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Theme.star).accessibilityLabel("Favori") }
            Text(Dates.timeOf(item.meta.date)).font(.pli(12)).monospacedDigit()
            if fromMe { Image(systemName: "checkmark").font(.system(size: 9.5, weight: .bold)).accessibilityLabel("Envoyé") }
        }.fixedSize().accessibilityElement(children: .combine)
    }

    @ViewBuilder private var reactions: some View {
        if !item.reactions.isEmpty {
            HStack(spacing: 5) {
                ForEach(item.reactions, id: \.emoji) { reaction in
                    HStack(spacing: 4) {
                        Text(reaction.emoji).font(.system(size: 15))
                        if reaction.names.count > 1 { Text(reaction.names.count, format: .number).font(.pli(12, 600)).foregroundStyle(Theme.foreground) }
                    }
                    .padding(.horizontal, 8).frame(minHeight: 28).background(Theme.bubble, in: .capsule).bubbleShadow().opacity(reaction.pending ? 0.6 : 1)
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(reaction.emoji) de \(reaction.names.joined(separator: ", "))")
                }
            }.offset(x: fromMe ? -10 : 10, y: 25)
        }
    }

    /* --- Actions --- */

    @ViewBuilder private func menu(_ message: Message) -> some View {
        if Replying.canReact(message), !box.isElsewhere {
            ControlGroup { ForEach(reactionEmojis, id: \.self) { emoji in Button(emoji) { box.react(message, emoji) }.accessibilityLabel("Réagir avec \(emoji)") } }.controlGroupStyle(.palette)
        }
        deeds(message)
    }
    /// Les mêmes gestes, dits par VoiceOver sans passer par l'appui long.
    @ViewBuilder private func deeds(_ message: Message) -> some View {
        let id = message.id
        Section {
            if !box.isElsewhere {
                Button(isGroup ? "Répondre à tous" : "Répondre", systemImage: "arrowshape.turn.up.left") { reply(message, true) }
                if isGroup, !fromMe { Button("Répondre en privé", systemImage: "person") { reply(message, false) } }
            }
            Button("Transférer", systemImage: "arrowshape.turn.up.right") { app.write(forward: message) }
            Button("Copier le texte", systemImage: "doc.on.doc") { UIPasteboard.general.string = Reader.plain(message); box.say("Texte copié") }
            Button("Lire en grand", systemImage: "arrow.up.left.and.arrow.down.right") { app.reading = message }
        }
        Section {
            if !box.isElsewhere, let conversation = box.current { Button("À faire…", systemImage: "checklist") { app.plan(conversation, message: item.meta) } }
            Button(starred ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: starred ? "star.slash" : "star") { box.star(id, !starred) }
            if !fromMe, !box.isElsewhere { RuleMenu(people: [message.from]) }
            if parsed == .rich { OwnColors(id: id) }
        }
        Section {
            if isTitled { TopicFiling(box: box, thread: item.thread) }
            if trashed, !isTitled { Button("Restaurer ce message", systemImage: "arrow.uturn.backward") { box.trashMessage(id, restore: true) } }
            else if !trashed { Button("Mettre à la corbeille", systemImage: "trash", role: .destructive) { box.trashMessage(id) }.tint(.red) }
        }
    }
}

/// La signature, sous un petit trait : elle se lit après le message, sans s'y mêler.
struct SignatureText: View {
    var id: String
    var segments: [Segment]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Capsule().fill(Theme.muted.opacity(0.45)).frame(width: 28, height: 2).accessibilityHidden(true)
            BubbleText(id: "\(id)/signature", segments: segments, size: 15, ink: Theme.muted)
        }.accessibilityElement(children: .contain).accessibilityLabel("Signature")
    }
}
