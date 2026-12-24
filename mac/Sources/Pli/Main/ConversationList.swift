import PliKit
import SwiftUI

/// Recherches toutes prêtes : elles montrent aussi la syntaxe de Gmail.
private let searches = [
    ("Avec pièce jointe", "has:attachment"), ("Non lus", "is:unread"), ("Ces 7 derniers jours", "newer_than:7d"), ("Envoyés par moi", "from:me"), ("Gros fichiers", "larger:5M"),
]

private func emptiness(_ view: String) -> (title: String, text: String) {
    switch Folder(rawValue: view) {
    case .inbox: ("Tout est trié", "Les nouveaux messages arriveront ici. Ce que tu as archivé reste dans Archives.")
    case .starred: ("Aucun favori", "Ajoute une étoile à un message pour le retrouver ici.")
    case .sent: ("Rien d'envoyé", "Tes messages envoyés s'afficheront ici.")
    case .draft: ("Aucun brouillon", "Un message commencé puis fermé est gardé ici.")
    case .archive: ("Archives vides", "Archive une discussion pour la ranger ici. Elle revient dans la boîte de réception si on te répond.")
    case .spam: ("Pas de spam", "Gmail efface les spams après 30 jours.")
    case .trash: ("Corbeille vide", "Gmail efface son contenu après 30 jours.")
    case nil: ("Aucune discussion ici", "Ajoute ce libellé à une discussion pour la retrouver ici.")
    }
}

struct ConversationList: View {
    @Environment(AppModel.self) private var app
    @Bindable var box: Mailbox
    @State private var searching = false
    @FocusState private var focused: Bool

    /// Pages lues d'affilée sans rien trouver à montrer. Au bout de quelques-unes, on ne lit pas toute la boîte pour rien : on demande.
    @State private var barren = 0
    private static let patience = 6
    private func seek() async {
        let before = box.shown.count
        await box.loadMore()
        barren = box.shown.count > before ? 0 : barren + 1
    }

    private var showsDrafts: Bool { box.view == Folder.draft.rawValue && !box.isSearching }

    var body: some View {
        VStack(spacing: 0) {
            header
            if showsDrafts { DraftList(box: box) } else { conversations }
        }
        .background { Theme.background.ignoresSafeArea() }
        .navigationTitle(box.title).navigationSubtitle(unread)
        .onChange(of: app.focusList) { focusList() }
        .onAppear { focused = true }
        .onChange(of: [box.view, box.shelf.rawValue, box.filter.rawValue, box.search]) { barren = 0 }
    }

    private var unread: String {
        let count = box.isSearching || showsDrafts ? 0 : box.unread(box.view, box.shelf)
        return count > 0 ? plural(count, "discussion non lue", "discussions non lues") : ""
    }

    private func focusList() {
        focused = true
        if box.selection.isEmpty { box.step(0) }
    }

