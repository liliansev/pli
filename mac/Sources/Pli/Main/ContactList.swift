import PliKit
import SwiftUI

/// Le carnet : on choisit une personne, tous nos échanges s'ouvrent à côté.
struct ContactList: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var focused: FocusState<Bool>.Binding
    @State private var hovered: String?

    var body: some View {
        if box.listedContacts.isEmpty { empty.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped() } else { list }
    }

    private var isSearching: Bool { !box.contactText.trimmingCharacters(in: .whitespaces).isEmpty }

    @ViewBuilder private var empty: some View {
        if isSearching {
            if box.scan.isSeeking { ProgressView().controlSize(.small).accessibilityLabel("Recherche dans Gmail") }
            else {
                EmptyState(title: "Aucun contact à ce nom", text: "Essaie son adresse, ou cherche ces mots dans tes messages.", plain: true) {
                    Button("Chercher dans les messages") { box.searchText = box.contactText }.buttonStyle(.pli).padding(.top, 12)
                }
            }
        } else if box.directoryStatus == .loading || box.scan.isReading { ProgressView().controlSize(.small).accessibilityLabel("Lecture des contacts") }
        else if box.isOffline { EmptyState(title: "Pas encore de contacts", text: "Ils arriveront au retour du réseau.") }
        else if box.scan.hasFailed {
            EmptyState(title: "Pas encore de contacts", text: "Gmail n’a pas répondu.") { Button("Réessayer") { Task { await box.readContacts(asked: true) } }.buttonStyle(.pli).padding(.top, 12) }
        }
        else { EmptyState(title: "Pas encore de contacts", text: "Les personnes à qui tu écris, et celles qui t’écrivent, se rangeront ici.") }
    }

    private var list: some View {
        ScrollViewReader { scroller in
            List(selection: Binding { box.openKey } set: { if let id = $0 { box.open(id) } }) {
                if box.contactOrder == .name {
                    ForEach(Contacts.groups(box.listedContacts)) { group in
                        // Pas une section : son titre flottant poserait la barre grise du système sur la liste.
                        Text(group.letter).font(.pli(12, 700)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 10).frame(height: 26, alignment: .bottom)
                            .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden).selectionDisabled().accessibilityAddTraits(.isHeader)
                        ForEach(group.contacts, content: row)
                    }
                } else { ForEach(box.listedContacts, content: row) }
                more.listRowSeparator(.hidden).selectionDisabled()
            }
            .listStyle(.inset).scrollContentBackground(.hidden).focused(focused)
            .contextMenu(forSelectionType: String.self) { keys in
                if let contact = box.listedContacts.first(where: { keys.contains($0.id) }) { EntryList(groups: entries(contact)) }
            } primaryAction: { _ in app.focusReply += 1 }
            .modifier(DiscussionKeys(box: box))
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
            .id(box.contactOrder)
        }
    }

    private func row(_ contact: Contact) -> some View {
        let selected = box.selection.contains(contact.id)
        return ContactRow(contact: contact, selected: selected, words: isSearching ? Excerpt.words(box.contactText) : [], hovered: $hovered).tag(contact.id)
            .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden)
            .listRowBackground(RowHighlight(selected: selected, key: contact.id, hovered: $hovered))
    }

    private func entries(_ contact: Contact) -> [[Entry]] {
        [[Entry("Nouveau message à \(contact.name)", "square.and.pencil") { app.compose(to: [contact.address]) }], [Entry("Copier l’adresse", "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(contact.address.email, forType: .string)
            box.say("Adresse copiée")
        }]]
    }

    /// Le carnet se remplit en remontant mes envois : on dit où il en est.
    @ViewBuilder private var more: some View {
        Group {
            if isSearching {
                if box.scan.isSeeking { ProgressView().controlSize(.small).accessibilityLabel("Recherche dans Gmail") }
            } else if box.scan.isReading {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Lecture de tes envois plus anciens…").foregroundStyle(Theme.muted) }
            } else if !box.scan.isOver, !box.isOffline {
                Button(box.scan.hasFailed ? "Réessayer" : "Chercher d’autres contacts") { Task { await box.readContacts(asked: true) } }.buttonStyle(.pliQuiet)
                    .help("Pli lit tes envois plus anciens dans Gmail pour y trouver d’autres personnes.")
            } else { Text(plural(box.directory.count, "contact")).monospacedDigit().foregroundStyle(Theme.muted) }
        }.font(.pli(12)).frame(maxWidth: .infinity).frame(height: 50)
    }
}

private struct ContactRow: View {
    var contact: Contact
    var selected: Bool
    var words: [String]
    @Binding var hovered: String?
    private var look: Look { .shared }

    var body: some View {
        let scale = look.scale
        let name = Text(marked(contact.name, words)).font(.pli((look.density == .comfort ? 14 : 13) * scale, look.density == .zen ? 500 : 600)).foregroundStyle(Theme.foreground)
        let email = Text(marked(contact.address.email, words)).font(.pli((look.density == .comfort ? 12.5 : 12) * scale)).foregroundStyle(Theme.muted)
        let date = Text(Dates.list(contact.last)).font(.pli(11.5 * scale)).monospacedDigit().foregroundStyle(Theme.muted)
        Group {
            if look.density == .zen {
                HStack(spacing: 9) { name.layoutPriority(1); email.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading); date.fixedSize() }.padding(.leading, 8)
            } else {
                HStack(spacing: look.density == .comfort ? 12 : 9) {
                    Avatar(kind: .person, people: [contact.address], size: size.avatar * scale)
                    VStack(alignment: .leading, spacing: look.density == .comfort ? 2 : 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) { name; Spacer(minLength: 4); date.layoutPriority(1) }
                        email.truncationMode(.middle)
                    }
                }
            }
        }
        .lineLimit(1).padding(.horizontal, 10).frame(height: size.row * scale)
        .background(NoSystemSelection()).contentShape(.rect)
        .onHover { inside in if inside { hovered = contact.id } else if hovered == contact.id { hovered = nil } }
        .onDisappear { if hovered == contact.id { hovered = nil } }
        .help("\(contact.name)\n\(plural(contact.topics, "sujet")), le dernier \(Dates.full(contact.last))")
        .accessibilityElement(children: .ignore).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(contact.name).accessibilityValue("\(contact.address.email), dernier échange \(Dates.list(contact.last))")
    }

    /// Deux lignes au lieu de trois : plus serré que la liste des discussions.
    private var size: (row: Double, avatar: Double) {
        switch look.density {
        case .comfort: (60, 38)
        case .compact: (46, 30)
        case .zen: (32, 0)
        }
    }
}

/// L'ordre du carnet, à la place des filtres.
struct ContactOrderBar: View {
    var box: Mailbox
    var body: some View {
        HStack(spacing: 4) {
            ForEach(ContactOrder.allCases, id: \.self) { order in Pill(order.title, on: box.contactOrder == order) { box.contactOrder = order } }
            Spacer(minLength: 0)
        }.frame(height: 24).accessibilityElement(children: .contain).accessibilityLabel("Ranger les contacts")
    }
}
