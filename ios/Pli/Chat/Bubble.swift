import PliKit
import SwiftUI
import UIKit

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
        return min(most, views.map { $0.sizeThatFits($0[Fills.self] ? .init(width: 0, height: nil) : .init(width: most, height: nil)).width }.max() ?? 0).rounded(.up)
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
    static let radius: CGFloat = 18
    /// La dernière bulle d'une suite a sa pointe, du côté de qui parle.
    func path(in rect: CGRect) -> Path {
        let body = RoundedRectangle(cornerRadius: Self.radius, style: .continuous).path(in: rect)
        guard tail, rect.height > 30 else { return body }
        let (edge, side): (CGFloat, CGFloat) = fromMe ? (rect.maxX, 1) : (rect.minX, -1)
        let point = Path { path in
            path.move(to: CGPoint(x: edge, y: rect.maxY - 17))
            path.addQuadCurve(to: CGPoint(x: edge + side * 6, y: rect.maxY), control: CGPoint(x: edge, y: rect.maxY - 4))
            path.addQuadCurve(to: CGPoint(x: edge - side * 12, y: rect.maxY - 3), control: CGPoint(x: edge - side * 4, y: rect.maxY + 1))
            path.closeSubpath()
        }
        return body.union(point)
    }
}

private let reactionEmojis = ["👍", "❤️", "😂", "😮", "🙏", "🎉"]

