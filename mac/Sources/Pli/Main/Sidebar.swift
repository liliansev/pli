import PliKit
import SwiftUI

private extension Folder {
    var symbol: String {
        switch self {
        case .inbox: "bubble.left.and.bubble.right"
        case .starred: "star"
        case .sent: "paperplane"
        case .draft: "doc.text"
        case .archive: "archivebox"
        case .spam: "exclamationmark.shield"
        case .trash: "trash"
        }
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    private var side: Theme.Side { .of(scheme) }

    var body: some View {
        let own = box.labels.filter(\.isUser)
        List(selection: Binding { box.isSearching ? nil : box.splits && box.shelf == .news ? Self.news : box.view } set: { view in
            if view == Self.news { box.setView(Folder.inbox.rawValue, .news) } else if let view { box.setView(view) }
        }) {
            ForEach(Folder.allCases, id: \.rawValue) { folder in
                if folder == .inbox, box.preferences.splitsInbox {
                    row(folder.rawValue, Shelf.people.title, count: box.unread(folder.rawValue), loud: true) { Image(systemName: folder.symbol).font(.system(size: 13)) }
                    row(Self.news, Shelf.news.title, count: box.unread(folder.rawValue, .news), more: box.waitsForMore, loud: false) { Image(systemName: "bell").font(.system(size: 13)) }
                } else {
                    row(folder.rawValue, folder.title, count: folder == .draft ? box.draftCount : folder == .trash || folder == .sent ? 0 : box.unread(folder.rawValue), loud: folder == .inbox) {
                        Image(systemName: folder.symbol).font(.system(size: 13))
                    }
                }
            }
            Section {
                ForEach(box.views) { view in
                    let count = box.viewCounts[view.id]
                    row(view.id, view.name, count: count?.count ?? 0, more: count?.more ?? false, loud: false) { Image(systemName: view.symbol).font(.system(size: 13)) }.help("\(view.name) : \(view.criteria.parts(box.labels).map(\.text).joined(separator: ", "))")
                }.onMove { box.moveViews($0, $1) }
                if box.views.isEmpty {
                    Button { app.newView() } label: {
                        HStack(spacing: 9) { Image(systemName: "plus").font(.system(size: 12)).frame(width: 18); Text("Créer une vue").font(.pli(13, 500)); Spacer(minLength: 0) }
                            .foregroundStyle(side.text.opacity(0.8)).frame(height: Look.shared.density.side).contentShape(.rect)
                    }.buttonStyle(.plain)
                }
            } header: { heading("Vues", "Nouvelle vue") { app.newView() } }
            Section {
                ForEach(own) { label in
                    let place = label.place(in: own)
                    row(label.id, place.title, count: label.unread, loud: false) { LabelDot(label: label) }
                        .padding(.leading, CGFloat(min(place.depth, 3)) * 14).help(label.name)
                }
            } header: { heading("Libellés", "Gérer les libellés") { app.settings(.labels) } }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first, ids.count == 1 { EntryList(groups: entries(id)) }
        }
        .listStyle(.sidebar).scrollContentBackground(.hidden).scrollIndicators(.never)
        .safeAreaInset(edge: .top, spacing: 0) { write }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .environment(\.colorScheme, .dark)
        .background { side.background.ignoresSafeArea() }
    }

    private func heading(_ title: String, _ help: String, _ add: @escaping () -> Void) -> some View {
        HStack {
            Text(title).font(.pli(11.5, 600)).foregroundStyle(side.text.opacity(0.75))
            Spacer()
            Button(action: add) { Image(systemName: "plus").frame(width: 20, height: 18).contentShape(.rect) }.buttonStyle(.plain).foregroundStyle(side.text.opacity(0.75)).help(help).accessibilityLabel(help)
        }.padding(.trailing, 4)
    }
    private func entries(_ id: String) -> [[Entry]] {
        if let view = box.views.first(where: { $0.id == id }) {
            return [[Entry("Modifier la vue…", "slider.horizontal.3") { app.edit(view) }], [Entry("Supprimer la vue", "trash", destructive: true) { box.remove(view) }]]
        }
        guard let label = box.labels.first(where: { $0.id == id && $0.isUser }) else { return [] }
        return [[Entry("Créer une vue…", "plus") { app.newView(SavedView(scope: label.id)) }, Entry("Gérer les libellés…", "tag") { app.settings(.labels) }]]
    }

    private static let news = "INBOX/NEWS"

    private func row(_ id: String, _ title: String, count: Int, more: Bool = false, loud: Bool, @ViewBuilder icon: () -> some View) -> some View {
        let active = !box.isSearching && id == (box.splits && box.shelf == .news ? Self.news : box.view)
        return HStack(spacing: 9) {
            icon().frame(width: 18)
            Text(title).font(.pli(13, active ? 600 : 500)).lineLimit(1)
            Spacer(minLength: 4)
            if count > 0 { Text("\(count)\(more ? "+" : "")").font(.pli(11.5, loud ? 700 : 500)).monospacedDigit().foregroundStyle(loud ? Theme.signal : side.text.opacity(0.8)) }
        }
        .foregroundStyle(active ? .white : side.text).frame(height: Look.shared.density.side).background(NoSystemSelection()).tag(id)
        .listRowBackground(RoundedRectangle(cornerRadius: 8).fill(active ? side.accent : .clear).padding(.horizontal, 10))
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue(count > 0 ? (id == "DRAFT" ? plural(count, "brouillon") : (more ? "au moins " : "") + plural(count, "non lu", "non lus")) : "")
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
    }

    private var write: some View {
        Button { app.compose() } label: {
            Label("Écrire", systemImage: "square.and.pencil").font(.pli(13.5, 700)).frame(maxWidth: .infinity).frame(height: 34)
                .foregroundStyle(Theme.onSignal).background(Theme.signal, in: .rect(cornerRadius: 10)).contentShape(.rect)
        }
        .buttonStyle(.plain).help("Nouveau message (⌘N)").padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 8).background { side.background.ignoresSafeArea() }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if box.me.demo {
                Button { Task { await app.session.signOut() } } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Boîte de démonstration").font(.pli(12, 600)).foregroundStyle(.white)
                        Text("Quitter la démo").font(.pli(11.5)).foregroundStyle(side.text)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(side.accent.opacity(0.7), in: .rect(cornerRadius: 10)).contentShape(.rect)
                }.buttonStyle(.plain)
            }
            HStack(spacing: 9) {
                Avatar(kind: .person, people: [Address(name: box.me.name, email: box.me.email)], size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text(box.me.name.isEmpty ? box.me.email : box.me.name).font(.pli(12.5, 600)).foregroundStyle(.white).lineLimit(1)
                    if !box.me.name.isEmpty { Text(box.me.email).font(.pli(11)).foregroundStyle(side.text.opacity(0.85)).lineLimit(1).truncationMode(.middle) }
                }
                Spacer(minLength: 0)
                Button { app.settings(.general) } label: { Image(systemName: "gearshape").font(.system(size: 14)).frame(width: 26, height: 26).contentShape(.rect) }
                    .buttonStyle(.plain).foregroundStyle(side.text).help("Réglages (⌘,)").accessibilityLabel("Réglages")
            }
        }.padding(.horizontal, 12).padding(.vertical, 10).background { side.background.ignoresSafeArea() }
    }
}