    /* --- En-tête --- */

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SearchField(text: $box.searchText, focus: app.focusSearch) { searching = $0 } onDown: { focusList() }.frame(height: 28)
                Menu { EntryList(groups: folderEntries) } label: { Image(systemName: "ellipsis.circle").font(.system(size: 15)) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.muted)
                    .help("Autres actions").accessibilityLabel("Autres actions")
            }
            if searching, box.searchText.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(searches.filter { !box.me.demo || !$0.1.hasPrefix("larger") }, id: \.1) { name, query in
                            Button(name) { box.searchText = query }.buttonStyle(.plain).font(.pli(12, 500)).padding(.horizontal, 10).frame(height: 24).background(Theme.secondary, in: .capsule)
                        }
                    }
                }.scrollIndicators(.never).frame(height: 24)
            } else if !showsDrafts {
                // Quatre filtres dépassent dans une fenêtre étroite : la rangée défile au lieu d'élargir la colonne.
                ScrollView(.horizontal) { HStack(spacing: 4) {
                    ForEach(box.splits ? [.all, .unread] : ListFilter.allCases) { filter in
                        let on = box.filter == filter
                        Button { box.filter = filter } label: {
                            Text(filter.title).font(.pli(12, on ? 600 : 500)).lineLimit(1).fixedSize().padding(.horizontal, 8.5).frame(height: 24)
                                .foregroundStyle(on ? Theme.onPrimary : Theme.muted).background(on ? Theme.primary : Theme.fill, in: .capsule).contentShape(.capsule)
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                } }.scrollIndicators(.never).scrollBounceBehavior(.basedOnSize, axes: .horizontal).frame(height: 24).padding(.trailing, -14).accessibilityElement(children: .contain).accessibilityLabel("Filtrer les discussions")
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 10)
    }

    private var folderEntries: [[Entry]] {
        let unread = box.shown.filter { $0.unread > 0 }.flatMap(\.threads)
        return [
            [Entry("Actualiser", "arrow.clockwise") { Task { await box.refresh() } }]
                + (unread.isEmpty || showsDrafts ? [] : [Entry("Tout marquer comme lu", "envelope.open") { box.markRead(unread) }])
                + [Entry("Raccourcis clavier", "keyboard") { app.showsShortcuts = true }],
            Density.allCases.map { density in Entry("Affichage \(density.title)", Look.shared.density == density ? "checkmark" : density.symbol) { Look.shared.density = density } },
            box.isElsewhere && !box.conversations.isEmpty ? [Entry(box.view == "TRASH" ? "Vider la corbeille…" : "Supprimer tous les spams…", "trash", destructive: true) { app.askEmpty() }] : [],
        ]
    }

    /* --- Liste --- */

    @ViewBuilder private var conversations: some View {
        if case .failed(let message) = box.status, box.conversations.isEmpty {
            centered { LoadError(message: message) { Task { await box.refresh() } } }
        } else if box.shown.isEmpty, box.status == .loading || (box.hasMore && barren < Self.patience) {
            RowSkeletons().task(id: "\(box.loaded) \(box.status == .ready)") { if box.hasMore, box.status == .ready { await seek() } }
        } else if box.shown.isEmpty {
            centered {
                if box.isSearching { EmptyState(title: "Aucun résultat", text: "Essaie un nom, un mot du message, ou une recherche Gmail comme from:marie has:attachment.", plain: true) }
                else if box.filter != .all { EmptyState(title: "Rien avec ce filtre", text: "Reviens sur Tout pour voir toutes tes discussions.") { Button("Tout afficher") { box.filter = .all }.padding(.top, 12) } }
                else if box.splits, box.shelf == .news { EmptyState(title: "Aucune notification", text: "Newsletters, reçus et alertes arriveront ici, à l'écart de tes conversations.") }
                else { EmptyState(title: emptiness(box.view).title, text: emptiness(box.view).text) }
            }
        } else { list }
    }
    private func centered(@ViewBuilder _ content: () -> some View) -> some View { content().frame(maxWidth: .infinity, maxHeight: .infinity) }

    private var list: some View {
        ScrollViewReader { scroller in
            List(selection: $box.selection) {
                ForEach(box.shown) { conversation in
                    ConversationRow(box: box, conversation: conversation).tag(conversation.key)
                        .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden)
                        .listRowBackground(RoundedRectangle(cornerRadius: 12).fill(box.selection.contains(conversation.key) ? Theme.selection : .clear).padding(.horizontal, 6))
                        .swipeActions(edge: .trailing) { trailing(conversation) }
                        .swipeActions(edge: .leading) { leading(conversation) }
                }
                if box.hasMore, barren >= Self.patience {
                    Button("Chercher plus loin") { barren = 0 }.controlSize(.small).frame(maxWidth: .infinity).frame(height: 50).listRowSeparator(.hidden)
                } else if box.hasMore {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 50).listRowSeparator(.hidden)
                        .task(id: box.loaded) { await seek() }.accessibilityLabel("Chargement de la suite")
                }
            }
            .listStyle(.inset).scrollContentBackground(.hidden).focused($focused)
            .contextMenu(forSelectionType: String.self) { keys in EntryList(groups: app.entries(box.shown.filter { keys.contains($0.key) })) } primaryAction: { _ in app.focusReply += 1 }
            .onKeyPress(phases: .down, action: press)
            .onDeleteCommand { box.dismiss(box.selected, box.isElsewhere ? .archive : .trash) }
            .onChange(of: box.openKey) { _, key in if let key { scroller.scrollTo(key) } }
        }
    }

    @ViewBuilder private func trailing(_ conversation: Conversation) -> some View {
        if box.view == "TRASH" { Button("Restaurer", systemImage: "arrow.uturn.backward") { box.untrash(conversation.threads) } }
        else if box.view == "SPAM" { Button("Pas un spam", systemImage: "checkmark.shield") { box.notSpam(conversation.threads) } }
        else if conversation.inInbox { Button("Archiver", systemImage: "archivebox") { box.dismiss([conversation], .archive) }.tint(Theme.Side.of(.light).accent) }
        else { Button("Remettre", systemImage: "tray.and.arrow.down") { box.unarchive(conversation.threads) } }
    }
    @ViewBuilder private func leading(_ conversation: Conversation) -> some View {
        if !box.isElsewhere {
            if conversation.unread > 0 { Button("Lu", systemImage: "envelope.open") { box.markRead(conversation.threads) } }
            else { Button("Non lu", systemImage: "envelope.badge") { box.markUnread(conversation) } }
        }
    }

    /// Une lettre suffit tant qu'on est dans la liste.
    private func press(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.subtracting([.shift, .numericPad, .capsLock]).isEmpty else { return .ignored }
        let list = box.selected
        switch press.characters.lowercased() {
        case "e" where !list.isEmpty && !box.isElsewhere: box.dismiss(list, .archive)
        case "#" where !list.isEmpty && !box.isElsewhere: box.dismiss(list, .trash)
        case "l" where !list.isEmpty && !box.isElsewhere: app.labelling = LabelRequest(threads: list.flatMap(box.scope))
        case "u" where !list.isEmpty && !box.isElsewhere: list.forEach(box.markUnread)
        case "r", "\r": if box.openKey == nil { return .ignored }; app.focusReply += 1
        case "n": app.compose()
        case "/": app.focusSearch += 1
        case "?": app.showsShortcuts = true
        case "\u{1b}" where !box.selection.isEmpty: box.close()
        default: return .ignored
        }
        return .handled
    }
}