/// Un message. Un appui long donne ce qu'on peut en faire.
struct Bubble: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    var item: TimelineItem
    var parsed: MessageBody?
    var isGroup: Bool
    /// Ce que la discussion montre d'un coup, sous le titre du dernier message : c'est lui qu'on vient lire. Rien pour les autres.
    var space: CGFloat?
    /// Largeur disponible dans la discussion.
    var room: CGFloat
    var isFlashing: Bool
    /// Cet e-mail porte lui-même le titre de son sujet : aucune étiquette au-dessus, donc ses actions sont ici.
    var isTitled = false
    var reply: (Message, Bool) -> Void
    var jump: (String) -> Void
    /// La bulle va changer de hauteur ; vrai quand elle se replie.
    var hold: (Bool) -> Void
    /// Seule sa signature va se montrer, ou se cacher.
    var holdFoot: () -> Void
    /// « Voir plus » a été choisi.
    @State private var isOpen = false
    /// Un e-mail mis en page dit lui-même s'il dépasse : seule sa page connaît sa hauteur.
    @State private var isTall = false
    /// La place qu'il avait en étant le dernier : l'arrivée d'une réponse ne le replie pas sous les yeux.
    @State private var stays: CGFloat?
    /// Le fond de l'e-mail, prolongé jusqu'au pied de la bulle.
    @State private var sheet: Color?

    /// La plus grande largeur d'un message écrit.
    static func share(_ room: CGFloat) -> CGFloat { min(room * 0.84, 560) }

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
        VStack(alignment: fromMe ? .trailing : .leading, spacing: 5) {
            let speaks = speaks(pieces)
            if speaks { bubble(parsed, pieces) }
            if !pieces.isEmpty { enclosures(pieces, alone: !speaks) }
        }
        .overlay(alignment: fromMe ? .bottomTrailing : .bottomLeading) { reactions }
        .brightness(isFlashing ? -0.12 : 0).animation(.easeInOut(duration: 0.35), value: isFlashing)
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

    @ViewBuilder private func bubble(_ parsed: MessageBody?, _ pieces: Pieces) -> some View {
        let isRich = parsed == .rich, plain: MessageBody.Plain? = if case .text(let text) = parsed { text } else { nil }
        let bare = plain.flatMap { $0.emojiOnly && pieces.isEmpty && item.quoted == nil ? $0.plain : nil }
        let most = isRich ? min(room, 620) : Self.share(room)
        // La mienne, je la connais.
        let sign = fromMe ? [] : item.message.map(Reader.signature) ?? []
        let crop = crop(pieces, most, isRich ? 0 : 40)
        let isCut = bare == nil && plain.map { crop.isExceeded(by: $0.plain, item.id, width: most - 24) } == true
        // Ses images attendent mon accord.
        let waits = isRich && item.message.map { ShowImages.isNeeded(for: $0, box, app) } == true
        // Une carte n'est pas une parole : pas de pointe.
        let tail = item.tail && pieces.isEmpty && !isRich
        let ends = plain.map { !$0.plain.isEmpty && !$0.forwarded } == true && bare == nil && !isCut && sign.isEmpty && !isPrivate
        BubbleLayout(most: most) {
            if isGroup, !fromMe, item.head { Text(displayName(item.meta.from)).font(.pli(13, 600)).foregroundStyle(Theme.name(Hue.of(item.meta.from.email))).padding(.horizontal, 12).padding(.top, 9) }
            if box.mine.usurped(item.meta) { Label("Porte ton adresse, mais ne vient pas de ton compte", systemImage: "exclamationmark.shield").font(.pli(13, 550)).foregroundStyle(Theme.muted).padding(.horizontal, 12).padding(.top, 10) }
            if let quoted = item.quoted { quote(quoted) }
            if let message = item.message, let parsed { content(message, parsed, bare, isCut && !isOpen ? crop.kept : nil, ends ? StampSize.width(Dates.timeOf(item.meta.date), checked: fromMe, starred: starred) : 0, crop, most, pieces) }
            else { Text(item.meta.snippet.isEmpty ? "Message indisponible" : item.meta.snippet).font(.pli(16)).lineLimit(3).padding(.horizontal, 12).padding(.top, 10) }
            if isOpen, !sign.isEmpty { SignatureText(id: item.id, segments: sign).padding(.horizontal, 12).padding(.top, 12) }
            if isRich, let message = item.message, isTall || waits { foot { wide in
                if isTall { Button("Lire en entier") { app.reading = message } }
                if waits { ShowImages(box: box, message: message, isShort: !wide).foregroundStyle(isTall ? Theme.muted : Theme.primary) }
            }.fillsBubble() }
            else if isCut { foot { _ in Button(isOpen ? "Voir moins" : "Voir plus") { hold(isOpen); isOpen.toggle() } }.fillsBubble() }
            else if !sign.isEmpty { foot { _ in Button(isOpen ? "Voir moins" : "Voir plus") { holdFoot(); isOpen.toggle() } }.fillsBubble() }
            else if !ends { stamp.foregroundStyle(bare != nil ? Theme.muted : inked ? Theme.mineMuted : Theme.muted).padding(.horizontal, isRich ? MailWeb.inset : 12).padding(.top, 3).padding(.bottom, 9).trailingInBubble() }
        }
        .fixedSize(horizontal: false, vertical: true)
        // L'heure au bout de la dernière ligne, dans le coin : une réponse courte tient sur une seule ligne.
        .overlay(alignment: .bottomTrailing) { if ends { stamp.foregroundStyle(inked ? Theme.mineMuted : Theme.muted).padding(.trailing, 12).padding(.bottom, 6) } }
        .foregroundStyle(inked && bare == nil ? Theme.onMine : Theme.foreground).onPaper(inked && bare == nil)
        .background { if bare == nil { BubbleShape(fromMe: fromMe, tail: tail).fill(inked ? Theme.mine : sheet ?? Theme.bubble).bubbleShadow() } }
        .contentShape(.contextMenuPreview, BubbleShape(fromMe: fromMe, tail: tail))
        .contextMenu { if let message = item.message { menu(message) } }
        .accessibilityActions { if let message = item.message { deeds(message) } }
        .onChange(of: space, initial: true) { if let space { stays = space } }
        .accessibilityElement(children: .contain).accessibilityLabel("\(fromMe ? "Toi" : displayName(item.meta.from)), \(Dates.full(item.meta.date))")
    }

    private func quote(_ quoted: MessageMeta) -> some View {
        Button { jump(quoted.id) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(displayName(quoted.from)).font(.pli(13, 600))
                Text(quoted.snippet).font(.pli(13)).opacity(0.8).lineLimit(2).multilineTextAlignment(.leading)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8).background(.primary.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous)).contentShape(.rect)
        }.buttonStyle(.plain).frame(minWidth: 190).padding([.horizontal, .top], 6).fillsBubble().accessibilityLabel("Répond à \(displayName(quoted.from)) : \(quoted.snippet)")
    }

    /// `kept` : la hauteur gardée quand le message est coupé.
    @ViewBuilder private func content(_ message: Message, _ parsed: MessageBody, _ bare: String?, _ kept: CGFloat?, _ tail: CGFloat, _ crop: Crop, _ most: CGFloat, _ pieces: Pieces) -> some View {
        switch parsed {
        case .rich:
            // L'e-mail est la bulle : il va d'un bord à l'autre.
            let first = item.quoted == nil && !(isGroup && !fromMe && item.head) && !box.mine.usurped(item.meta)
            MailWeb(box: box, message: message, width: most, crop: crop, isTall: $isTall, sheet: $sheet, rounding: first ? BubbleShape.radius : 0) { app.reading = message }.frame(width: most)
        case .text(let text):
            if let bare { Text(bare).font(.system(size: 52)).padding(.horizontal, 4) }
            else if !text.plain.isEmpty {
                BubbleText(id: item.id, segments: text.segments, ink: inked ? Theme.onMine : Theme.foreground, link: inked ? Theme.onMine : Theme.link, tail: tail)
                    .frame(height: kept, alignment: .top).clipped()
                    .overlay(alignment: .bottom) { if kept != nil { Veil(color: inked ? Theme.mine : Theme.bubble).environment(\.colorScheme, scheme).allowsHitTesting(false) } }
                    .padding(.horizontal, 12).padding(.top, isGroup && !fromMe && item.head && item.quoted == nil ? 3 : 8).padding(.bottom, tail > 0 ? 8 : 0)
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
        let author = alone && isGroup && !fromMe && item.head ? item.meta.from : nil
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
            if parsed == .rich, scheme == .dark, Look.shared.darkensMail {
                Button(app.plainMails.contains(id) ? "Adapter les couleurs au mode sombre" : "Voir les couleurs d’origine", systemImage: "circle.lefthalf.filled") { app.plainMails.formSymmetricDifference([id]) }
            }
        }
        Section {
            if isTitled { TopicFiling(box: box, thread: item.thread) }
            if trashed, !isTitled { Button("Restaurer ce message", systemImage: "arrow.uturn.backward") { box.trashMessage(id, restore: true) } }
            else if !trashed { Button("Mettre à la corbeille", systemImage: "trash", role: .destructive) { box.trashMessage(id) }.tint(.red) }
        }
    }
}

