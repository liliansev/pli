import PliKit
import SwiftUI

/// Avant d'avoir tapé un mot : de quoi commencer par un filtre, dans toute la boîte.
private let searches: [(name: String, criteria: Criteria)] = [
    ("Pièce jointe", Criteria { $0.files = true }), ("Non lus", Criteria { $0.unread = true }), ("Favoris", Criteria { $0.starred = true }), ("7 derniers jours", Criteria { $0.period = .week }),
]

private func emptiness(_ view: String) -> (title: String, text: String) {
    switch Folder(rawValue: view) {
    case .inbox: ("Tout est trié", "Les nouveaux messages arriveront ici. Ce que tu as archivé reste dans Archives.")
    case .todos: ("Rien à faire", "Écris ce que tu as à faire avec N, ou transforme un e-mail en tâche avec T.")
    case .contacts: ("Pas encore de contacts", "Les personnes avec qui tu échanges se rangeront ici.")
    case .starred: ("Aucun favori", "Ajoute un message aux favoris pour le retrouver ici.")
    case .sent: ("Rien d’envoyé", "Tes messages envoyés s’afficheront ici.")
    case .draft: ("Aucun brouillon", "Un message commencé puis fermé est gardé ici.")
    case .archive: ("Archives vides", "Archive une discussion pour la ranger ici. Elle revient dans Inbox si on te répond.")
    case .spam: ("Pas de spam", "Gmail efface les spams après 30 jours.")
    case .trash: ("Corbeille vide", "Gmail efface son contenu après 30 jours.")
    case nil: ("Aucune discussion ici", "Ajoute ce libellé à une discussion pour la retrouver ici.")
    }
}

/// Dans la colonne centrale, le titre partage la ligne de la loupe. La fenêtre garde son nom.
private struct ListTitle: ViewModifier {
    var inColumn: Bool
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.toolbar(removing: inColumn ? .title : nil)
        } else { content }
    }
}

struct ConversationList: View {
    @Environment(AppModel.self) private var app
    @Bindable var box: Mailbox
    @State private var searching = false
    @State private var fieldFocus = 0
    @State private var emptyInbox = false
    @State private var emptyDrafts = false
    @State private var pendingResult: String?
    /// La souris est sur le message bref, posé au pied de la liste.
    @State private var noticed = false
    @AppStorage("showsSidebar") private var showsSidebar = true
    @FocusState private var focused: Bool

