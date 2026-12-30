import PliKit
import SwiftUI

/// Le carnet : on choisit une personne, tous nos échanges s'ouvrent.
struct PeopleView: View {
    @Environment(AppModel.self) private var app
    @Bindable var box: Mailbox
    @FocusState private var isTyping: Bool

    private var isSearching: Bool { !box.contactText.allSatisfy(\.isWhitespace) }

    var body: some View {
        let contacts = box.shownContacts
        FloatingList {
            Section {
                SearchField(hint: "Nom ou adresse", edge: 8, text: $box.contactText, isTyping: $isTyping).plainRow()
                if box.asksUnread { FilterChip(title: "Non lus") { box.askUnread(false) }.padding(.horizontal, 8).plainRow() }
                if box.asksUnread, box.hasUnreadArchives, !isSearching { Button("Marquer les archivés comme lus") { app.askReadArchives() }.buttonStyle(.pli()).frame(maxWidth: .infinity).padding(.vertical, 10).plainRow() }
                if contacts.isEmpty { empty.plainRow() }
            }
            Section { ForEach(contacts) { contact in
                Button { app.open(contact.id) } label: { row(contact) }.buttonStyle(.row).cardRow(isFirst: contact.id == contacts.first?.id, isLast: contact.id == contacts.last?.id)
                    .swipeActions(edge: .leading, allowsFullSwipe: true) { Button("Écrire", systemImage: "square.and.pencil") { app.write(to: [contact.address]) }.tint(Theme.swipe) }
                    // Le geste porte sur toute l'histoire avec cette personne : il se confirme d'un appui.
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { archive(contact) }
                    .contextMenu { ContactMenu(box: box, contact: contact) }
            } }
            if !contacts.isEmpty { Section { more.plainRow() } }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(Place.people.title)
        .fadesUnderTop(Theme.chat)
        .safeAreaBar(edge: .top, spacing: 0) {
            ListHeader(title: Place.people.title) {
                Button { app.place = .search } label: {
                    TopIcon("Retour à la recherche", "chevron.left").frame(width: 44, height: 44).contentShape(.circle)
                }
            } actions: { tools }
        }
    }

    /* --- Tous nos échanges --- */

    private func archive(_ contact: Contact) -> some View {
        Button("Archiver tout", systemImage: "archivebox") { Task { await box.archiveAll(contact) } }.tint(Theme.swipe)
    }

    /// Ce qu'on montre, et dans quel ordre : la même icône que dans Inbox, au même endroit.
    private var tools: some View {
        Menu {
            Toggle("Non lus seulement", isOn: Binding { box.asksUnread } set: { box.askUnread($0) })
            Section("Ranger par") { ForEach(ContactOrder.allCases, id: \.self) { order in Toggle(order.title, isOn: Binding { box.contactOrder == order } set: { _ in box.contactOrder = order }) } }
        } label: {
            TopIcon("Filtrer et ranger", box.asksUnread ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                .frame(width: 44, height: 44).contentShape(.circle)
        }
        .menuOrder(.fixed).accessibilityValue("\(box.asksUnread ? "Non lus, " : "")rangés par \(box.contactOrder.title.lowercased())")
    }

    private func row(_ contact: Contact) -> some View {
        let waits = contact.unread > 0, words = isSearching ? Excerpt.words(box.contactText) : []
        return HStack(spacing: 12) {
            Avatar(kind: .person, people: [contact.address], size: 40)
            VStack(alignment: .leading, spacing: 2) {
                RowHead { Text(marked(contact.name, words)).font(.pli(15, waits ? 700 : 600)) } detail: {
                    Text(box.contactOrder == .mails ? plural(contact.mails, "e-mail") : Dates.list(contact.last)).font(.pli(12)).monospacedDigit().foregroundStyle(Theme.muted)
                }
                HStack(spacing: 8) { Text(marked(contact.address.email, words)).font(.pli(13)).foregroundStyle(Theme.muted).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading); if waits { UnreadBadge(count: contact.unread) } }
            }.lineLimit(1)
        }.padding(.horizontal, 14).padding(.vertical, 8).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var more: some View {
        let hidden = box.hiddenContacts, next = min(hidden, Mailbox.pageOfContacts)
        if hidden > 0 { Button(hidden == 1 ? "Afficher le dernier" : hidden <= next ? "Afficher les \(next) derniers" : "Afficher \(next) de plus") { box.showMoreContacts() }.buttonStyle(.pli()).frame(maxWidth: .infinity).padding(.vertical, 18) }
        else if !isSearching, !box.asksUnread, !box.scan.isOver, !box.isOffline {
            if box.scan.isReading { ReadingProgress().frame(maxWidth: .infinity).frame(height: 60) }
            else { Button(box.scan.hasFailed ? "Réessayer" : "Chercher d’autres contacts") { Task { await box.readContacts(asked: true) } }.buttonStyle(.pli()).frame(maxWidth: .infinity).padding(.vertical, 18) }
        }
    }
    @ViewBuilder private var empty: some View {
        let reads = box.asksUnread ? box.unreadScan.isReading : isSearching ? box.scan.isSeeking : box.directoryStatus == .loading || box.scan.isReading
        Group {
            if reads { ReadingProgress().frame(maxWidth: .infinity) }
            else if box.asksUnread, box.isOffline { EmptyState(title: "Rien de non lu ici", text: "Hors connexion, Pli ne connaît que les e-mails déjà sur cet iPhone.", action: "Voir tous les contacts") { box.askUnread(false) } }
            else if box.asksUnread, box.unreadScan.hasFailed { EmptyState(title: "Gmail ne répond pas", text: "Impossible de vérifier ce qui n’est pas lu.", action: "Réessayer") { box.checkUnread() } }
            else if box.asksUnread { EmptyState(title: "Tout est lu", text: isSearching ? "Aucun non lu à ce nom." : "Aucun e-mail de tes contacts n’attend d’être lu.", action: "Voir tous les contacts") { box.askUnread(false) } }
            else if isSearching { EmptyState(title: "Aucun contact à ce nom", text: "Essaie son adresse, ou cherche dans tes messages.") }
            else if box.isOffline { EmptyState(title: "Pas encore de contacts", text: "Ils arriveront au retour du réseau.") }
            else if box.scan.hasFailed { EmptyState(title: "Les contacts ne se chargent pas", text: "Gmail ne répond pas.", action: "Réessayer") { Task { await box.readContacts(asked: true) } } }
            else { EmptyState(title: "Pas encore de contacts", text: "Les personnes à qui tu écris, et celles qui t’écrivent, se rangeront ici.") }
        }.padding(.top, 80)
    }
}

/// Appui long sur une personne : ici, un geste porte sur tous nos échanges, même anciens ou à plusieurs, et il le dit.
struct ContactMenu: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var contact: Contact

    var body: some View {
        Button("Écrire", systemImage: "square.and.pencil") { app.write(to: [contact.address]) }
        Button("Copier l’adresse") { UIPasteboard.general.string = contact.address.email; box.say("Adresse copiée") }
        RuleMenu(people: [contact.address])
        Divider()
        if contact.unread > 0 { Button("Tout marquer comme lu", systemImage: "envelope.open") { Task { await box.markAllRead(contact) } } }
        else { Button("Marquer comme non lu", systemImage: "envelope.badge") { Task { await box.markUnread(contact) } } }
        Button("Archiver tous nos échanges", systemImage: "archivebox") { Task { await box.archiveAll(contact) } }
        Button("Tout mettre à la corbeille…", systemImage: "trash", role: .destructive) { app.askTrash(contact) }.tint(.red)
    }
}
