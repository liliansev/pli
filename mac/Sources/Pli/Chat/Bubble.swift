import PliKit
import SwiftUI

private struct Fills: LayoutValueKey { static let defaultValue = false }
private struct Trailing: LayoutValueKey { static let defaultValue = false }
extension View {
    /// Prend toute la largeur de la bulle, sans la forcer à s'élargir.
    fileprivate func fillsBubble() -> some View { layoutValue(key: Fills.self, value: true) }
    fileprivate func trailingInBubble() -> some View { layoutValue(key: Trailing.self, value: true) }
}

/// Empile le contenu d'une bulle, aussi étroite que son texte le permet.
private struct BubbleLayout: Layout {
    var most: CGFloat
    private func width(_ proposal: ProposedViewSize, _ views: Subviews) -> CGFloat {
        let most = min(proposal.width ?? most, most)
        return min(most, views.map { $0.sizeThatFits($0[Fills.self] ? .init(width: 0, height: nil) : .init(width: most, height: nil)).width }.max() ?? 0)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = width(proposal, subviews)
        return CGSize(width: width, height: subviews.reduce(0) { $0 + $1.sizeThatFits(.init(width: width, height: nil)).height })
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for view in subviews {
            let inside = ProposedViewSize(width: bounds.width, height: nil)
            let size = view.sizeThatFits(inside)
            view.place(at: CGPoint(x: view[Trailing.self] ? bounds.maxX - size.width : bounds.minX, y: y), proposal: inside)
            y += size.height
        }
    }
}

struct BubbleShape: Shape {
    var fromMe: Bool
    var tail: Bool
    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: tail && !fromMe ? 7 : 18, bottomTrailingRadius: tail && fromMe ? 7 : 18, topTrailingRadius: 18, style: .continuous).path(in: rect)
    }
}