    /// Pages lues d'affilée sans rien trouver à montrer. Au bout de quelques-unes, on ne lit pas toute la boîte pour rien : on demande.
    @State private var barren = 0
    private static let patience = 6
    /// La personne a demandé la suite : sa recherche passe devant les lectures de fond.
    @State private var asked = false
    private func seek() async {
        let before = box.shown.count
        await box.loadMore(asked: asked)
        if box.shown.count > before { (barren, asked) = (0, false) } else { barren += 1 }
    }
    private func goOn() { (barren, asked) = (0, true); if box.moreFailed { Task { await seek() } } }
    private func restart() { (barren, asked) = (0, false) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                Group { if box.isDraftList { DraftList(box: box, focused: $focused, wasEmpty: emptyDrafts) } else if box.isDirectory { ContactList(box: box, focused: $focused) } else if box.isTodoList { TodoList(box: box, focused: $focused) } else { conversations } }
                    // En une colonne, les filtres s'ouvrent sur la liste.
                    .behind(noticed || app.isSingle && app.showsFilters)
            }.overlay(alignment: .bottom) { NoticeBar(box: box).covers($noticed).padding(.bottom, 12) }
                // Parti sous la souris, il rend la ligne qu'il cachait.
                .onChange(of: box.notice == nil) { _, gone in if gone { noticed = false } }
            // Sous la liste et non dessus : une ligne cachée derrière lui s'allumerait avec lui.
            if callsToSort { foot { SortCall(box: box, isRow: false) } }
            else if callsToClean { foot { Button { app.clean(.clutter) } label: { Label("Faire le ménage…", systemImage: "sparkles").frame(maxWidth: .infinity) }.buttonStyle(.pli).tip("Tout archiver d’un coup, ou s’en désabonner") } }
        }
        .background(Theme.background.ignoresSafeArea())
        .modifier(ListTitle(inColumn: titleInColumn))
        .navigationTitle(app.showsDrawer ? "" : box.title).navigationSubtitle((app.isNarrow ? app.showsDrawer : showsSidebar) ? "" : unread)
        .onChange(of: inboxResult, initial: true) { if let inboxResult { emptyInbox = inboxResult } }
        .onChange(of: draftResult, initial: true) { if let draftResult { emptyDrafts = draftResult } }
        .onChange(of: app.focusList) { focused = true }
        .onChange(of: app.focusSearch) {
            if showsSearch { fieldFocus += 1 } else { searching = true }
        }
        .onAppear {
            if app.searchWhenVisible {
                app.searchWhenVisible = false
                // Laisser AppKit installer le champ avant de lui rendre le clavier.
                Task { app.focusSearch += 1 }
            }
        }
        .onChange(of: [box.view, box.shelf.rawValue, box.search]) { restart() }
        .onChange(of: box.criteria) { restart() }
        .onChange(of: box.searchText) { pendingResult = nil }
        .onChange(of: box.shown.first?.key) {
            if let pendingResult, box.search == pendingResult, !box.shown.isEmpty {
                self.pendingResult = nil
                focusList()
            }
        }
    }

    /// Quand la barre latérale est cachée, son compteur vient sous le titre.
    private var unread: String {
        let count = box.isSearching || box.isDraftList || box.isDirectory ? 0 : box.unread(box.view, box.shelf)
        if count > 0, box.viewCounts[box.view]?.more == true || (box.splits && box.waitsForMore) { return "\(count)+ discussions non lues" }
        return count > 0 ? plural(count, "discussion non lue", "discussions non lues") : ""
    }

    private func focusList() {
        searching = false
        focused = true
        if box.selection.isEmpty, box.pickedDrafts.isEmpty { box.step(0) }
    }
    /// Dans le carnet, le champ cherche une personne. Partout ailleurs, il cherche dans les messages.
    private var typed: Binding<String> { box.isDirectory ? $box.contactText : $box.searchText }

    /* --- En-tête --- */

    private var titleInColumn: Bool {
        if #available(macOS 15, *) { return app.hasSidebar }
        return false
    }

    private var showsSearch: Bool {
        !titleInColumn || searching || !typed.wrappedValue.isEmpty || box.isSearching
    }

    /// Sans barre latérale, le tri n'a plus son bouton : il vient au pied d'Inbox.
    private var callsToSort: Bool {
        !app.hasSidebar && !app.showsDrawer && box.view == Folder.inbox.rawValue && !box.isSearching && box.selection.count < 2 && box.toSort.count > 0
    }
    /// Ce que personne n'a écrit s'écarte d'un coup, là où on le lit.
    private var callsToClean: Bool { box.splits && box.shelf != .people && !box.isSearching && box.selection.count < 2 && !box.shown.isEmpty }
    private func foot(@ViewBuilder _ content: () -> some View) -> some View {
        content().padding(.horizontal, RowHighlight.edge).padding(.vertical, 10)
            .overlay(alignment: .top) { Theme.border.frame(height: 1) }
    }

    private var searchField: some View {
        SearchBar(text: typed, prompt: box.isDirectory ? "Rechercher un contact" : "Rechercher partout", focus: fieldFocus) {
            searching = $0
            if !$0 { pendingResult = nil }
        } onDown: {
            if box.isDirectory { return focusList() }
            // Si la frappe vient de finir, les lignes sont encore celles de la recherche précédente.
            let query = box.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if query != box.search || (box.status == .loading && box.shown.isEmpty && !query.isEmpty) { pendingResult = query }
            else { focusList() }
        } onEscape: {
            if box.isSearching { box.filter(Criteria()) }
            searching = false
            focused = true
        }
        // La loupe vient de révéler le champ, AppKit a maintenant une vue à cibler.
        .onAppear { if searching { fieldFocus += 1 } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                if showsSearch {
                    searchField
                } else {
                    Text(box.title).font(.pli(21, 700)).lineLimit(1).padding(.leading, 10)
                        .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                    IconButton(title: "Rechercher (⌘F)", symbol: "magnifyingglass", size: 30) { app.search() }
                }
                if !app.hasSidebar { IconButton(title: app.writesTodo ? "Nouvelle tâche (⌘N)" : "Nouveau message (⌘N)", symbol: app.writesTodo ? "plus" : "square.and.pencil", size: 28) { app.write() } }
                Menu { EntryList(groups: folderEntries) } label: { Image(systemName: "ellipsis").font(.system(size: 15)).frame(width: 28, height: 28).contentShape(.rect) }
                    .menuStyle(.button).buttonStyle(.pliTouch(6)).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.muted)
                    .tip("Autres actions").accessibilityLabel("Autres actions")
            }
            if box.isDirectory { ContactOrderBar(box: box) }
            else if searching, box.searchText.isEmpty, !box.isSearching {
                PillStrip {
                    HStack(spacing: 14) {
                        FilterTab(title: "Contacts") { box.setView(Folder.contacts.rawValue) }
                        ForEach(searches, id: \.name) { one in FilterTab(title: one.name) { box.roam(one.criteria) } }
                    }
                }
            } else if box.canFilter { FilterBar(box: box) }
            if box.isOffline { offline }
        }
        .padding(.horizontal, RowHighlight.edge).padding(.bottom, 4)
    }

    /// Un état, pas une alerte : Pli continue avec ce que ce Mac connaît, et dit ce que deviennent les envois.
    private var offline: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "wifi.slash").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.muted)
            VStack(alignment: .leading, spacing: 1) {
                Text("Hors connexion").font(.pli(12.5, 650))
                Text(offlineText).font(.pli(12)).foregroundStyle(Theme.muted).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 10).padding(.vertical, 7).background(Theme.fill, in: .rect(cornerRadius: 10, style: .continuous)).accessibilityElement(children: .combine)
    }
    private var offlineText: String {
        if box.isSearching { return box.needsGmail ? "La recherche reprendra au retour du réseau." : "Voici ce que ce Mac a gardé." }
        return box.unsent.map { "\($0) en attente du réseau." } ?? "Tes envois partiront au retour du réseau."
    }

    private var folderEntries: [[Entry]] {
        [
            [Entry("Rechercher ou agir", "command", shortcut: "⌘K") { app.palette = true }],
            (box.view == Folder.inbox.rawValue && !box.shown.isEmpty ? [Entry("Faire le tri", "rectangle.stack") { app.sort() }] : [])
                + (box.view == Folder.inbox.rawValue ? [Entry("Faire le ménage…", "sparkles") { app.clean(.clutter) }, Entry("Repartir à neuf…", "archivebox") { app.clean(.fresh) }] : []),
            box.isDirectory && box.hiddenContacts > 0 ? [Entry("Afficher tous les contacts", "person.2") { box.showAllContacts() }] : [],
            [Entry("Relever le courrier", "arrow.clockwise", shortcut: "⇧⌘N") { Task { await box.sync(); await box.refresh() } }]
                + (box.isDraftList || !box.shown.contains { $0.unread > 0 } ? [] : [Entry(box.hasMore ? "Marquer comme lu ce qui est affiché" : "Tout marquer comme lu", "envelope.open") { box.markRead(box.shown.filter { $0.unread > 0 }.flatMap(box.scope)) }])
                + (box.canCreateViewFromList ? [Entry("Nouvelle vue…", "plus.rectangle.on.rectangle") { app.newView(box.draftView) }] : [])
                + [Entry("Raccourcis clavier", "keyboard") { app.showsShortcuts = true }],
            Density.allCases.map { density in Entry("Affichage \(density.title)", Look.shared.density == density ? "checkmark" : density.symbol) { Look.shared.density = density } },
            box.isElsewhere && !box.conversations.isEmpty ? [Entry(box.view == "TRASH" ? "Vider la corbeille…" : "Supprimer tous les spams…", "trash", destructive: true) { app.askEmpty() }] : [],
        ]
    }

    /* --- Liste --- */

    /// Une liste filtrée ne permet pas de conclure que toute la boîte est vide.
    /// Les conversations couvrent toutes les catégories avant le filtre de la barre latérale.
    private var inboxResult: Bool? {
        guard box.view == Folder.inbox.rawValue, !box.isSearching, !box.toSort.more,
              box.conversations.isEmpty else { return false }
        guard box.criteria.isEmpty, box.status != .loading else { return nil }
        return box.status == .ready && !box.hasMore
    }

    private var draftResult: Bool? {
        guard box.draftsStatus != .loading else { return nil }
        return box.draftsStatus == .ready && box.draftsNext == nil && box.shownDrafts.isEmpty
    }

    private var needsProgress: Bool {
        if box.status == .loading {
            // Le serveur relit la même liste ou un sous-ensemble d’Inbox déjà vide.
            if !box.hasMore && (box.loaded > 0 || emptyInbox && inboxResult != false) { return false }
            return true
        }
        return box.status == .ready && box.hasMore && !box.moreFailed && barren < Self.patience
    }

    @ViewBuilder private var conversations: some View {
        if case .failed = box.status, box.shown.isEmpty, box.isOffline {
            centered { offlineEmpty }
        } else if case .failed(let message) = box.status, box.conversations.isEmpty {
            centered { LoadError(message: message) { Task { await box.refresh() } } }
        } else if box.shown.isEmpty, needsProgress {
            ReadingProgress(delay: box.isSearching ? .milliseconds(600) : .milliseconds(260))
                .accessibilityLabel("Chargement des discussions").fillsColumn()
                .id(box.search)
                .task(id: box.status == .ready ? box.loaded : nil) {
                    if box.hasMore, box.status == .ready { await seek() }
                }
        } else if box.shown.isEmpty, box.hasMore {
            // Tout n'est pas lu : on ne peut pas dire qu'il n'y a rien.
            centered {
                EmptyState(title: box.moreFailed ? "La recherche s’est arrêtée" : "Pas encore trouvé", text: box.moreFailed ? "Gmail n’a pas répondu. Ce qui est déjà lu est gardé." : "Rien dans les messages les plus récents. Pli peut continuer plus loin.") {
                    Button(box.moreFailed ? "Réessayer" : "Chercher plus loin", action: goOn).buttonStyle(.pli).padding(.top, 12)
                }
            }
        } else if box.shown.isEmpty {
            centered {
                if box.isSearching, box.criteria.isEmpty {
                    EmptyState(title: "Rien pour « \(box.search.count > 40 ? "\(box.search.prefix(40))…" : box.search) »", text: "Essaie un nom, ou un seul mot du message.", plain: true) {
                        HStack(spacing: 8) {
                            Button("Effacer") { box.searchText = "" }.buttonStyle(.pli)
                            Button("Filtres…") { app.showsFilters = true }.buttonStyle(.pli).tip("Chercher par personne, date ou pièce jointe (⌥⌘F)")
                        }.padding(.top, 12)
                    }
                }
                else if box.isChanged { EmptyState(title: "Rien avec ces filtres", text: "Retires-en un, ou reviens à ceux de la vue.") { Button("Rétablir la vue") { box.restoreView() }.buttonStyle(.pli).padding(.top, 12) } }
                else if box.saved != nil { EmptyState(title: "Rien dans cette vue", text: "Les discussions qui répondent à ses filtres arriveront ici toutes seules.") }
                else if !box.criteria.isEmpty { EmptyState(title: "Rien avec ces filtres", text: "Retires-en un, ou affiche toutes tes discussions.") { Button("Tout afficher") { box.filter(Criteria()) }.buttonStyle(.pli).padding(.top, 12) } }
                else if box.splits, box.shelf != .people { emptyCategory }
                else { EmptyState(title: emptiness(box.view).title, text: emptiness(box.view).text) }
            }
        } else { list }
    }
    @ViewBuilder private var offlineEmpty: some View {
        if box.isSearching, box.search.count == 1 { EmptyState(title: "Continue d’écrire", text: "Hors connexion, il faut au moins deux lettres pour chercher.", plain: true) }
        else if box.isSearching, box.needsGmail { EmptyState(title: "Seul Gmail peut répondre", text: "Cette recherche reprendra au retour du réseau. Un nom ou un mot du message se cherche sans connexion.", plain: true) }
        else if box.isSearching { EmptyState(title: "Rien sur ce Mac", text: "Le reste de ta boîte sera fouillé au retour du réseau.", plain: true) }
        else { EmptyState(title: "Rien sur ce Mac", text: "La liste se remplira au retour du réseau.") }
    }
    @ViewBuilder private var emptyCategory: some View {
        switch box.shelf {
        case .social: EmptyState(title: "Aucun message des réseaux sociaux", text: "Les invitations et les réactions classées par Gmail arriveront ici.")
        case .promotions: EmptyState(title: "Aucune publicité", text: "Les offres et promotions repérées par Gmail arriveront ici.")
        case .newsletters: EmptyState(title: "Aucune newsletter", text: "Les lettres d’information et les envois de listes arriveront ici.")
        default: EmptyState(title: "Aucune notification", text: "Les reçus, les alertes et les autres messages automatiques arriveront ici.")
        }
    }
    private func centered(@ViewBuilder _ content: () -> some View) -> some View { content().fillsColumn() }

    /// Des tranches de la liste de la boîte. Aucun reclassement, même quand un rappel ramène un ancien fil.
    private struct Day: Identifiable {
        var id: Date?
        var rows: ArraySlice<Conversation>
    }

    private func days(_ rows: [Conversation]) -> [Day] {
        let flat = [Day(id: nil, rows: rows[...])]
        guard box.view == Folder.inbox.rawValue, !box.isSearching, Look.shared.density != .zen else { return flat }
        let calendar = Calendar.current
        let planned = box.planned
        var result: [Day] = []
        var start = rows.startIndex
        var interval: DateInterval?
        for i in rows.indices {
            let row = rows[i]
            var date = row.last.date
            if !planned.isEmpty {
                for thread in row.threads {
                    if let reminder = planned[thread.id]?.reminder, reminder.landed { date = max(date, reminder.due) }
                }
            }
            if let day = interval {
                if date >= day.start {
                    // Si une vue ne suit plus les jours, les dates restent sur les lignes.
                    guard date < day.end else { return flat }
                    continue
                }
                result.append(Day(id: day.start, rows: rows[start..<i]))
            }
            start = i
            guard let next = calendar.dateInterval(of: .day, for: date) else { return flat }
            interval = next
        }
        if let day = interval { result.append(Day(id: day.start, rows: rows[start...])) }
        return result
    }

    private var list: some View {
        let sections = days(box.shown)
        // Une sélection qui traverse un titre de jour reste visuellement séparée.
        let joins = sections.reduce(into: [String: Edge.Set]()) { result, day in
            guard box.selection.count > 1 else { return }
            result.merge(RowHighlight.joins(day.rows.map(\.key), box.selection)) { first, _ in first }
        }
        return ScrollViewReader { scroller in
            List(selection: $box.selection) {
                ForEach(sections) { day in
                    if let date = day.id {
                        Text(Dates.dayLabel(date, now: box.now).capitalizedFirst)
                            .font(.pli(12.5 * Look.shared.scale, 550)).foregroundStyle(Theme.muted)
                            .padding(.leading, 6).padding(.top, 8).padding(.bottom, 5)
                            .accessibilityAddTraits(.isHeader).selectionDisabled().listRowSeparator(.hidden)
                    }
                    ForEach(day.rows) { conversation in
                        let selected = box.selection.contains(conversation.key)
                        ConversationRow(box: box, conversation: conversation, selected: selected, grouped: day.id != nil).tag(conversation.key)
                            .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden)
                            .listRowBackground(RowHighlight(pointer: app.pointer, selected: selected, row: .talk(conversation.key), joins: joins[conversation.key] ?? [], hasKeys: NSApp.isFullKeyboardAccessEnabled && focused))
                            .swipeActions(edge: .trailing) { trailing(conversation) }
                            .swipeActions(edge: .leading) { leading(conversation) }
                    }
                }
                if box.hasMore, box.moreFailed || barren >= Self.patience {
                    Button(box.moreFailed ? "Réessayer" : "Chercher plus loin", action: goOn).buttonStyle(.pli).frame(maxWidth: .infinity).frame(height: 56).listRowSeparator(.hidden)
                } else if box.hasMore {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 50).listRowSeparator(.hidden)
                        .task(id: box.loaded) { await seek() }.accessibilityLabel("Chargement de la suite")
                } else if box.isSearching, box.status == .loading {
                    // Ce Mac a répondu, Gmail cherche encore dans le reste de la boîte.
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 50).listRowSeparator(.hidden).accessibilityLabel("Recherche dans le reste de la boîte")
                }
            }
            .listStyle(.inset).scrollContentBackground(.hidden).focused($focused)
            // Au démarrage, ou après avoir annulé le rangement de toute la liste,
            // le tableau peut apparaître bien après la colonne qui le contient.
            .task {
                await Task.yield()
                if !Task.isCancelled, !searching, !app.searchWhenVisible, !app.isCovered, !app.showsFilters,
                   !(NSApp.keyWindow?.firstResponder is NSText) { focused = true }
            }
            .onDisappear { focused = false }
            .contextMenu(forSelectionType: String.self) { keys in EntryList(groups: app.reach.isReading && keys.count > 1 ? [] : app.entries(box.shown.filter { keys.contains($0.key) })) } primaryAction: { _ in app.focusReply += 1 }
            .modifier(DiscussionKeys(box: box))
            .task(id: box.openKey) {
                guard let key = box.openKey else { return }
                // Laisser le tableau finir de changer sa sélection avant de le faire défiler.
                await Task.yield()
                if !Task.isCancelled, box.openKey == key { scroller.scrollTo(key) }
            }
            // Une ligne de résultats peut avoir la même clé qu'une discussion mais un autre
            // sujet et une autre position. Ne pas remanier le même tableau pendant Échap.
            .id(box.isSearching)
        }
    }

    @ViewBuilder private func trailing(_ conversation: Conversation) -> some View {
        if box.view == "TRASH" { Button("Restaurer", systemImage: "arrow.uturn.backward") { box.untrash(box.scope(conversation)) } }
        else if box.view == "SPAM" { Button("Pas un spam", systemImage: "checkmark.shield") { box.notSpam(box.scope(conversation)) } }
        else if conversation.inInbox { Button("Archiver", systemImage: "archivebox") { box.dismiss([conversation], .archive) }.tint(Theme.Side.of(.light).accent) }
        else { Button("Remettre", systemImage: "tray.and.arrow.down") { box.unarchive(box.scope(conversation)) } }
    }
    @ViewBuilder private func leading(_ conversation: Conversation) -> some View {
        if !box.isElsewhere {
            if conversation.unread > 0 { Button("Lu", systemImage: "envelope.open") { box.markRead(box.scope(conversation)) } }
            else { Button("Non lu", systemImage: "envelope.badge") { box.markUnread(conversation) } }
        }
    }

}