/* --- Une ligne --- */

struct ConversationRow: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var conversation: Conversation
    @State private var over = false
    private var look: Look { .shared }
    private var scale: Double { look.scale }

    private var last: MessageMeta { conversation.hit ?? conversation.last }
    private var words: [String] { conversation.hit == nil ? [] : Excerpt.words(box.search) }

    /// Ce qu'on a commencé à écrire, ici ou dans Gmail.
    private var unfinished: String? {
        let typed = box.replyText(conversation.key)
        if !typed.isEmpty { return typed }
        guard conversation.hit == nil, !box.isElsewhere, box.view != "SENT", conversation.unread == 0,
            let draft = box.draft(for: conversation)?.message, draft.date > last.date else { return nil }
        return draft.snippet.isEmpty ? "vide" : draft.snippet
    }
    /// « Tu as réagi avec 🙏 », quand le dernier message n'est qu'une réaction : son texte répète le nom de la personne.
    private var reaction: String? {
        guard conversation.hit == nil, let start = last.snippet.range(of: " a réagi avec "), last.snippet[start.upperBound...].count <= 3 else { return nil }
        return (box.mine.contains(last.from.email) ? "Tu as" : "\(firstName(last.from)) a") + " réagi avec \(last.snippet[start.upperBound...])"
    }
    private var excerpt: String {
        guard let hit = conversation.hit else { return reaction ?? last.snippet }
        if words.isEmpty || Excerpt.has(hit.snippet, words) { return Excerpt.around(hit.snippet, words) ?? hit.snippet }
        return box.bodies[hit.id].flatMap { Excerpt.around(Reader.plain($0), words) } ?? hit.snippet
    }

    private var preview: Text {
        if let unfinished { return Text("Brouillon : ").fontWeight(.medium).foregroundStyle(Theme.destructive) + Text(unfinished) }
        let fromMe = box.mine.contains(last.from.email)
        let text = excerpt.isEmpty ? "Message sans texte" : excerpt
        if let reaction { return Text(reaction) }
        if fromMe { return Text("Toi : ") + Text(marked(text, words)) }
        return Text(conversation.kind == .group ? "\(firstName(last.from)) : " : "") + Text(marked(text, words))
    }

    var body: some View {
        let unread = conversation.unread
        let subject = conversation.hit.map { let bare = stripSubjectPrefix($0.subject); return bare.isEmpty ? "Sans objet" : bare } ?? conversation.subject
        let labels = box.labels.filter { $0.isUser && conversation.labelIds.contains($0.id) }.prefix(3)
        let canArchive = conversation.inInbox && !box.isElsewhere
        // Rangées par sujet, les discussions portent déjà leur sujet en titre : on montre avec qui.
        let second = conversation.key.hasPrefix("t:") && conversation.hit == nil ? Conversations.title(conversation.kind, conversation.people) : subject
        let name = Text(marked(conversation.title, words)).font(.pli((look.density == .comfort ? 14 : 13) * scale, unread > 0 ? 700 : look.density == .zen ? 500 : 600)).foregroundStyle(Theme.foreground)
        let date = Text(Dates.list(last.date)).font(.pli(11.5 * scale, unread > 0 ? 600 : 400)).monospacedDigit().foregroundStyle(unread > 0 ? Theme.foreground : Theme.muted).help(Dates.full(last.date))
        let topic = Text(marked(second, words))
        let archive = Button { box.dismiss([conversation], .archive) } label: { Image(systemName: "archivebox").font(.system(size: 12 * scale)).foregroundStyle(Theme.muted).frame(width: 20, height: 16).contentShape(.rect) }
            .buttonStyle(.plain).help("Archiver (E)").accessibilityHidden(true)
        let star = Image(systemName: "star.fill").font(.system(size: 9.5 * scale)).foregroundStyle(Theme.star)
        let badge = Text(unread, format: .number).font(.pli(10.5 * scale, 700)).monospacedDigit().foregroundStyle(Theme.onSignal).padding(.horizontal, 5).frame(minWidth: 17 * scale, minHeight: 17 * scale).background(Theme.signal, in: .capsule)
        Group {
            switch look.density {
            case .comfort:
                HStack(spacing: 12) {
                    Avatar(kind: conversation.kind, people: conversation.people, size: Density.comfort.avatar * scale)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) { name; Spacer(minLength: 4); date.layoutPriority(1) }
                        topic.font(.pli(13 * scale, unread > 0 ? 600 : 400)).foregroundStyle(Theme.foreground.opacity(unread > 0 ? 1 : 0.88))
                        HStack(spacing: 5) {
                            preview.font(.pli(12.5 * scale)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading)
                            if over, canArchive { archive } else {
                                ForEach(labels) { LabelDot(label: $0, size: 8) }
                                if conversation.starred { star }
                                if unread > 0 { badge }
                            }
                        }.frame(height: 18 * scale)
                    }
                }
            case .compact:
                HStack(spacing: 9) {
                    Avatar(kind: conversation.kind, people: conversation.people, size: Density.compact.avatar * scale)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) { name; Spacer(minLength: 4); date.layoutPriority(1) }
                        HStack(spacing: 5) {
                            (topic.foregroundStyle(Theme.foreground.opacity(0.9)) + Text("  ") + preview.foregroundStyle(Theme.muted)).font(.pli(12 * scale)).frame(maxWidth: .infinity, alignment: .leading)
                            if over, canArchive { archive } else {
                                ForEach(labels) { LabelDot(label: $0, size: 7) }
                                if conversation.starred { star }
                                if unread > 0 { badge }
                            }
                        }.frame(height: 17 * scale)
                    }
                }
            case .zen:
                HStack(spacing: 8) {
                    Circle().fill(unread > 0 ? Theme.signal : .clear).frame(width: 7, height: 7)
                    name.frame(width: 104 * scale, alignment: .leading)
                    (unfinished == nil ? topic : preview).font(.pli(12.5 * scale)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading)
                    if over, canArchive { archive } else { if conversation.starred { star }; date.layoutPriority(1) }
                }
            }
        }
        .lineLimit(1).padding(.horizontal, 8).frame(height: look.density.row * scale).contentShape(.rect).onHover { over = $0 }
        .task(id: conversation.hit?.id) {
            if let hit = conversation.hit, !words.isEmpty, !Excerpt.has("\(hit.snippet) \(hit.subject) \(hit.from.name) \(hit.from.email)", words) { await box.loadFound(hit.id) }
        }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel([conversation.title, unread > 0 ? plural(unread, "non lu", "non lus") : nil, subject, conversation.starred ? "favori" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue("\(unfinished.map { "Brouillon : \($0)" } ?? excerpt), \(Dates.list(last.date))\(labels.isEmpty ? "" : ", libellés : " + labels.map(\.name).joined(separator: ", "))")
        .accessibilityAction(named: "Archiver") { if canArchive { box.dismiss([conversation], .archive) } }
    }
}