struct Bubble: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var item: TimelineItem
    var parsed: MessageBody?
    var isGroup: Bool
    /// Le dernier message se montre plus largement : c'est lui qu'on vient lire.
    var isLast = false
    /// Ce que la discussion montre d'un coup, sous le titre du dernier message.
    var space: CGFloat = 480
    /// Largeur disponible dans la discussion.
    var room: CGFloat
    var size: CGFloat
    var flash: Flash
    /// Cet e-mail porte lui-même le titre de son sujet : aucune étiquette au-dessus.
    var isTitled = false
    var prepared: MailSize?
    var reply: (Message, Bool) -> Void
    var jump: (String) -> Void
    /// La bulle va changer de hauteur ; vrai quand elle se replie.
    var hold: (Bool) -> Void
    /// Seule sa signature va se montrer, ou se cacher.
    var holdFoot: () -> Void
    @State private var pointed = false
    /// « Voir plus » a été choisi.
    @State private var isOpen = false
    /// Un e-mail mis en page dit lui-même s'il dépasse : seule sa page connaît sa hauteur.
    @State private var isTall: Bool?
    /// Le dernier à l'ouverture : l'arrivée d'une réponse ne le replie pas sous les yeux.
    @State private var stays = false
    /// Tab est arrivé sur l'un de ses boutons : ils se montrent comme sous la souris. Un clic dans le texte n'y change rien.
    @FocusState private var reached: Bool
    private var over: Bool { pointed || reached }
    /// Le fond de l'e-mail, prolongé jusqu'au pied de la bulle.
    @State private var sheet: Color?
    @Environment(\.colorScheme) private var scheme

    /// La plus grande largeur d'un message. Dans une discussion étroite, il prend presque toute la place.
    static func mailWidth(_ room: CGFloat) -> CGFloat { min(room * 0.94, 660) }
    static func share(_ room: CGFloat) -> CGFloat { room * (room < 420 ? 0.92 : 0.8) }

    private var fromMe: Bool { box.mine.wrote(item.meta) }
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
        HStack(alignment: .bottom, spacing: 4) {
            if fromMe { Spacer(minLength: 0); chevron }
            VStack(alignment: fromMe ? .trailing : .leading, spacing: 4) {
                let speaks = speaks(pieces)
                if speaks { bubble(parsed, pieces) }
                if !pieces.isEmpty { enclosures(pieces, alone: !speaks) }
            }
            // La place va d'abord au message : l'espace vide d'à côté n'en prend pas la moitié.
            .layoutPriority(1)
            .overlay(alignment: fromMe ? .bottomTrailing : .bottomLeading) { reactions }
            .modifier(Flashing(flash: flash, id: item.id))
            if !fromMe { chevron; Spacer(minLength: 0) }
        }
        .padding(.bottom, item.reactions.isEmpty ? 0 : 20).contentShape(.rect).pointed { pointed = $0 }
    }

    private func crop(_ space: CGFloat) -> Crop { isLast || stays ? .roomy(space) : .small }

    /// Ce qui reste au message une fois ses pièces jointes posées dessous : elles aussi se voient sans défiler.
    private func below(_ pieces: Pieces, _ most: CGFloat) -> CGFloat { space - min(EnclosureCard<EmptyView>.height(pieces, most), 230) }

    /// Un message qui n'apporte que des fichiers n'a pas de bulle vide au-dessus d'eux.
    private func speaks(_ pieces: Pieces) -> Bool {
        guard !pieces.isEmpty, case .text(let text) = parsed else { return true }
        return !text.plain.isEmpty || text.forwarded || item.quoted != nil || box.mine.usurped(item.meta)
    }

    /* --- Contenu --- */

    @ViewBuilder private func bubble(_ parsed: MessageBody?, _ pieces: Pieces) -> some View {
        let isRich = parsed == .rich
        let bare: String? = if case .text(let text) = parsed, text.emojiOnly, pieces.isEmpty, item.quoted == nil { text.plain } else { nil }
        let most = isRich ? Self.mailWidth(room) : min(Self.share(room), 560)
        let tall = isTall ?? ((prepared?.shown ?? 0) > crop(below(pieces, most)).most)
        let words = words(parsed)
        // La mienne, je la connais.
        let sign = fromMe ? [] : item.message.map(Reader.signature) ?? []
        let cut = bare == nil ? words.flatMap { crop(below(pieces, Self.share(room)) - 34).cut(item.id, $0, width: most - 24, size: size) } : nil
        BubbleLayout(most: most) {
            if isGroup, !fromMe, item.head {
                Text(displayName(item.meta.from)).font(.pli(12.5, 600)).foregroundStyle(Theme.name(Hue.of(item.meta.from.email))).padding(.horizontal, 12).padding(.top, 7)
            }
            if box.mine.usurped(item.meta) {
                Label("Porte ton adresse, mais ne vient pas de ton compte", systemImage: "exclamationmark.shield").font(.pli(12, 550)).foregroundStyle(Theme.muted).padding(.horizontal, 12).padding(.top, 8)
                    .tip("N’importe qui peut écrire ton adresse dans « De ». Un formulaire de ton site le fait aussi.")
            }
            if let quoted = item.quoted { quote(quoted) }
            if let message = item.message, let parsed { content(message, parsed, bare, words, isOpen ? nil : cut, most, pieces) } else {
                Text(item.meta.snippet.isEmpty ? "Message indisponible" : item.meta.snippet)
                    .font(.pli(size)).lineLimit(3).padding(.horizontal, 12).padding(.top, 8)
            }
            if isOpen, !sign.isEmpty, let message = item.message { SignatureText(segments: sign, size: size - 1.5, entries: entries(message)).padding(.horizontal, 12).padding(.top, 10) }
            if cut != nil || isRich && tall, let message = item.message { FoldBar(isOpen: isOpen, inked: inked, unfold: unfold, enlarge: { app.view(message) }) { stamp }.fillsBubble() }
            else if sign.isEmpty { footer(parsed, bare != nil).trailingInBubble() }
            else { footer(parsed, bare != nil, signs: true).fillsBubble() }
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(inked && bare == nil ? Theme.onMine : Theme.foreground).onPaper(inked && bare == nil)
        .background { if bare == nil { BubbleShape(fromMe: fromMe, tail: item.tail && pieces.isEmpty).fill(inked ? Theme.mine : sheet ?? Theme.bubble).bubbleShadow() } }
        .onPreferenceChange(MailPaper.self) { sheet = $0 }.onPreferenceChange(MailTall.self) { isTall = $0 }
        .onChange(of: isLast, initial: true) { if isLast { stays = true } }
        .contextMenu { if let message = item.message { reactMenu(message); EntryList(groups: entries(message)) } }
        .accessibilityElement(children: .contain).accessibilityLabel("\(fromMe ? "Toi" : displayName(item.meta.from)), \(Dates.full(item.meta.date))")
        .accessibilityActions { if let message = item.message {
            ForEach(entries(message).joined().map { $0 }) { entry in Button(entry.title, action: entry.run) }
            if canReact(message) { ForEach(reactionEmojis, id: \.self) { emoji in Button("Réagir avec \(emoji)") { box.react(message, emoji) } } }
        } }
    }

    private func quote(_ quoted: MessageMeta) -> some View {
        Button { jump(quoted.id) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(displayName(quoted.from)).font(.pli(12, 600))
                Text(quoted.snippet).font(.pli(12)).opacity(0.8).lineLimit(2).multilineTextAlignment(.leading)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 6).background(.primary.opacity(0.08), in: .rect(cornerRadius: 11)).contentShape(.rect)
        }.buttonStyle(.pliAction(10, ink: inked ? Theme.onMine : Theme.foreground)).frame(minWidth: 170).padding([.horizontal, .top], 6).fillsBubble().accessibilityLabel("Répond à \(displayName(quoted.from)) : \(quoted.snippet)")
    }

    private func words(_ parsed: MessageBody?) -> NSAttributedString? {
        guard case .text(let text) = parsed, !text.plain.isEmpty else { return nil }
        return BubbleText.render(text.segments, size: size, color: fromMe ? Theme.Ink.mine : Theme.Ink.bubble, link: fromMe ? nil : Theme.Ink.link)
    }

    @ViewBuilder private func content(_ message: Message, _ parsed: MessageBody, _ bare: String?, _ words: NSAttributedString?, _ cut: CGFloat?, _ most: CGFloat, _ pieces: Pieces) -> some View {
        switch parsed {
        case .rich:
            // L'e-mail est la bulle : il va d'un bord à l'autre.
            let first = item.quoted == nil && !(isGroup && !fromMe && item.head)
            MailWeb(box: box, message: message, previewWidth: most, over: over, crop: crop(below(pieces, most)), isOpen: isOpen, open: unfold, rounding: first ? 18 : 0,
                    entries: entries(message), react: canReact(message) ? { box.react(message, $0) } : nil, size: prepared ?? MailSize()).frame(width: most)
        case .text(let text):
            if let bare { Text(bare).font(.system(size: 44)).padding(.horizontal, 4) }
            else if let words {
                BubbleText(text: words, entries: entries(message), react: canReact(message) ? { box.react(message, $0) } : nil, cut: cut)
                    .overlay(alignment: .bottom) { if cut != nil { Veil(color: inked ? Theme.mine : Theme.bubble).environment(\.colorScheme, scheme).allowsHitTesting(false) } }
                    .padding(.horizontal, 12).padding(.top, 8)
            } else if pieces.isEmpty, !text.forwarded { Text(box.blank(message)).font(.pli(size)).italic().opacity(0.75).padding(.horizontal, 12).padding(.top, 8) }
            if text.forwarded {
                Button { app.view(message) } label: {
                    Label("Lire le message transféré", systemImage: "arrowshape.turn.up.right").font(.pli(12.5, 600)).padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).frame(height: 34).background(.primary.opacity(0.08), in: .rect(cornerRadius: 11)).contentShape(.rect)
                }.buttonStyle(.pliAction(10, ink: inked ? Theme.onMine : Theme.foreground)).frame(minWidth: 210).padding([.horizontal, .top], 6).fillsBubble()
            }
        }
    }

    /// Sous la bulle, du même côté qu'elle. `alone` : rien d'autre ne dit de qui ni quand.
    private func enclosures(_ pieces: Pieces, alone: Bool) -> some View {
        EnclosureCard(box: box, pieces: pieces, most: Self.share(room), author: alone && isGroup && !fromMe && item.head ? item.meta.from : nil) {
            if alone { stamp.foregroundStyle(pieces.files.isEmpty && !(isGroup && !fromMe && item.head) ? .white : Theme.muted).padding(.horizontal, 10).padding(.top, 2).padding(.bottom, pieces.files.isEmpty ? 2 : 7) }
        }
        .contextMenu { if let message = item.message { reactMenu(message); EntryList(groups: entries(message)) } }
    }

    /// `signs` : une signature attend d'être demandée. Le mot reste discret, presque chaque message d'entreprise en a un.
    private func footer(_ parsed: MessageBody?, _ bare: Bool, signs: Bool = false) -> some View {
        HStack(spacing: 4) {
            if signs {
                Button(isOpen ? "Voir moins" : "Voir plus") { holdFoot(); isOpen.toggle() }.buttonStyle(.pliWord(bare ? Theme.foreground : inked ? Theme.mineMuted : Theme.muted)).font(.pli(12, 600)).focused($reached).fixedSize().tip(isOpen ? "Cacher la signature" : "Voir la signature")
                Spacer(minLength: 14)
            }
            if case .text(let text) = parsed, text.hasMore, !text.forwarded, !fromMe, let message = item.message {
                Button { app.view(message) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 9.5, weight: .semibold)).frame(width: 24, height: 24).contentShape(.rect) }
                    .buttonStyle(.pliAction(7, ink: bare ? Theme.foreground : inked ? Theme.mineMuted : Theme.muted)).focused($reached).padding(.vertical, -5).opacity(over ? 1 : 0).tip("Voir en grand (Espace)").accessibilityLabel("Voir en grand")
            }
            stamp
        }
        .foregroundStyle(bare ? Theme.foreground : inked ? Theme.mineMuted : Theme.muted).padding(.horizontal, 12).padding(.top, signs ? 7 : 2).padding(.bottom, signs ? 8 : 6)
    }
    private func unfold() {
        hold(isOpen)
        isOpen.toggle()
    }
    /// En privé, en favori, à quelle heure.
    private var stamp: some View {
        HStack(spacing: 4) {
            if isPrivate { Label("en privé", systemImage: "lock.fill").labelStyle(.titleAndIcon).font(.pli(11, 600)).tip(fromMe ? "Seulement à \(others.map(displayName).joined(separator: ", "))" : "Seulement à toi") }
            if starred { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Theme.star).tip("Favori").accessibilityLabel("Favori") }
            Text(Dates.timeOf(item.meta.date)).font(.pli(11)).monospacedDigit().tip(Dates.full(item.meta.date))
            if fromMe { Image(systemName: "checkmark").font(.system(size: 8.5, weight: .bold)).tip("Envoyé").accessibilityLabel("Envoyé") }
        }
    }

    @ViewBuilder private var reactions: some View {
        if !item.reactions.isEmpty {
            HStack(spacing: 4) {
                ForEach(item.reactions, id: \.emoji) { reaction in
                    HStack(spacing: 3) {
                        Text(reaction.emoji).font(.system(size: 13))
                        if reaction.names.count > 1 { Text(reaction.names.count, format: .number).font(.pli(11, 600)).foregroundStyle(Theme.foreground) }
                    }
                    .padding(.horizontal, 6).frame(height: 23).background(Theme.bubble, in: .capsule).bubbleShadow()
                    .opacity(reaction.pending ? 0.6 : 1).tip(reaction.names.joined(separator: ", ")).accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(reaction.emoji) de \(reaction.names.joined(separator: ", "))")
                }
            }.offset(x: fromMe ? -8 : 8, y: 18)
        }
    }

    /* --- Actions --- */

    private var chevron: some View {
        Menu {
            if let message = item.message { reactMenu(message); EntryList(groups: entries(message)) }
        } label: { Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).frame(width: 24, height: 24).background(Theme.background.opacity(0.85), in: .circle) }
            .menuStyle(.button).buttonStyle(.pliAction(12, ink: Theme.muted)).menuIndicator(.hidden).focused($reached).fixedSize().opacity(over && item.message != nil ? 1 : 0).padding(.bottom, 4)
            .accessibilityHidden(true)
    }

    private func canReact(_ message: Message) -> Bool { Replying.canReact(message) && !trashed }

    @ViewBuilder private func reactMenu(_ message: Message) -> some View {
        if canReact(message) {
            ControlGroup { ForEach(reactionEmojis, id: \.self) { emoji in Button(emoji) { box.react(message, emoji) }.accessibilityLabel("Réagir avec \(emoji)") } }.controlGroupStyle(.palette)
            Divider()
        }
    }

    private func entries(_ message: Message) -> [[Entry]] {
        let id = message.id
        var first: [Entry] = []
        if !trashed {
            first.append(Entry(isGroup ? "Répondre à tous" : "Répondre", "arrowshape.turn.up.left") { reply(message, true) })
            if isGroup, !fromMe { first.append(Entry("Répondre en privé", "person") { reply(message, false) }) }
        }
        first.append(Entry("Transférer", "arrowshape.turn.up.right") { app.compose(forward: message) })
        first.append(.copyText(message, box))
        var second = [Entry(starred ? "Retirer des favoris" : "Ajouter aux favoris", starred ? "star.slash" : "star") { box.star(id, !starred) }]
        if !trashed, let conversation = box.current { second.append(Entry("À faire…", "checklist") { app.plan([conversation], message: item.meta) }) }
        if !fromMe, !trashed { second.append(Entry("Marquer comme non lu", "envelope.badge") { box.markUnread(message: id) }) }
        if Reader.body(message) == .rich, scheme == .dark, Look.shared.darkensMail {
            second.append(Entry(app.plainMails.contains(id) ? "Adapter les couleurs au mode sombre" : "Voir les couleurs d’origine", "circle.lefthalf.filled") { app.toggleColors(id) })
        }
        if !fromMe, !trashed { second.append(Entry("Créer une règle…", "wand.and.stars") { app.rule(for: message.from) }) }
        second.append(Entry("Voir en grand", "arrow.up.left.and.arrow.down.right") { app.view(message) })
        second.append(.print(message, box))
        // Aucune étiquette au-dessus : ce qu'elle permettait de faire du sujet est ici.
        if isTitled, box.isElsewhere { return [first, second] + TopicTag.entries(app, box, item.thread) }
        let topic = isTitled ? Array(TopicTag.entries(app, box, item.thread).prefix(1)) : []
        return [first, second] + topic + [[
            trashed ? Entry("Restaurer ce message", "arrow.uturn.backward") { box.trashMessage(id, restore: true) }
                : Entry("Mettre à la corbeille", "trash", destructive: true) { box.trashMessage(id) },
        ]]
    }
}