/// Les mêmes commandes dans la liste et dans la discussion quand elle occupe toute la fenêtre.
struct DiscussionKeys: ViewModifier {
    @Environment(AppModel.self) private var app
    let box: Mailbox
    var detail = false

    private var available: Bool {
        app.isFront && !app.isCovered && !app.showsFilters && app.question == nil
            && !(NSApp.keyWindow?.firstResponder is NSText)
    }

    func body(content: Content) -> some View {
        content
            .onKeyPress(phases: .down, action: press)
            .onDeleteCommand {
                if available, !box.isElsewhere { app.dismiss(box.selected, .trash) }
            }
    }

    private func press(_ press: KeyPress) -> KeyPress.Result {
        guard available, press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        if !detail, box.selection.isEmpty, press.key == .leftArrow || press.key == .rightArrow {
            return box.expandCurrent(press.key == .rightArrow) ? .handled : .ignored
        }
        if detail, press.key == .downArrow || press.key == .upArrow {
            box.step(press.key == .downArrow ? 1 : -1, extending: press.modifiers.contains(.shift))
            return .handled
        }
        if box.sorting != nil {
            switch press.key {
            case .rightArrow: box.passSorting(); return .handled
            case .leftArrow: box.backSorting(); return .handled
            case .escape: box.stopSorting(); return .handled
            default: break
            }
            let letter = press.characters.lowercased()
            if ["m", "u"].contains(letter) { box.leaveUnread(); return .handled }
            // Déjà dans mes tâches : E la coche, T et B en décident.
            if let todo = box.sortingTodo, ["e", "t", "b"].contains(letter) {
                if letter == "e" { box.finish(todo) } else { app.deciding = todo }
                return .handled
            }
        }
        // La sélection grandit encore : agir maintenant n'en prendrait qu'une partie.
        if app.reach.isReading, "etblmu#\u{7f}".contains(press.characters.lowercased()) { return .handled }
        switch press.characters.lowercased() {
        case "j": box.step(1)
        case "k": box.step(-1)
        case "e" where !box.isElsewhere: app.dismiss(box.selected, .archive)
        case "#", "\u{7f}": if !box.isElsewhere { app.dismiss(box.selected, .trash) }
        case "t", "b": if box.isElsewhere { return .ignored }; app.plan(box.selected, dated: press.characters.lowercased() == "b")
        case "l" where !box.isElsewhere: app.label(box.selected)
        // Sur un clavier français, la touche 2 donne « é ».
        case "2", "é": if box.sorting != nil { box.sprint() } else { return .ignored }
        case "m" where !box.isElsewhere: box.toggleRead(box.selected)
        case "u" where !box.isElsewhere: box.markUnread(box.selected)
        case "r", "\r": if box.openKey == nil || box.isElsewhere { return .ignored }; app.focusReply += 1
        case "n": app.compose()
        case "/": app.search()
        case "?": app.showsShortcuts = true
        case "\u{1b}" where !box.selection.isEmpty: box.close()
        default: return .ignored
        }
        return .handled
    }
}

