import PliKit
import SwiftUI

/// Le carnet : on choisit une personne, tous nos échanges s'ouvrent à côté.
struct ContactList: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var focused: FocusState<Bool>.Binding

    var body: some View {
        if box.listedContacts.isEmpty { empty.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped() } else { list }
    }

    private var isSearching: Bool { !box.contactText.trimmingCharacters(in: .whitespaces).isEmpty }
    /// Le carnet attend 450 ms après la frappe avant d’interroger Gmail.
    private var searchProgress: some View {
        ReadingProgress(delay: isSearching ? .milliseconds(750) : .milliseconds(260))
            .id(box.contactText)
    }

    /// L'ordre ou le filtre change : la liste repart du haut.
    private struct Page: Hashable { var order: ContactOrder; var unread: Bool }

    @ViewBuilder private var empty: some View {
        if box.asksUnread, !box.directory.isEmpty {
            if box.unreadScan.isReading || isSearching && box.scan.isSeeking { searchProgress.accessibilityLabel("Recherche des non lus dans Gmail") }
            else if isSearching {
                EmptyState(title: "Aucun non lu à ce nom", text: "Le filtre « Non lus » est actif.", plain: true) { Button("Chercher dans tous les contacts") { box.askUnread(false) }.buttonStyle(.pli).padding(.top, 12) }
            } else if box.isOffline { EmptyState(title: "Aucun non lu sur ce Mac", text: "Pli vérifiera dans Gmail au retour du réseau.") }
            else if box.unreadScan.hasFailed {
                EmptyState(title: "Aucun non lu sur ce Mac", text: "Gmail n’a pas répondu : il en reste peut-être.") { Button("Réessayer") { box.checkUnread() }.buttonStyle(.pli).padding(.top, 12) }
            } else { EmptyState(title: "Tout est lu", text: "Aucun e-mail de tes contacts n’attend d’être lu.") { Button("Voir tous les contacts") { box.askUnread(false) }.buttonStyle(.pli).padding(.top, 12) } }
        } else if isSearching {
            if box.scan.isSeeking { searchProgress.accessibilityLabel("Recherche dans Gmail") }
            else {
                EmptyState(title: "Aucun contact à ce nom", text: "Essaie son adresse, ou cherche ces mots dans tes messages.", plain: true) {
                    Button("Chercher dans les messages") { box.searchText = box.contactText }.buttonStyle(.pli).padding(.top, 12)
                }
            }
        } else if box.directoryStatus == .loading || box.scan.isReading { ReadingProgress().accessibilityLabel("Lecture des contacts") }
        else if box.isOffline { EmptyState(title: "Pas encore de contacts", text: "Ils arriveront au retour du réseau.") }
        else if box.scan.hasFailed {
            EmptyState(title: "Pas encore de contacts", text: "Gmail n’a pas répondu.") { Button("Réessayer") { Task { await box.readContacts(asked: true) } }.buttonStyle(.pli).padding(.top, 12) }
        }
        else { EmptyState(title: "Pas encore de contacts", text: "Les personnes à qui tu écris, et celles qui t’écrivent, se rangeront ici.") }
    }

    private var list: some View {
        let contacts = box.shownContacts
        return ScrollViewReader { scroller in
            List(selection: Binding { box.openKey } set: { if let id = $0 { box.open(id) } }) {
                // Là où on veut faire place nette. Une fois fait, le bouton s'en va.
                if box.asksUnread, box.hasUnreadArchives, !isSearching {
                    Button("Marquer les archivés comme lus") { app.askReadArchives() }.buttonStyle(.pli).font(.pli(12)).frame(maxWidth: .infinity).padding(.top, 2).padding(.bottom, 10)
                        .tip("Tes e-mails archivés sans avoir été lus, dans toute ta boîte")
                        .listRowSeparator(.hidden).selectionDisabled()
                }
                if box.contactOrder.isAlphabetical {
                    ForEach(Contacts.groups(contacts, box.contactOrder)) { group in
                        // Pas une section : son titre flottant poserait la barre grise du système sur la liste.
                        Text(group.letter).font(.pli(12, 700)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 10).frame(height: 26, alignment: .bottom)
                            .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden).selectionDisabled().accessibilityAddTraits(.isHeader)
                        ForEach(group.contacts, content: row)
                    }
                } else { ForEach(contacts, content: row) }
                more.listRowSeparator(.hidden).selectionDisabled()
            }
            .listStyle(.inset).scrollContentBackground(.hidden).focused(focused)
            .contextMenu(forSelectionType: String.self) { keys in
                if let contact = box.listedContacts.first(where: { keys.contains($0.id) }) { EntryList(groups: app.entries(contact)) }
            } primaryAction: { _ in app.focusReply += 1 }
            .modifier(DiscussionKeys(box: box))
            // Au bout de la page, la flèche du bas amène la suite.
            .onKeyPress(.downArrow) {
                guard box.hiddenContacts > 0, let key = box.openKey, key == contacts.last?.id else { return .ignored }
                box.step(1)
                return .handled
            }
            // Comme la liste des discussions : le clavier suit dès l'ouverture.
            .task {
                await Task.yield()
                if !Task.isCancelled, !app.searchWhenVisible, !app.isCovered, !(NSApp.keyWindow?.firstResponder is NSText) { focused.wrappedValue = true }
            }
            .task(id: box.openKey) {
                guard let key = box.openKey else { return }
                // Laisser le tableau finir de changer sa sélection avant de le faire défiler.
                await Task.yield()
                if !Task.isCancelled, box.openKey == key { scroller.scrollTo(key) }
            }
            .id(Page(order: box.contactOrder, unread: box.asksUnread))
        }
    }

    private func row(_ contact: Contact) -> some View {
        let selected = box.selection.contains(contact.id)
        return ContactRow(contact: contact, order: box.contactOrder, selected: selected, words: isSearching ? Excerpt.words(box.contactText) : []).tag(contact.id)
            .accessibilityAction { box.open(contact.id) }
            .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden)
            .listRowBackground(RowHighlight(selected: selected))
    }

    /// La suite vient quand on la demande. Le carnet, lui, se remplit en remontant mes envois : on dit où il en est.
    @ViewBuilder private var more: some View {
        let hidden = box.hiddenContacts, next = min(hidden, Mailbox.pageOfContacts), all = box.listedContacts.count
        if hidden > 0 {
            VStack(spacing: 6) {
                Button(hidden == 1 ? "Afficher le dernier" : hidden <= next ? "Afficher les \(next) derniers" : "Afficher \(next) de plus") { box.showMoreContacts() }.buttonStyle(.pli)
                HStack(spacing: 6) {
                    Text("\(all - hidden) sur \(all.formatted(.number.locale(Locale(identifier: "fr_FR"))))").monospacedDigit().foregroundStyle(Theme.muted)
                    if isSearching, box.scan.isSeeking { ProgressView().controlSize(.mini).accessibilityLabel("Recherche dans Gmail") }
                }
            }.font(.pli(12)).frame(maxWidth: .infinity).padding(.top, 12).padding(.bottom, 14)
        } else { end }
    }
    private var end: some View {
        Group {
            if isSearching {
                if box.scan.isSeeking { ProgressView().controlSize(.small).accessibilityLabel("Recherche dans Gmail") }
            } else if box.asksUnread {
                if box.unreadScan.isReading { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Recherche d’autres non lus dans Gmail…").foregroundStyle(Theme.muted) } }
                else if box.isOffline { Text("Hors connexion : les non lus que ce Mac connaît").foregroundStyle(Theme.muted) }
                else if box.unreadScan.hasFailed { Button("Gmail n’a pas répondu. Réessayer") { box.checkUnread() }.buttonStyle(.pliQuiet) }
                else { Text(plural(box.unreadContacts, "contact") + " avec un non lu").monospacedDigit().foregroundStyle(Theme.muted) }
            } else if box.scan.isReading {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Lecture de tes envois plus anciens…").foregroundStyle(Theme.muted) }
            } else if !box.scan.isOver, !box.isOffline {
                Button(box.scan.hasFailed ? "Réessayer" : "Chercher d’autres contacts") { Task { await box.readContacts(asked: true) } }.buttonStyle(.pliQuiet)
                    .tip("Pli lit tes envois plus anciens dans Gmail pour y trouver d’autres personnes.")
            } else { Text(plural(box.directory.count, "contact")).monospacedDigit().foregroundStyle(Theme.muted) }
        }.font(.pli(12)).frame(maxWidth: .infinity).frame(height: 50)
    }
}