/// La signature, sous un petit trait : elle se lit après le message, sans s'y mêler.
struct SignatureText: View {
    var segments: [Segment]
    var size: CGFloat
    var entries: [[Entry]] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Capsule().fill(Theme.muted.opacity(0.45)).frame(width: 26, height: 2).accessibilityHidden(true)
            BubbleText(text: BubbleText.render(segments, size: size, color: Theme.Ink.muted, link: Theme.Ink.link), entries: entries)
        }.accessibilityElement(children: .contain).accessibilityLabel("Signature")
    }
}

/// Sous un message coupé : la suite sur place, ou le tout en grand. L'heure garde son coin.
private struct FoldBar<Stamp: View>: View {
    var isOpen: Bool
    /// Sur une bulle à ma couleur.
    var inked: Bool
    var unfold: () -> Void
    /// Un message pas encore parti ne s'ouvre pas en grand : il n'existe que dans sa bulle.
    var enlarge: (() -> Void)?
    @ViewBuilder var stamp: Stamp

    var body: some View {
        let ink = inked ? Theme.onMine : Theme.primary
        HStack(alignment: .bottom, spacing: 0) {
            HStack(spacing: 0) {
                Button(action: unfold) { Text(isOpen ? "Voir moins" : "Voir plus").font(.pli(13, 650)).padding(.leading, 12).padding(.trailing, enlarge == nil ? 12 : 10).frame(height: 28).contentShape(.rect) }
                    .tip(isOpen ? "Replier ce message" : "Lire la suite ici").accessibilityLabel(isOpen ? "Voir moins" : "Voir plus")
                if let enlarge {
                    ink.opacity(0.18).frame(width: 1, height: 14)
                    Button(action: enlarge) { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11.5, weight: .semibold)).frame(width: 34, height: 28).contentShape(.rect) }
                        .tip("Voir en grand (Espace)").accessibilityLabel("Voir en grand")
                }
            }
            .buttonStyle(.pliAction(9, ink: ink)).background(inked ? Theme.onMine.opacity(0.1) : Theme.accent, in: .rect(cornerRadius: 9, style: .continuous)).fixedSize()
            Spacer(minLength: 14)
            stamp.foregroundStyle(inked ? Theme.mineMuted : Theme.muted).fixedSize()
        }.padding(.leading, 12).padding(.trailing, 12).padding(.top, 6).padding(.bottom, 8)
    }
}