private struct RowSkeletons: View {
    var body: some View {
        let look = Look.shared
        VStack(spacing: 0) {
            ForEach(0..<(look.density == .comfort ? 7 : 11), id: \.self) { i in
                HStack(spacing: 11) {
                    if look.density != .zen { Circle().frame(width: look.density.avatar * look.scale, height: look.density.avatar * look.scale) }
                    VStack(alignment: .leading, spacing: 7) {
                        Capsule().frame(width: 90 + CGFloat(i * 37 % 60), height: 10)
                        if look.density != .zen { Capsule().frame(width: 150 + CGFloat(i * 53 % 80), height: 9) }
                    }
                    Spacer()
                }.frame(height: look.density.row * look.scale).padding(.horizontal, 24)
            }
            Spacer()
        }.foregroundStyle(Theme.accent).accessibilityElement(children: .ignore).accessibilityLabel("Chargement des discussions")
    }
}

/* --- Brouillons --- */

private struct DraftList: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @State private var picked: String?
    private var look: Look { .shared }

    var body: some View {
        if case .failed(let message) = box.draftsStatus { LoadError(message: message) { Task { await box.refresh() } }.frame(maxHeight: .infinity) }
        else if box.shownDrafts.isEmpty, box.draftsStatus == .loading { RowSkeletons() }
        else if box.shownDrafts.isEmpty { EmptyState(title: emptiness("DRAFT").title, text: emptiness("DRAFT").text).frame(maxWidth: .infinity, maxHeight: .infinity) }
        else {
            List(selection: $picked) {
                ForEach(box.shownDrafts) { draft in
                    let people = draft.message.to + draft.message.cc
                    let name = Text(people.isEmpty ? "Sans destinataire" : people.map(displayName).joined(separator: ", ")).font(.pli((look.density == .comfort ? 14 : 13) * look.scale, look.density == .zen ? 500 : 600))
                    let subject = Text(draft.message.subject.isEmpty ? "Sans objet" : draft.message.subject)
                    let start = Text(draft.message.snippet.isEmpty ? "vide" : draft.message.snippet).foregroundStyle(Theme.muted)
                    let date = Text(Dates.list(draft.message.date)).font(.pli(11.5 * look.scale)).foregroundStyle(Theme.muted)
                    HStack(spacing: 11) {
                        if look.density == .zen {
                            name.frame(width: 118 * look.scale, alignment: .leading)
                            subject.font(.pli(12.5 * look.scale)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading)
                            date.layoutPriority(1)
                        } else {
                            Avatar(kind: people.count > 1 ? .group : .person, people: people.isEmpty ? [Address(name: box.me.name, email: box.me.email)] : people, size: look.density.avatar * look.scale)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(alignment: .firstTextBaseline) { name; Spacer(minLength: 4); date.layoutPriority(1) }
                                if look.density == .comfort {
                                    subject.font(.pli(13 * look.scale))
                                    start.font(.pli(12.5 * look.scale))
                                } else { (subject + Text("  ") + start).font(.pli(12 * look.scale)) }
                            }
                        }
                    }
                    .lineLimit(1).padding(.horizontal, 8).frame(height: look.density.row * look.scale).tag(draft.id).listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4))
                    .listRowBackground(RoundedRectangle(cornerRadius: 12).fill(picked == draft.id ? Theme.selection : .clear).padding(.horizontal, 6)).accessibilityElement(children: .combine)
                }
                if box.draftsNext != nil { Button("Voir les brouillons plus anciens") { Task { await box.loadMoreDrafts() } }.frame(maxWidth: .infinity) }
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            // Un clic ouvre le brouillon, comme une discussion.
            .onChange(of: picked) { _, id in if let draft = box.drafts.first(where: { $0.id == id }) { Task { await app.resume(draft); picked = nil } } }
        }
    }
}