private struct ContactRow: View {
    @Environment(AppModel.self) private var app
    var contact: Contact
    var order: ContactOrder
    var selected: Bool
    var words: [String]
    private var look: Look { .shared }

    var body: some View {
        let scale = look.scale
        let zen = look.density == .zen, waits = contact.unread > 0
        // Rien n'est gras tant que rien n'attend : le poids du nom dit la même chose que dans Inbox.
        let name = Text(marked(contact.name, words)).font(.pli((look.density == .comfort ? 14 : 13) * scale, waits ? 700 : zen ? 500 : 560)).hoverInk(app.pointer.row == .contact(contact.id))
        let email = Text(marked(contact.address.email, words)).font(.pli((look.density == .comfort ? 12.5 : 12) * scale)).foregroundStyle(Theme.muted)
        // À droite, ce qui range la liste : le nombre d'e-mails, ou la date du dernier.
        let date = Text(order == .mails ? count ?? "" : Dates.list(contact.last)).font(.pli(11.5 * scale)).monospacedDigit().foregroundStyle(Theme.muted)
        Group {
            if zen {
                HStack(spacing: 9) { name.layoutPriority(1); email.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading); date.fixedSize() }
                    .overlay(alignment: .leading) { if waits { UnreadDot() } }.padding(.leading, 8)
            } else {
                HStack(spacing: look.density == .comfort ? 12 : 9) {
                    Avatar(kind: .person, people: [contact.address], size: size.avatar * scale)
                    VStack(alignment: .leading, spacing: look.density == .comfort ? 2 : 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) { name; Spacer(minLength: 4); date.layoutPriority(1) }
                        HStack(spacing: 6) { email.truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading); if waits { UnreadBadge(count: contact.unread) } }.frame(height: (look.density == .comfort ? 18 : 17) * scale)
                    }
                }
            }
        }
        .lineLimit(1).padding(.horizontal, 10).frame(height: size.row * scale)
        .background(NoSystemSelection()).contentShape(.rect)
        .lights(.contact(contact.id))
        .tip("\(contact.name)\n\([plural(contact.topics, "sujet"), count, unread].compactMap { $0 }.joined(separator: ", ")), le dernier \(Dates.full(contact.last))")
        .accessibilityElement(children: .ignore).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel([contact.name, unread].compactMap { $0 }.joined(separator: ", ")).accessibilityValue("\(contact.address.email), \(order == .mails ? count.map { "\($0), " } ?? "" : "")dernier échange \(Dates.list(contact.last))")
    }
    private var count: String? { contact.mails > 0 ? plural(contact.mails, "e-mail") : nil }
    private var unread: String? { contact.unread > 0 ? plural(contact.unread, "non lu", "non lus") : nil }

    /// Deux lignes au lieu de trois : plus serré que la liste des discussions.
    private var size: (row: Double, avatar: Double) {
        switch look.density {
        case .comfort: (60, 38)
        case .compact: (46, 30)
        case .zen: (32, 0)
        }
    }
}

/// Le filtre du carnet, puis son ordre.
struct ContactOrderBar: View {
    var box: Mailbox
    var body: some View {
        PillStrip {
            HStack(spacing: 4) {
                Pill("Non lus", on: box.asksUnread) { box.askUnread(!box.asksUnread) }.tip(box.asksUnread ? "Revoir tous les contacts" : "Seulement les contacts dont un e-mail attend d’être lu")
                // À gauche ce qu'on voit, à droite dans quel ordre.
                Capsule().fill(Theme.border).frame(width: 1, height: 14).padding(.horizontal, 1).accessibilityHidden(true)
                ForEach(ContactOrder.allCases, id: \.self) { order in Pill(order.title, on: box.contactOrder == order) { box.contactOrder = order }.tip(tip(order)) }
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Filtrer et ranger les contacts")
    }
    private func tip(_ order: ContactOrder) -> String {
        switch order {
        case .recent: "Le dernier échange d’abord"
        case .name: "Par nom, de A à Z"
        case .email: "Par adresse, de A à Z"
        case .mails: "Les personnes avec qui tu échanges le plus d’abord"
        }
    }
}