/// La suite se devine sous un voile court : il ne cache pas ce qu'on peut déjà lire. Dans mes messages, écrits aux couleurs du jour, il prend celle de la bulle.
struct Veil: View {
    var color: Color
    var height: CGFloat = 36
    var body: some View { LinearGradient(colors: [color.opacity(0), color], startPoint: .top, endPoint: .bottom).frame(height: height).accessibilityHidden(true) }
}

/// Message en partance : on peut encore l'arrêter, ou le relancer s'il n'est pas passé.
struct PendingBubble: View {
    var box: Mailbox
    var pending: Pending
    var room: CGFloat
    /// Ce que la discussion montre d'un coup.
    var space: CGFloat
    @Environment(\.colorScheme) private var scheme
    var size: CGFloat
    /// La bulle va changer de hauteur ; vrai quand elle se replie.
    var hold: (Bool) -> Void
    var recall: () -> Void
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            let speaks = !pending.input.text.isEmpty || pending.files.isEmpty
            if speaks {
                let most = min(Bubble.share(room), 560), text = pending.input.text
                let words = text.isEmpty ? nil : BubbleText.render(Reader.written(text), size: size, color: Theme.Ink.mine)
                // Déjà à la taille qu'il aura une fois parti.
                let files = pending.files.isEmpty ? 0 : min(CGFloat(pending.files.count) * 52 + 16, 230)
                let cut = words.flatMap { Crop.roomy(space - files).cut("\(pending.id)", $0, width: most - 24, size: size) }
                BubbleLayout(most: most) {
                    if let words {
                        BubbleText(text: words, cut: isOpen ? nil : cut).overlay(alignment: .bottom) { if cut != nil, !isOpen { Veil(color: Theme.mine).environment(\.colorScheme, scheme).allowsHitTesting(false) } }
                            .padding(.horizontal, 12).padding(.top, 8)
                    }
                    if cut != nil { FoldBar(isOpen: isOpen, inked: true, unfold: { hold(isOpen); isOpen.toggle() }) { stamp }.fillsBubble() }
                    else { stamp.foregroundStyle(Theme.mineMuted).padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 6).trailingInBubble() }
                }
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(Theme.onMine).onPaper()
                .background { BubbleShape(fromMe: true, tail: pending.files.isEmpty).fill(Theme.mine).bubbleShadow() }
            }
            if !pending.files.isEmpty {
                VStack(spacing: 0) {
                    ForEach(pending.files) { file in FileFace(name: file.name, mime: file.mime) { Text(formatSize(file.data.count)) }.padding(8) }
                    if !speaks { stamp.foregroundStyle(Theme.muted).padding(.horizontal, 6).padding(.top, 2).padding(.bottom, 7).frame(maxWidth: .infinity, alignment: .trailing) }
                }
                .padding(4).frame(width: EnclosureCard<EmptyView>.width(Bubble.share(room))).background(Theme.bubble, in: .rect(cornerRadius: 16, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border) }
            }

            HStack(spacing: 12) {
                // Écrit dans sa fenêtre, rien d'autre ne dit qu'il est suivi.
                if let day = FollowButton.day(pending.follow, now: box.clock()) {
                    Label(Dates.dueDay(day, now: box.clock()), systemImage: "bell.fill").font(.pli(12.5, 650)).foregroundStyle(Theme.primary).tip("Il revient \(Dates.moment(day, now: box.clock())) si personne ne répond")
                        .accessibilityLabel("Suivi : il revient \(Dates.moment(day, now: box.clock())) si personne ne répond")
                }
                switch pending.status {
                case .failed(let message):
                    Text(message).foregroundStyle(Theme.destructive)
                    Button("Réessayer") { box.sendNow(pending.id) }.font(.pli(12.5, 700))
                    Button("Modifier", action: recall)
                case .offline:
                    Text("Partira au retour du réseau").foregroundStyle(Theme.muted)
                    Button("Modifier", action: recall).font(.pli(12.5, 700))
                case .waiting:
                    Button("Annuler l’envoi", systemImage: "arrow.uturn.backward", action: recall).font(.pli(12.5, 700))
                    Button("Envoyer maintenant") { box.sendNow(pending.id) }.buttonStyle(.pliWord(Theme.muted))
                case .sending: Text("Envoi…").foregroundStyle(Theme.muted)
                }
            }.buttonStyle(.pliWord).font(.pli(12.5, 500)).chip()
        }.frame(maxWidth: .infinity, alignment: .trailing)
    }
    private var stamp: some View {
        HStack(spacing: 4) {
            Text(Dates.timeOf(pending.createdAt)).font(.pli(11)).monospacedDigit()
            Image(systemName: isFailed ? "exclamationmark.triangle" : "clock").font(.system(size: 9.5)).tip(isFailed ? "Pas envoyé" : "Pas encore parti")
        }
    }
    private var isFailed: Bool { if case .failed = pending.status { true } else { false } }
}
