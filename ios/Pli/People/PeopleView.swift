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
        List {
            field.plainRow()
            filters.plainRow()
            if box.asksUnread, box.hasUnreadArchives, !isSearching { Button("Marquer les archivés comme lus") { app.askReadArchives() }.buttonStyle(.pli()).frame(maxWidth: .infinity).padding(.vertical, 10).plainRow() }
            if contacts.isEmpty { empty.plainRow() }
            ForEach(contacts) { contact in
                Button { app.open(contact.id) } label: { row(contact) }.buttonStyle(.row).plainRow()
                    .swipeActions(edge: .leading, allowsFullSwipe: true) { Button("Écrire", systemImage: "square.and.pencil") { app.write(to: [contact.address]) }.tint(Theme.primary) }
                    // Le geste porte sur toute l'histoire avec cette personne : il se confirme d'un appui.
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { archive(contact) }
                    .contextMenu { ContactMenu(box: box, contact: contact) }
            }
            if !contacts.isEmpty { more.plainRow() }
        }
        .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).scrollContentBackground(.hidden).background(Theme.background)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar(box: box).padding(.bottom, box.notice == nil ? 0 : 10) }
        .navigationTitle("Contacts")
    }

    /* --- Tous nos échanges --- */

    private func archive(_ contact: Contact) -> some View {
        Button("Archiver tout", systemImage: "archivebox") { Task { await box.archiveAll(contact) } }.tint(Theme.primary)
    }

    /// Le champ du système ramenait le titre en petit au centre, au contraire des autres onglets.
    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.muted)
            TextField("Nom ou adresse", text: $box.contactText, prompt: Text("Nom ou adresse").foregroundStyle(Theme.muted)).font(.pli(17)).textContentType(.name).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).focused($isTyping)
            if !box.contactText.isEmpty { Button { box.contactText = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(Theme.muted).frame(width: 44, height: 44) }.buttonStyle(.press).accessibilityLabel("Effacer").padding(.trailing, -12) }
        }.padding(.horizontal, 16).frame(minHeight: 48).background(Theme.accent, in: .capsule).contentShape(.capsule).onTapGesture { isTyping = true }.padding(.horizontal, 16).padding(.vertical, 6)
    }

    private var filters: some View {
        HStack(spacing: 8) {
            Button { box.askUnread(!box.asksUnread) } label: { pill("Non lus", box.asksUnread) }.buttonStyle(.press).accessibilityAddTraits(box.asksUnread ? .isSelected : [])
            Menu {
                Picker("Ranger par", selection: Binding { box.contactOrder } set: { box.contactOrder = $0 }) { ForEach(ContactOrder.allCases, id: \.self) { Text($0.title).tag($0) } }
            } label: { pill(box.contactOrder.title, false, symbol: "chevron.up.chevron.down") }.accessibilityLabel("Ranger par \(box.contactOrder.title)")
        }.padding(.horizontal, 16).padding(.vertical, 6)
    }
    private func pill(_ title: String, _ isOn: Bool, symbol: String? = nil) -> some View {
        HStack(spacing: 6) { Text(title).font(.pli(15, 600)); if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) } }
            .foregroundStyle(isOn ? Theme.onPrimary : Theme.foreground).padding(.horizontal, 15).frame(minHeight: 36).background(isOn ? Theme.primary : Theme.accent, in: .capsule).frame(minHeight: 44).contentShape(.rect)
    }

    private func row(_ contact: Contact) -> some View {
        let waits = contact.unread > 0, words = isSearching ? Excerpt.words(box.contactText) : []
        return HStack(spacing: 14) {
            Avatar(kind: .person, people: [contact.address], size: 46)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(marked(contact.name, words)).font(.pli(17, waits ? 700 : 600)); Spacer(minLength: 4)
                    Text(box.contactOrder == .mails ? plural(contact.mails, "e-mail") : Dates.list(contact.last)).font(.pli(14)).monospacedDigit().foregroundStyle(Theme.muted).layoutPriority(1)
                }
                HStack(spacing: 8) { Text(marked(contact.address.email, words)).font(.pli(15)).foregroundStyle(Theme.muted).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading); if waits { UnreadBadge(count: contact.unread) } }
            }.lineLimit(1)
        }.padding(.horizontal, 16).padding(.vertical, 10).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var more: some View {
        let hidden = box.hiddenContacts, next = min(hidden, Mailbox.pageOfContacts)
        if hidden > 0 { Button(hidden == 1 ? "Afficher le dernier" : hidden <= next ? "Afficher les \(next) derniers" : "Afficher \(next) de plus") { box.showMoreContacts() }.buttonStyle(.pli()).frame(maxWidth: .infinity).padding(.vertical, 18) }
        else if !isSearching, !box.asksUnread, !box.scan.isOver, !box.isOffline {
            if box.scan.isReading { ProgressView().frame(maxWidth: .infinity).frame(height: 60) }
            else { Button(box.scan.hasFailed ? "Réessayer" : "Chercher d’autres contacts") { Task { await box.readContacts(asked: true) } }.buttonStyle(.pli()).frame(maxWidth: .infinity).padding(.vertical, 18) }
        }
    }
    @ViewBuilder private var empty: some View {
        let reads = box.asksUnread ? box.unreadScan.isReading : isSearching ? box.scan.isSeeking : box.directoryStatus == .loading || box.scan.isReading
        Group {
            if reads { ProgressView().frame(maxWidth: .infinity) }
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
        Button("Copier l’adresse", systemImage: "doc.on.doc") { UIPasteboard.general.string = contact.address.email; box.say("Adresse copiée") }
        Divider()
        if contact.unread > 0 { Button("Tout marquer comme lu", systemImage: "envelope.open") { Task { await box.markAllRead(contact) } } }
        else { Button("Marquer comme non lu", systemImage: "envelope.badge") { Task { await box.markUnread(contact) } } }
        Button("Archiver tous nos échanges", systemImage: "archivebox") { Task { await box.archiveAll(contact) } }
        Button("Tout mettre à la corbeille…", systemImage: "trash", role: .destructive) { app.askTrash(contact) }
    }
}
