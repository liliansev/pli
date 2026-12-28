import PliKit
import SwiftUI

/// L'accueil : à qui je dois un mot, qui ne m'a pas répondu, ce que j'ai à faire.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @State private var all: Set<String> = []
    /// Le premier contenu se pose d'un coup ; ensuite, une ligne qui part ou arrive se voit bouger.
    @State private var moves = false
    private static let few = 4

    var body: some View {
        let home = box.home, todos = box.urgentTodos
        List {
            Text(summary(home)).font(.pli(17)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16).padding(.bottom, 6).plainRow()
            people("À répondre", home.answers)
            people("À relancer", home.chases)
            if !todos.isEmpty {
                title("À faire", box.dueTodos.count + box.laterTodos.count, more: "Tout voir", box.openTodos.count > todos.count) { app.place = .todos }.plainRow()
                ForEach(todos) { todo in
                    HStack(alignment: .top, spacing: 4) {
                        TodoCheck(todo: todo) { box.check(todo) }
                        Button { app.show(todo) } label: {
                            VStack(alignment: .leading, spacing: 3) { Text(todo.title).font(.pli(17, 550)).lineLimit(2); todoDetail(box, todo)?.font(.pli(15)).foregroundStyle(Theme.muted).lineLimit(1) }
                                .multilineTextAlignment(.leading).padding(.top, 10).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }.buttonStyle(.press)
                    }.padding(.leading, 7).padding(.trailing, 16).plainRow()
                }
            }
            if box.preferences.countsWeek {
                FlowChart(box: box).padding(.horizontal, 16).padding(.top, 26).plainRow()
                WeekChart(box: box).padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 20).plainRow()
            }
        }
        .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).scrollContentBackground(.hidden).background(Theme.background)
        .animation(moves ? .snappy(duration: 0.25) : nil, value: home).animation(moves ? .snappy(duration: 0.25) : nil, value: todos.map(\.id))
        .task(id: home.isReady) { if home.isReady { try? await Task.sleep(for: .milliseconds(400)); moves = true } }
        .refreshable { await box.refresh() }
        .safeAreaInset(edge: .bottom, spacing: 0) { FloatingActions(box: box) }
        .navigationTitle(hello)
        .toolbar {
            if box.isOffline { ToolbarItem(placement: .topBarTrailing) { OfflineMark() } }
            ToolbarItem(placement: .topBarTrailing) { Button("Réglages", systemImage: "gearshape") { app.showsSettings = true } }
        }
        .onAppear { box.lookHome(true) }.onDisappear { box.lookHome(false) }
    }

    @ViewBuilder private func people(_ name: String, _ items: [Home.Item]) -> some View {
        if !items.isEmpty {
            let isWhole = all.contains(name)
            title(name, items.count, more: isWhole ? "Réduire" : "Tout voir", items.count > Self.few) { all.formSymmetricDifference([name]) }.plainRow()
            ForEach(isWhole ? items : Array(items.prefix(Self.few))) { item in
                Button { open(item) } label: { HomeRow(box: box, item: item) }.buttonStyle(.row).plainRow()
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) { Button("C’est bon", systemImage: "checkmark") { box.settle(item) }.tint(Theme.primary) }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) { Button("À faire", systemImage: "checklist") { app.plan(item.conversation, message: item.message) }.tint(Theme.primary) }
                    .contextMenu {
                        Button("À faire…", systemImage: "checklist") { app.plan(item.conversation, message: item.message) }
                        Button("C’est bon, retirer d’ici", systemImage: "checkmark") { box.settle(item) }
                        let waits = item.threads.contains(where: \.isUnread)
                        Button(waits ? "Marquer comme lu" : "Marquer comme non lu", systemImage: waits ? "envelope.open" : "envelope.badge") { box.toggleRead(item) }
                        if box.isInInbox(item) { Button("Archiver", systemImage: "archivebox") { box.dismiss(item, .archive) } }
                    }
            }
        }
    }
    private func open(_ item: Home.Item) { app.open(item.conversation.key) }

    private func title(_ text: String, _ count: Int, more: String, _ hasMore: Bool, _ run: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(text).font(.pli(20, 700)).accessibilityAddTraits(.isHeader)
            Text("\(count)").font(.pli(17, 500)).monospacedDigit().foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            if hasMore { Button(more, action: run).buttonStyle(.word).font(.pli(16, 600)).foregroundStyle(Theme.primary) }
        }.frame(minHeight: 44).padding(.horizontal, 16).padding(.top, 14)
    }

    private var hello: String {
        let hour = Calendar.current.component(.hour, from: Date())
        return ((5..<18).contains(hour) ? "Bonjour" : "Bonsoir") + (box.me.name.split(separator: " ").first.map { " \($0)" } ?? "")
    }
    private func summary(_ home: Home) -> String {
        if home.isEmpty, box.openTodos.isEmpty {
            if !home.isReady, home.isCut || box.isOffline { return "Gmail ne répond pas. Je regarderai ce qui t’attend dès son retour." }
            return home.isReady ? "Rien ne t’attend pour l’instant." : "Je regarde ce qui t’attend."
        }
        return Dates.today(box.now)
    }
}

private struct HomeRow: View {
    var box: Mailbox
    var item: Home.Item

    var body: some View {
        let conversation = item.conversation, isChase = box.mine.wrote(item.message)
        HStack(alignment: .top, spacing: 14) {
            Avatar(kind: conversation.kind, people: conversation.people, isService: conversation.isService, size: 48).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(conversation.title).font(.pli(17, 650)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(isChase ? "il y a \(Dates.span(item.message.date, now: box.now))" : Dates.list(item.message.date, now: box.now)).font(.pli(14)).monospacedDigit().foregroundStyle(Theme.muted).fixedSize()
                }
                Text(conversation.kind == .group && !isChase ? "\(firstName(item.message.from)) : \(item.text)" : item.text).font(.pli(16)).foregroundStyle(Theme.foreground.opacity(0.86)).lineLimit(2).multilineTextAlignment(.leading)
            }
        }.padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
