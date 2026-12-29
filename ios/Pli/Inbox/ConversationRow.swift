import PliKit
import SwiftUI

/// Une discussion dans une liste : qui, de quoi on parle, le début du dernier message.
struct ConversationRow: View {
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    var conversation: Conversation
    /// `nil` : on ne choisit rien.
    var isPicked: Bool?

    private var last: MessageMeta { conversation.hit ?? conversation.last }
    private var words: [String] { conversation.hit == nil ? [] : Excerpt.words(box.search) }

    /// Ce qu'on a commencé à écrire, ici ou dans Gmail.
    private var unfinished: String? {
        // La liste reste derrière la discussion : sans cette question, chaque lettre tapée recalculait toutes ses lignes.
        if box.hasReplyText(conversation.key) { return Reader.start(box.replyText(conversation.key)) }
        guard conversation.hit == nil, !box.isElsewhere, box.view != "SENT", conversation.unread == 0,
              let draft = box.draft(for: conversation)?.message, draft.date > last.date else { return nil }
        return draft.snippet.isEmpty ? "vide" : draft.snippet
    }
    /// « Tu as réagi avec 🙏 », quand le dernier message n'est qu'une réaction.
    private var reaction: String? {
        guard conversation.hit == nil, let start = last.snippet.range(of: " a réagi avec "), last.snippet[start.upperBound...].count <= 3 else { return nil }
        return (box.mine.wrote(last) ? "Tu as" : "\(firstName(last.from)) a") + " réagi avec \(last.snippet[start.upperBound...])"
    }
    /// Ce que je lui ai écrit n'est pas parti : ça se voit avant d'ouvrir. Coupé en route, il l'est peut-être : on ne dit pas le contraire.
    private var unsent: (label: String, text: String)? {
        guard conversation.hit == nil, let pending = box.outbox.last(where: { $0.key == conversation.key && $0.input.reaction == nil && $0.failure != nil }) else { return nil }
        return (pending.isDoubtful ? "À vérifier : " : "Non envoyé : ", pending.input.text.isEmpty ? "ton message" : pending.input.text)
    }
    private var said: String {
        let text: String
        if let hit = conversation.hit {
            text = words.isEmpty || Excerpt.has(hit.snippet, words) ? Excerpt.around(hit.snippet, words) ?? hit.snippet : box.bodies[hit.id].flatMap { Excerpt.around(Reader.plain($0), words) } ?? hit.snippet
        } else {
            // Une image et son titre : l'objet, écrit juste au-dessus, dit déjà tout.
            if last.snippet.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(conversation.subject) == .orderedSame { return " " }
            text = Excerpt.after(conversation.subject, in: last.snippet)
        }
        return text.isEmpty ? box.bodies[last.id].map(box.blank) ?? "Message sans texte" : text
    }
    private var preview: Text {
        if let unsent { return Text("\(Text(unsent.label).foregroundStyle(Theme.destructive).fontWeight(.medium))\(unsent.text)") }
        if let unfinished { return Text("\(Text("Brouillon : ").foregroundStyle(Theme.destructive).fontWeight(.medium))\(unfinished)") }
        if let reaction { return Text(reaction) }
        let who = box.mine.wrote(last) ? "Toi : " : conversation.kind == .group ? "\(firstName(last.from)) : " : ""
        return Text(AttributedString(who) + marked(said, words))
    }
    /// Mes libellés, sauf celui de la liste qu'on regarde. Dans un résultat, la place va au passage trouvé : une étiquette coupait le mot cherché.
    private var labels: [MailLabel] { conversation.hit != nil ? [] : box.labels.filter { $0.isUser && $0.id != box.view && conversation.labelIds.contains($0.id) } }
    private var subject: String {
        if conversation.key.hasPrefix("t:"), conversation.hit == nil { return Conversations.title(conversation.kind, conversation.people) }
        return conversation.hit.map { let bare = stripSubjectPrefix($0.subject); return bare.isEmpty ? "Sans objet" : bare } ?? conversation.subject
    }

