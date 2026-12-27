import PliKit
import SwiftUI

struct InfoPanel: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    /// Fenêtre étroite : le volet cache la discussion.
    var covers = false

    var body: some View {
        if let identity = box.identity {
            let threads = Array((box.current?.threads ?? []).reversed())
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
                                    Menu { actions(person) } label: { Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(.rect) }
                                        .menuStyle(.button).buttonStyle(.pliTouch(12)).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.muted).accessibilityLabel("Actions pour \(displayName(person))")
                                }.contentShape(.rect).contextMenu { actions(person) }
                            }
                        }
                    }
                    if let conversation = box.current, !box.isElsewhere, !box.isDirectory { labels(conversation) }
                    if !threads.isEmpty { section(threads.count > 1 ? "\(threads.count) sujets" : "Sujet") { ForEach(threads) { topic($0) } } }
                }.padding(.bottom, 20)
            }
        } else { EmptyState(title: "Rien à montrer", text: "Ouvre une discussion pour voir ses sujets.", plain: true) }
    }

    @ViewBuilder private func actions(_ person: Address) -> some View {
        Button("Voir tous nos échanges", systemImage: "person.crop.circle") { box.meet(person) }
        Button("Nouveau message", systemImage: "square.and.pencil") { app.compose(to: [person]) }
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
                        // Le champ d'abord : en venant de l'accueil ou d'une seule colonne, la liste doit revenir à l'écran.
                        app.search()
                        if kind != .group, let one = people.first { box.roam(Criteria { $0.who = one.email }) }
                        else { box.searchText = people.map { $0.name.isEmpty ? $0.email : $0.name }.joined(separator: " ") }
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
                if covers { app.closePanel(remember: false) }
                app.go(to: thread.id)
            } label: { VStack(alignment: .leading, spacing: 1) {
                Text(subjectOf(thread)).font(.pli(13, 600))
                Text([plural(thread.messages.count, "message"), thread.messages.last.map { Dates.list($0.date) }, inbox || box.isElsewhere ? nil : "archivé"].compactMap { $0 }.joined(separator: " · ")).font(.pli(11.5)).foregroundStyle(Theme.muted)
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3).contentShape(.rect) }.buttonStyle(.pliTouch(8, spread: 6)).padding(.vertical, -3).help("Aller à ce sujet dans la discussion")
            Menu { EntryList(groups: TopicTag.entries(app, box, thread)) } label: { Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(.rect) }
                .menuStyle(.button).buttonStyle(.pliTouch(12)).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.muted).accessibilityLabel("Actions du sujet \(subjectOf(thread))")
        }
    }

    private func section(_ title: String, action: (String, () -> Void)? = nil, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title).font(.pli(12, 600)).foregroundStyle(Theme.muted).accessibilityAddTraits(.isHeader)
                Spacer()
                if let action { Button(action.0, action: action.1).buttonStyle(.pliWord).font(.pli(12, 600)).foregroundStyle(Theme.primary) }
            }
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 14).overlay(alignment: .top) { Theme.border.frame(height: 1) }
    }
}
