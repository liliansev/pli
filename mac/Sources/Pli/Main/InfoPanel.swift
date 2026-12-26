import PliKit
import SwiftUI

struct InfoPanel: View {
    static let width: CGFloat = 290
    @Environment(AppModel.self) private var app
    var box: Mailbox
    /// Fenêtre étroite : le volet cache la discussion.
    var covers = false

    var body: some View {
        if let identity = box.identity {
            let threads = Array((box.current?.threads ?? []).reversed())
            let shown = Set(threads.prefix(15).map(\.id))
            let files = box.bodies.values.filter { shown.contains($0.threadId) }.sorted { $0.date > $1.date }.flatMap(\.attachments).filter { !$0.inline }
            ScrollView {
                VStack(spacing: 0) {
                    head(identity.kind, identity.title, identity.people, identity.isService)
                    if identity.kind == .group {
                        section("\(identity.people.count) personnes et toi") {
                            ForEach(identity.people, id: \.email) { person in
                                HStack(spacing: 9) {
                                    Avatar(kind: .person, people: [person], size: 30)
                                    VStack(alignment: .leading, spacing: 0) { Text(displayName(person)).font(.pli(12.5, 600)); Text(person.email).font(.pli(11.5)).foregroundStyle(Theme.muted).textSelection(.enabled) }.lineLimit(1)
                                    Spacer(minLength: 0)
                                }.contentShape(.rect).contextMenu {
                                    Button("Voir tous nos échanges") { box.meet(person) }
                                    Button("Nouveau message à \(displayName(person))") { app.compose(to: [person]) }
                                }
                            }
                        }
                    }
                    if let conversation = box.current, !box.isElsewhere, !box.isDirectory { labels(conversation) }
                    if !threads.isEmpty { section(threads.count > 1 ? "\(threads.count) sujets" : "Sujet") { ForEach(threads) { topic($0) } } }
                    section("Fichiers") {
                        let pictures = files.filter(\.isPicture)
                        if !pictures.isEmpty { GeometryReader { Pictures(box: box, files: Array(pictures.prefix(8)), width: $0.size.width) }.frame(height: height(min(pictures.count, 8))) }
                        if pictures.count > 8 { Text("et \(plural(pictures.count - 8, "autre photo", "autres photos")) dans la discussion").font(.pli(12)).foregroundStyle(Theme.muted) }
                        ForEach(files.filter { !$0.isPicture }, id: \.stableKey) { FileRow(box: box, file: $0) }
                        if threads.count > 15 { Text("Seulement ceux des 15 derniers sujets.").font(.pli(12)).foregroundStyle(Theme.muted) }
                        if files.isEmpty { Text("Les pièces jointes échangées s’afficheront ici.").font(.pli(12.5)).foregroundStyle(Theme.muted) }
                    }
                }.padding(.bottom, 20)
            }
        } else { EmptyState(title: "Rien à montrer", text: "Ouvre une discussion pour voir ses sujets et ses fichiers.", plain: true) }
    }

    /// Même calcul que la mosaïque, pour la largeur habituelle du panneau.
    private func height(_ count: Int) -> CGFloat {
        let width = Self.width - 32
        if count == 1 { return width * 0.75 }
        return CGFloat(count / 2) * ((width - 3) / 2 * 0.75 + 3) + (count % 2 == 1 ? width * 0.56 : 0)
    }

    private func head(_ kind: ConversationKind, _ title: String, _ people: [Address], _ isService: Bool) -> some View {
        VStack(spacing: 4) {
            Avatar(kind: kind, people: people, isService: isService, size: 72)
            Text(title).font(.pli(16, 700)).multilineTextAlignment(.center).padding(.top, 8)
            if kind != .group, let email = people.first?.email { Text(email).font(.pli(12)).foregroundStyle(Theme.muted).textSelection(.enabled).multilineTextAlignment(.center) }
            if !people.isEmpty {
                HStack {
                    Button("Écrire", systemImage: "square.and.pencil") { app.compose(to: people) }
                    Button("Rechercher", systemImage: "magnifyingglass") {
                        box.searchText = people.map { "{from:\($0.email) to:\($0.email)}" }.joined(separator: " ") + (kind == .group ? "" : " ")
                        app.search()
                    }
                }.buttonStyle(.pli).padding(.top, 12)
            }
        }.frame(maxWidth: .infinity).padding(.horizontal, 14).padding(.vertical, 18)
    }

    private func labels(_ conversation: Conversation) -> some View {
        let own = box.labels.filter { $0.isUser && conversation.labelIds.contains($0.id) }
        return section("Libellés", action: ("Modifier", { app.label([conversation]) })) {
            if own.isEmpty { Text("Aucun libellé sur cette discussion.").font(.pli(12.5)).foregroundStyle(Theme.muted) }
            ForEach(own) { label in HStack(spacing: 7) { LabelDot(label: label); Text(label.name).font(.pli(12.5, 500)) } }
        }
    }

    private func topic(_ thread: ThreadSummary) -> some View {
        let inbox = thread.messages.contains { $0.has("INBOX") }
        return HStack {
            Circle().fill(box.hues[thread.id].map(Theme.name) ?? Theme.muted).frame(width: 8, height: 8).accessibilityHidden(true)
            Button {
                if covers { app.showsInfo = false }
                app.topicShown = (thread.id, app.topicShown.count + 1)
            } label: { VStack(alignment: .leading, spacing: 1) {
                Text(subjectOf(thread)).font(.pli(13, 600))
                Text([plural(thread.messages.count, "message"), thread.messages.last.map { Dates.list($0.date) }, inbox || box.isElsewhere ? nil : "archivé"].compactMap { $0 }.joined(separator: " · ")).font(.pli(11.5)).foregroundStyle(Theme.muted)
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain).help("Aller à ce sujet dans la discussion")
            Menu { EntryList(groups: TopicTag.entries(app, box, thread)) } label: { Image(systemName: "ellipsis").frame(width: 22, height: 22).contentShape(.rect) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.muted).accessibilityLabel("Actions du sujet \(subjectOf(thread))")
        }
    }

    private func section(_ title: String, action: (String, () -> Void)? = nil, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title).font(.pli(12, 600)).foregroundStyle(Theme.muted).accessibilityAddTraits(.isHeader)
                Spacer()
                if let action { Button(action.0, action: action.1).buttonStyle(.plain).font(.pli(12, 600)).foregroundStyle(Theme.primary) }
            }
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 14).overlay(alignment: .top) { Theme.border.frame(height: 1) }
    }
}