/* --- Une ligne --- */

struct RowHighlight: View {
    /// Le bord de toute la colonne : titre, recherche, filtres et lignes s'y alignent.
    static let edge: CGFloat = 10
    /// Donné à la main : macOS dessine le fond d'une ligne à part, sans l'environnement de la liste.
    var pointer: Pointer
    var selected: Bool
    /// Comparée ici, pas dans la liste : la souris ne redessine que des fonds.
    var row: Pointer.Row
    var joins: Edge.Set = []
    /// Le clavier est dans cette liste. Ne se voit que si le Mac se pilote au clavier : sinon, on sait où l'on a cliqué.
    var hasKeys = false

    /// Après un tri ou un filtre, seuls les voisins encore sélectionnés se rejoignent.
    static func joins(_ rows: [String], _ selected: Set<String>) -> [String: Edge.Set] {
        guard selected.count > 1 else { return [:] }
        var edges = [String: Edge.Set]()
        for (a, b) in zip(rows, rows.dropFirst()) where selected.contains(a) && selected.contains(b) {
            edges[a, default: []].insert(.bottom)
            edges[b, default: []].insert(.top)
        }
        return edges
    }

    var body: some View {
        let radius: CGFloat = 7
        let top = joins.contains(.top) ? 0 : radius
        let bottom = joins.contains(.bottom) ? 0 : radius
        UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
            .fill(selected ? Theme.selection : pointer.row == row ? Theme.fill : .clear)
            .overlay { if hasKeys, selected { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.primary, lineWidth: 2) } }
            .padding(.horizontal, Self.edge)
            .padding(.top, top == 0 ? 0 : 2)
            .padding(.bottom, bottom == 0 ? 0 : 2)
    }
}