/// Ce que l'heure prend au bout d'une ligne, avec ce qui l'accompagne. Calculé, pour que la bulle ait sa taille du premier coup.
enum StampSize {
    @MainActor private static var known: [String: CGFloat] = [:]
    @MainActor static func width(_ time: String, checked: Bool, starred: Bool = false) -> CGFloat {
        let size = UIFontMetrics(forTextStyle: .caption1).scaledValue(for: 12), key = "\(time.count)/\(size)"
        let text = known[key] ?? (String(repeating: "0", count: max(0, time.count - 1)) + ":" as NSString).size(withAttributes: [.font: UIFont(name: "WixMadeforText-Regular", size: size) ?? .systemFont(ofSize: size)]).width
        known[key] = text
        return (text + (checked ? 17 : 0) + (starred ? 18 : 0) + 12).rounded(.up)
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

/// Message en partance : on peut encore l'arrêter, ou le relancer s'il n'est pas passé.
struct PendingBubble: View {
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    var pending: Pending
    var room: CGFloat
    /// Ce que la discussion montre d'un coup.
    var space: CGFloat
    /// La bulle va changer de hauteur ; vrai quand elle se replie.
    var hold: (Bool) -> Void
    var recall: () -> Void
    @Environment(\.dynamicTypeSize) private var size
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            let text = pending.input.text, speaks = !text.isEmpty || pending.files.isEmpty
            if speaks {
                let most = Bubble.share(room), segments = Reader.written(text)
                // Déjà à la taille qu'il aura une fois parti.
                let crop = Crop.roomy(space - min(LeavingCard<EmptyView>.height(pending.files, most), 230) - 40)
                let isCut = crop.isExceeded(by: segments.map(\.text).joined(), "\(pending.id)", width: most - 24)
                BubbleLayout(most: most) {
                    if !text.isEmpty {
                        BubbleText(id: "\(pending.id)", segments: segments, ink: Theme.onMine, link: Theme.onMine, tail: isCut ? 0 : StampSize.width(Dates.timeOf(pending.createdAt), checked: true)).frame(height: isCut && !isOpen ? crop.kept : nil, alignment: .top).clipped()
                            .overlay(alignment: .bottom) { if isCut, !isOpen { Veil(color: Theme.mine).environment(\.colorScheme, scheme).allowsHitTesting(false) } }
                            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, isCut ? 0 : 8)
                    }
                    if isCut {
                        HStack { Button(isOpen ? "Voir moins" : "Voir plus") { hold(isOpen); isOpen.toggle() }.buttonStyle(.word).font(.pli(14, 650)); Spacer(minLength: 14); stamp }.padding(.horizontal, 12).fillsBubble()
                    } else if text.isEmpty { stamp.padding(.horizontal, 12).padding(.top, 3).padding(.bottom, 9).trailingInBubble() }
                }
                .fixedSize(horizontal: false, vertical: true).overlay(alignment: .bottomTrailing) { if !isCut, !text.isEmpty { stamp.fixedSize().padding(.trailing, 12).padding(.bottom, 6) } }.foregroundStyle(Theme.onMine).onPaper()
                .background { BubbleShape(fromMe: true, tail: pending.files.isEmpty).fill(Theme.mine).bubbleShadow() }
            }
            if !pending.files.isEmpty { LeavingCard(files: pending.files, most: Bubble.share(room)) { if !speaks { stamp.padding(.horizontal, 9).padding(.vertical, 2) } } }
            Group {
                // Écrit dans sa feuille, rien d'autre ne dit qu'il est suivi.
                if !isFailed, let day = FollowButton.day(pending.follow, now: box.clock()) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { bell(day); state }
                        VStack(alignment: .leading, spacing: 0) { bell(day).padding(.top, 10); state }
                    }
                } else { state }
            }.buttonStyle(.word).font(.pli(14, 500)).padding(.horizontal, 12).background(Theme.bubble, in: .rect(cornerRadius: 22, style: .continuous)).bubbleShadow()
        }.frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var state: some View {
        // Une erreur en très grand texte ne laissait qu'une syllabe par ligne à côté de ses boutons.
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            switch pending.status {
            case .failed(let message):
                Text(message).foregroundStyle(Theme.destructive).padding(.vertical, 10)
                Button("Réessayer") { box.sendNow(pending.id) }.fontWeight(.bold)
                Button("Modifier", action: recall)
            case .offline:
                Text("Partira au retour du réseau").foregroundStyle(Theme.muted).padding(.vertical, 10)
                Button("Modifier", action: recall).fontWeight(.bold)
            case .waiting: Button("Annuler l’envoi", systemImage: "arrow.uturn.backward", action: recall).fontWeight(.bold)
            case .sending: Text("Envoi…").foregroundStyle(Theme.muted).frame(minHeight: 44)
            }
        }
    }
    private func bell(_ day: Date) -> some View {
        HStack(spacing: 5) { Image(systemName: "bell.fill"); Text(Dates.dueDay(day, now: box.clock())).fontWeight(.semibold) }.foregroundStyle(Theme.primary).fixedSize()
            .accessibilityElement(children: .ignore).accessibilityLabel("Suivi : il revient \(Dates.moment(day, now: box.clock())) si personne ne répond")
    }
    private var stamp: some View {
        HStack(spacing: 5) {
            Text(Dates.timeOf(pending.createdAt)).font(.pli(12)).monospacedDigit()
            Image(systemName: isFailed ? "exclamationmark.triangle" : "clock").font(.system(size: 11)).accessibilityLabel(pending.isDoubtful ? "Peut-être pas parti" : isFailed ? "Pas parti" : "Pas encore parti")
        }.foregroundStyle(pending.input.text.isEmpty && !pending.files.isEmpty ? (pending.files.allSatisfy(\.isPicture) ? .white : Theme.muted) : Theme.mineMuted)
    }
    private var isFailed: Bool { pending.failure != nil }
}