    var body: some View {
        let unread = conversation.unread
        let todo = conversation.hit == nil ? box.todo(of: conversation) : nil, isBack = todo?.reminder?.landed == true
        let labels = labels, label = labels.first, isBig = size.isAccessibilitySize
        let isLoud = unread > 0 || todo?.reminder?.isNew == true
        HStack(alignment: .top, spacing: 12) {
            Group { if let isPicked { PickMark(isOn: isPicked) } else { Avatar(kind: conversation.kind, people: conversation.people, isService: conversation.isService, size: 42) } }.padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                RowHead { Text(marked(conversation.title, words)).font(.pli(15, isLoud ? 700 : 600)) } detail: {
                    // Revenu dans Inbox : ce n'est plus sa date qui compte, c'est ce qu'il y a à en faire.
                    if isBack { Label("À faire", systemImage: "checklist").labelStyle(.titleAndIcon).font(.pli(12, 650)).foregroundStyle(Theme.primary) }
                    else { Text(Dates.list(last.date)).font(.pli(12, isLoud ? 600 : 400)).monospacedDigit().foregroundStyle(isLoud ? Theme.foreground : Theme.muted) }
                }
                Text(marked(subject, words)).font(.pli(14, isLoud ? 600 : 400)).lineLimit(isBig ? 2 : 1)
                // Même chose pour le début du message et ses signes.
                if isBig { preview.font(.pli(14)).foregroundStyle(Theme.muted).lineLimit(2) }
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    if !isBig { preview.font(.pli(14)).foregroundStyle(Theme.muted).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
                    if let label { LabelChip(label: label, more: labels.count - 1, paper: isPicked == true ? Theme.background.opacity(0.6) : Theme.accent).layoutPriority(1) }
                    if box.hasFiles(conversation) { Image(systemName: "paperclip").font(.pli(13)).foregroundStyle(Theme.muted).accessibilityLabel("Pièce jointe") }
                    if conversation.starred { Image(systemName: "star.fill").font(.pli(12)).foregroundStyle(Theme.star).accessibilityLabel("Favori") }
                    if todo != nil, !isBack { Image(systemName: "checklist").font(.pli(13)).foregroundStyle(Theme.muted).accessibilityLabel("Dans À faire") }
                    if unread > 0 { UnreadBadge(count: unread) }
                }
            }
        }
        .padding(.vertical, 9).padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Un libellé dans une ligne : sa couleur et son nom court. Les suivants se comptent.
struct LabelChip: View {
    var label: MailLabel
    var more = 0
    var paper = Theme.accent
    var body: some View {
        HStack(spacing: 5) {
            LabelDot(label: label, size: 7)
            Text(label.shortName).truncationMode(.tail).frame(maxWidth: 92, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            if more > 0 { Text("+\(more)").foregroundStyle(Theme.muted) }
        }.font(.pli(12, 550)).lineLimit(1).padding(.horizontal, 8).padding(.vertical, 2).background(paper, in: .capsule)
            .accessibilityElement(children: .ignore).accessibilityLabel("Libellé \(label.name)")
    }
}
struct LabelDot: View {
    var label: MailLabel
    var size: CGFloat = 12
    var body: some View { Circle().fill(Color(uiColor: UIColor(hex: label.shownColor.backgroundColor) ?? .systemGray)).frame(width: size, height: size) }
}

/// La liste attend sa première page : des formes à la place exacte des lignes.
struct RowSkeletons: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<8, id: \.self) { i in
                HStack(spacing: 12) {
                    Circle().frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 9) {
                        Capsule().frame(width: 110 + CGFloat(i * 37 % 60), height: 11)
                        Capsule().frame(width: 190 + CGFloat(i * 53 % 80), height: 10)
                    }
                    Spacer()
                }.frame(height: 76).padding(.horizontal, 16)
            }
            Spacer(minLength: 0)
        }.foregroundStyle(Theme.accent).accessibilityElement(children: .ignore).accessibilityLabel("Chargement des discussions")
    }
}