/// La bille des non-lus, dans la gouttière d'une ligne zen.
struct UnreadDot: View {
    var body: some View { Circle().fill(Theme.signal).overlay { Circle().strokeBorder(Theme.signalEdge) }.frame(width: 7, height: 7).offset(x: -13.5) }
}
/// Combien d'e-mails attendent d'être lus. Au-delà de 99, le nombre exact n'apprend plus rien.
struct UnreadBadge: View {
    var count: Int
    var body: some View {
        let scale = Look.shared.scale
        Text(count > 99 ? "99+" : String(count)).font(.pli(10.5 * scale, 700)).monospacedDigit().foregroundStyle(Theme.onSignal).padding(.horizontal, 5).frame(minWidth: 17 * scale, minHeight: 17 * scale)
            .background(Theme.signal, in: .capsule).overlay { Capsule().strokeBorder(Theme.signalEdge) }.fixedSize()
    }
}

private struct ZenLine<Name: View, Trailing: View>: View {
    var name: Name
    var subject: Text
    var unread = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        let scale = Look.shared.scale
        GeometryReader { area in
            HStack(spacing: 9) {
                name.frame(width: min(150 * scale, (area.size.width * 0.34).rounded()), alignment: .leading)
                subject.font(.pli(12.5 * scale, unread ? 500 : 400)).foregroundStyle(unread ? Theme.foreground.opacity(0.92) : Theme.muted).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                trailing.fixedSize()
            }
            .frame(width: area.size.width, height: area.size.height)
        }
    }
}

struct ConversationRow: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var conversation: Conversation
    var selected = false
    var grouped = false

    /// La souris et la frappe changent sans cesse : seule la ligne qu'elles touchent se redessine.
    var body: some View {
        ConversationLine(box: box, conversation: conversation, selected: selected, grouped: grouped, over: app.pointer.row == .talk(conversation.key), typed: box.hasReplyText(conversation.key) ? box.replyText(conversation.key) : "")
    }
}

private struct ConversationLine: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var conversation: Conversation
    var selected: Bool
    var grouped: Bool
    var over: Bool
    /// La réponse commencée ici.
    var typed: String
    private var look: Look { .shared }
    private var scale: Double { look.scale }

    private var last: MessageMeta { conversation.hit ?? conversation.last }
    private var words: [String] { conversation.hit == nil ? [] : Excerpt.words(box.search) }

    /// Ce qu'on a commencé à écrire, ici ou dans Gmail.
    private var unfinished: String? {
        if !typed.isEmpty { return Reader.start(typed) }
        guard conversation.hit == nil, !box.isElsewhere, box.folder != "SENT", conversation.unread == 0,
            let draft = box.draft(for: conversation)?.message, draft.date > last.date else { return nil }
        return draft.snippet.isEmpty ? "vide" : draft.snippet
    }
    /// « Tu as réagi avec 🙏 », quand le dernier message n'est qu'une réaction : son texte répète le nom de la personne.
    private var reaction: String? {
        guard conversation.hit == nil, let start = last.snippet.range(of: " a réagi avec "), last.snippet[start.upperBound...].count <= 3 else { return nil }
        return (box.mine.wrote(last) ? "Tu as" : "\(firstName(last.from)) a") + " réagi avec \(last.snippet[start.upperBound...])"
    }
    private func excerpt(_ request: String?) -> String {
        guard let hit = conversation.hit else { return reaction ?? request ?? Excerpt.after(conversation.subject, in: last.snippet) }
        if words.isEmpty || Excerpt.has(hit.snippet, words) { return Excerpt.around(hit.snippet, words) ?? hit.snippet }
        return box.bodies[hit.id].flatMap { Excerpt.around(Reader.plain($0), words) } ?? hit.snippet
    }

    /// Une seule information prioritaire par ligne. Le sujet reste disponible au survol et avec VoiceOver.
    private func summary(_ todo: Todo?) -> (line: Text, spoken: String, preferred: Bool) {
        if let pending = conversation.hit == nil ? box.unsent(conversation.key) : nil {
            let state = pending.isDoubtful ? "Peut-être pas parti" : "Pas parti"
            let message = Reader.start(pending.input.text)
            return (Text("\(state) : ").fontWeight(.semibold).foregroundStyle(Theme.destructive) + Text(message), "\(state) : \(message)", true)
        }
        if let unfinished {
            return (Text("Brouillon : ").fontWeight(.medium).foregroundStyle(Theme.primary) + Text(unfinished), "Brouillon : \(unfinished)", true)
        }
        let request = conversation.hit == nil ? box.actionPreview(conversation) : nil
        let excerpt = excerpt(request)
        let text = excerpt.isEmpty ? box.bodies[last.id].map(box.blank) ?? "Message sans texte" : excerpt
        let author = reaction != nil ? "" : box.mine.wrote(last) ? "Toi : " : conversation.kind == .group ? "\(firstName(last.from)) : " : ""
        let line = Text(author) + Text(marked(text, words))
        if let todo, todo.reminder?.landed != true {
            let when = todo.moment.map { " " + Dates.dueDay($0, now: box.now) } ?? ""
            return (Text("À faire\(when) · ").fontWeight(.medium).foregroundStyle(Theme.primary) + line, author + text, true)
        }
        return (line, author + text, request != nil)
    }

    private var name: some View {
        let unread = conversation.unread
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(marked(conversation.title, words))
                .font(.pli((look.density == .comfort ? 14.5 : 13.5) * scale, unread > 0 ? 750 : 400))
                .foregroundStyle(Theme.foreground)
            if unread > 1 {
                Text(unread > 99 ? "99+" : String(unread))
                    .font(.pli(12 * scale, 650)).monospacedDigit().foregroundStyle(Self.countInk).fixedSize()
            }
        }
    }

    /// Le jaune de Pli se lit comme une encre plus sombre sur fond clair.
    private static let countInk = Theme.color(.init(0.475, 0.11, 76), .init(0.87, 0.15, 92))

    private func stamp(_ todo: Todo?, showArchive: Bool) -> some View {
        let reminder = todo?.reminder, back = reminder?.landed == true
        let date = grouped ? Dates.timeOf(last.date) : Dates.list(last.date, now: box.now)
        return Text(back ? "À faire" : date)
            .font(.pli(12 * scale, reminder?.isNew == true ? 600 : 400)).monospacedDigit()
            .foregroundStyle(back ? Theme.primary : Theme.muted)
            .fixedSize().tip(Dates.full(last.date)).opacity(showArchive ? 0 : 1)
            .overlay(alignment: .trailing) {
                if showArchive {
                    Button { app.run(.archive, on: .talk(conversation.key), in: box) } label: {
                        Image(systemName: "archivebox").font(.system(size: 12 * scale)).foregroundStyle(Theme.primary)
                            .frame(width: 28, height: look.density == .compact ? 19 : 24).contentShape(.rect)
                    }
                    .buttonStyle(.pliTouch(5)).tip("Archiver (E)").accessibilityHidden(true)
                }
            }
    }

    var body: some View {
        let unread = conversation.unread
        let subject = conversation.hit.map { let bare = stripSubjectPrefix($0.subject); return bare.isEmpty ? "Sans objet" : bare } ?? conversation.subject
        let own = box.labels.filter { $0.isUser && conversation.labelIds.contains($0.id) }
        let named = own.isEmpty ? nil : (own.count > 1 ? "Libellés : " : "Libellé : ") + own.map(\.name).joined(separator: ", ")
        let canArchive = conversation.inInbox && !box.isElsewhere
        let showArchive = over && canArchive && box.selection.count < 2
        let todo = conversation.hit == nil ? box.todo(of: conversation) : nil
        let content = summary(todo)
        // Quand le nom de la ligne est l'objet, garder aussi le nom du correspondant.
        let byTopic = conversation.key.hasPrefix("t:") && conversation.hit == nil
        let second = byTopic ? Conversations.title(conversation.kind, conversation.people) : subject
        let topic = Text(marked(second, words))
        let main = content.preferred || (!words.isEmpty && !Excerpt.has(second, words)) ? content.line : topic
        let ring = selected ? Theme.selection : over ? Theme.fill : Theme.background
        let color = unread > 0 || selected ? Theme.foreground.opacity(0.88) : Theme.muted
        let details = [conversation.title, second, content.preferred ? content.spoken : nil, conversation.starred ? "Favori" : nil, todo.map(noted), named].compactMap { $0 }.joined(separator: "\n")
        Group {
            if look.density == .zen {
                ZenLine(name: name, subject: main, unread: unread > 0) { stamp(todo, showArchive: showArchive) }
            } else {
                let comfort = look.density == .comfort
                HStack(alignment: .top, spacing: 10) {
                    Avatar(kind: conversation.kind, people: conversation.people, isService: conversation.isService,
                           size: (comfort ? 37 : 30) * scale, ring: ring).padding(.top, 2 * scale)
                    VStack(alignment: .leading, spacing: 2 * scale) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            name
                            Spacer(minLength: 0)
                            stamp(todo, showArchive: showArchive)
                        }
                        if comfort, !content.preferred || byTopic {
                            topic.font(.pli(13.5 * scale)).foregroundStyle(color)
                            content.line.font(.pli(13 * scale)).foregroundStyle(Theme.muted)
                        } else {
                            main.font(.pli((comfort ? 13.5 : 12.5) * scale)).foregroundStyle(color)
                                .lineLimit(comfort ? 2 : 1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .tip(details)
        .lineLimit(1).padding(.horizontal, 10).frame(height: look.density.row * scale)
        .background(NoSystemSelection())
        // Après un redimensionnement, l'entrée dans la nouvelle ligne peut précéder
        // la sortie de l'ancienne. Un seul bouton d'archive peut être visible.
        .contentShape(.rect).lights(.talk(conversation.key))
        .task(id: over) {
            guard over else { return }
            // Traverser la liste ou la faire défiler ne déclenche pas une lecture par ligne.
            try? await Task.sleep(for: .milliseconds(160))
            if !Task.isCancelled { await box.prepare(conversation) }
        }
        .task(id: conversation.hit?.id) {
            if let hit = conversation.hit, !words.isEmpty, !Excerpt.has("\(hit.snippet) \(hit.subject) \(hit.from.name) \(hit.from.email)", words) { await box.loadFound(hit.id) }
        }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel([conversation.title, unread > 0 ? plural(unread, "non lu", "non lus") : nil, second, conversation.starred ? "favori" : nil, todo.map(noted), named].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue("\(content.spoken), \(Dates.list(last.date, now: box.now))")
        .accessibilityAction { box.open(conversation.key) }
        .accessibilityActions { if canArchive { Button("Archiver") { box.dismiss([conversation], .archive) } } }
    }
}

private extension ConversationLine {
    func noted(_ todo: Todo) -> String { "À faire : \(todo.title)" + (todo.moment.map { $0 > box.now ? ", \(Dates.moment($0, now: box.now))" : "" } ?? "") }
}

private extension View {
    /// Un texte qui passe à la ligne réclame une hauteur énorme quand la fenêtre mesure sa plus petite taille,
    /// et pousse alors les trois colonnes hors de l'écran. Un minimum de zéro l'en empêche.
    func fillsColumn() -> some View { frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped() }
}

/* --- Brouillons --- */

/// Comme Inbox : un brouillon choisi s'ouvre à côté, plusieurs se traitent ensemble.
private struct DraftList: View {
    @Environment(AppModel.self) private var app
    @Bindable var box: Mailbox
    var focused: FocusState<Bool>.Binding
    var wasEmpty: Bool

    var body: some View {
        let rows = box.shownDrafts
        if case .failed(let message) = box.draftsStatus, rows.isEmpty { LoadError(message: message) { Task { await box.refresh() } }.fillsColumn() }
        else if rows.isEmpty, box.draftsStatus == .loading, !wasEmpty || box.draftCount > 0 {
            ReadingProgress().accessibilityLabel("Chargement des brouillons").fillsColumn()
        }
        else if rows.isEmpty { EmptyState(title: emptiness("DRAFT").title, text: emptiness("DRAFT").text).fillsColumn() }
        else {
            let joins = RowHighlight.joins(rows.map(\.id), box.pickedDrafts)
            ScrollViewReader { scroller in
                List(selection: $box.pickedDrafts) {
                    ForEach(rows) { draft in
                        let selected = box.pickedDrafts.contains(draft.id)
                        DraftRow(box: box, draft: draft, selected: selected).tag(draft.id)
                            .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden)
                            .listRowBackground(RowHighlight(pointer: app.pointer, selected: selected, row: .draft(draft.id), joins: joins[draft.id] ?? []))
                            .swipeActions(edge: .trailing) { Button("Supprimer", systemImage: "trash", role: .destructive) { box.delete([draft]) } }
                    }
                    if box.draftsNext != nil {
                        Button("Voir les brouillons plus anciens") { Task { await box.loadMoreDrafts() } }.buttonStyle(.pli).frame(maxWidth: .infinity).frame(height: 56).listRowSeparator(.hidden).selectionDisabled()
                    }
                }
                .listStyle(.inset).scrollContentBackground(.hidden).focused(focused)
                .task { await Task.yield(); if !Task.isCancelled, !app.searchWhenVisible, !app.isCovered, !(NSApp.keyWindow?.firstResponder is NSText) { focused.wrappedValue = true } }
                .contextMenu(forSelectionType: String.self) { ids in EntryList(groups: app.entries(box.shownDrafts.filter { ids.contains($0.id) })) } primaryAction: { _ in app.focusReply += 1 }
                .onDeleteCommand { if isListening { app.askDiscard(box.pickedRows) } }
                .onKeyPress(phases: .down, action: press)
                .task(id: box.openDraft?.id) {
                    guard let id = box.openDraft?.id else { return }
                    // Laisser le tableau finir de changer sa sélection avant de le faire défiler.
                    await Task.yield()
                    if !Task.isCancelled { scroller.scrollTo(id) }
                }
            }
        }
    }

    private var isListening: Bool { app.isFront && !app.isCovered && app.question == nil && !(NSApp.keyWindow?.firstResponder is NSText) }

    /// Les mêmes lettres que dans les autres listes.
    private func press(_ press: KeyPress) -> KeyPress.Result {
        guard isListening, press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        switch press.characters.lowercased() {
        case "j": box.step(1)
        case "k": box.step(-1)
        case "#", "\u{7f}": app.askDiscard(box.pickedRows)
        case "r", "\r": if box.openDraft == nil { return .ignored }; app.focusReply += 1
        case "n": app.compose()
        case "/": app.search()
        case "?": app.showsShortcuts = true
        case "\u{1b}" where !box.pickedDrafts.isEmpty: box.close()
        default: return .ignored
        }
        return .handled
    }
}

private struct DraftRow: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var draft: DraftSummary
    var selected: Bool
    var body: some View { DraftLine(box: box, draft: draft, selected: selected, over: app.pointer.row == .draft(draft.id)) }
}

private struct DraftLine: View {
    var box: Mailbox
    var draft: DraftSummary
    var selected: Bool
    var over: Bool
    private var look: Look { .shared }

    var body: some View {
        let people = draft.message.to + draft.message.cc, scale = look.scale
        let name = Text(people.isEmpty ? "Sans destinataire" : people.map(displayName).joined(separator: ", ")).font(.pli((look.density == .comfort ? 14 : 13) * scale, look.density == .zen ? 500 : 600))
        let subject = Text(draft.message.subject.isEmpty ? "Sans objet" : draft.message.subject)
        let start = Text(draft.message.snippet.isEmpty ? "vide" : draft.message.snippet).foregroundStyle(Theme.muted)
        let date = Text(Dates.list(draft.message.date)).font(.pli(11.5 * scale)).foregroundStyle(Theme.muted)
        HStack(spacing: look.density == .comfort ? 12 : 9) {
            if look.density == .zen {
                ZenLine(name: name, subject: subject) { date }
            } else {
                Avatar(kind: people.count > 1 ? .group : .person, people: people.isEmpty ? [Address(name: box.me.name, email: box.me.email)] : people, size: look.density.avatar * scale, ring: selected ? Theme.selection : over ? Theme.fill : Theme.background)
                VStack(alignment: .leading, spacing: look.density == .comfort ? 2 : 0) {
                    HStack(alignment: .firstTextBaseline) { name; Spacer(minLength: 4); date.layoutPriority(1) }
                    if look.density == .comfort {
                        subject.font(.pli(13 * scale))
                        start.font(.pli(12.5 * scale))
                    } else { (subject + Text("  ") + start).font(.pli(12 * scale)) }
                }
            }
        }
        .lineLimit(1).padding(.horizontal, 10).frame(height: look.density.row * scale).background(NoSystemSelection())
        .contentShape(.rect).lights(.draft(draft.id))
        .accessibilityElement(children: .combine).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { box.pickedDrafts = [draft.id] }
    }
}
