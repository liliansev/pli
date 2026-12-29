import PliKit
import SwiftUI

/// Le Dashboard : à qui je dois un mot, qui ne m'a pas répondu, ce que j'ai à faire.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    var box: Mailbox
    @State private var all: Set<String> = []
    /// Le premier contenu se pose d'un coup ; ensuite, une ligne qui part ou arrive se voit bouger.
    @State private var moves = false
    private static let few = 4

    var body: some View {
        // Une relance arrivée est déjà comptée parmi ceux qui n'ont pas répondu.
        let home = box.home, todos = box.urgentTodos, count = box.openTodos.count { todo in !home.chases.contains { $0.todo?.id == todo.id } }
        FloatingList {
            // Tout contre le titre : les deux se lisent ensemble.
            Section { Text(summary(home)).font(.pli(13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 14).plainRow() }
            people("À répondre", home.answers)
            people("À relancer", home.chases)
            if !todos.isEmpty { Section {
                title("À faire", count, more: "Tout voir", count > todos.count) { app.place = .todos }.cardRow()
                ForEach(todos) { todo in
                    TodoRow(box: box, todo: todo) { box.check(todo) }.cardRow(isLast: todo.id == todos.last?.id)
                }
            } }
            if box.preferences.countsWeek {
                Section { FlowChart(box: box).padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 14).cardRow() }
                Section { WeekChart(box: box).padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 14).cardRow() }
            }
        }
        .motion(moves ? .snappy(duration: 0.25) : nil, value: home).motion(moves ? .snappy(duration: 0.25) : nil, value: todos.map(\.id))
        .task(id: home.isReady) { if home.isReady { try? await Task.sleep(for: .milliseconds(400)); moves = true } }
        .refreshable { await box.refresh() }
        .toolbar { if box.isOffline { ToolbarItem(placement: .topBarTrailing) { OfflineMark() } } }
        .onAppear { box.lookHome(true) }.onDisappear { box.lookHome(false) }
    }

    @ViewBuilder private func people(_ name: String, _ items: [Home.Item]) -> some View {
        if !items.isEmpty {
            let isWhole = all.contains(name)
            Section { title(name, items.count, more: isWhole ? "Réduire" : "Tout voir", items.count > Self.few) { all.formSymmetricDifference([name]) }.cardRow()
            let seen = isWhole ? items : Array(items.prefix(Self.few))
            ForEach(seen) { item in
                Button { open(item) } label: { HomeRow(box: box, item: item) }.buttonStyle(.row).cardRow(isLast: item.id == seen.last?.id)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) { Button(item.todo == nil ? "C’est bon" : "C’est fait", systemImage: "checkmark") { box.settle(item) }.tint(Theme.swipe) }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) { Button(item.todo == nil ? "À faire" : "Autre jour", systemImage: item.todo == nil ? "checklist" : "calendar") { plan(item) }.tint(Theme.swipe) }
                    .contextMenu {
                        Button(item.todo == nil ? "À faire…" : "Autre jour…", systemImage: item.todo == nil ? "checklist" : "calendar") { plan(item) }
                        Button(item.todo == nil ? "C’est bon, retirer d’ici" : "C’est fait, ne plus attendre", systemImage: "checkmark") { box.settle(item) }
                        let waits = item.threads.contains(where: \.isUnread)
                        Button(waits ? "Marquer comme lu" : "Marquer comme non lu", systemImage: waits ? "envelope.open" : "envelope.badge") { box.toggleRead(item) }
                        if box.isInInbox(item) { Button("Archiver", systemImage: "archivebox") { box.dismiss(item, .archive) } }
                    }
            } }
        }
    }
    private func open(_ item: Home.Item) { app.open(item.conversation.key) }
    /// Une relance est déjà une tâche : il n'y a que son jour à changer.
    private func plan(_ item: Home.Item) { if let todo = item.todo { app.decide(todo) } else { app.plan(item.conversation, message: item.message) } }

    private func title(_ text: String, _ count: Int, more: String, _ hasMore: Bool, _ run: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) { Text(text).font(.pli(17, 700)); Text("\(count)").font(.pli(14, 500)).monospacedDigit().foregroundStyle(Theme.muted) }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if hasMore { Button(more, action: run).buttonStyle(.word).font(.pli(14, 600)).foregroundStyle(Theme.primary).accessibilityLabel("\(more), \(text)") }
        }.frame(minHeight: 44).padding(.horizontal, 14).padding(.top, 4)
    }

    /// Relu en revenant dans Pli : ouvert le matin, il ne dit plus « Bonjour » le soir.
    private var hello: String {
        _ = phase
        let hour = Calendar.current.component(.hour, from: Date())
        return ((5..<18).contains(hour) ? "Bonjour" : "Bonsoir") + (box.me.name.split(separator: " ").first.map { " \($0)" } ?? "")
    }
    private func summary(_ home: Home) -> String {
        let isCut = !home.isReady && (home.isCut || box.isOffline)
        if home.isEmpty, box.openTodos.isEmpty {
            if isCut { return "Gmail ne répond pas. Je regarderai ce qui t’attend dès son retour." }
            return home.isReady ? "Rien ne t’attend pour l’instant." : "Je regarde ce qui t’attend."
        }
        // Une liste incomplète le dit : « À répondre » manquerait sans raison.
        let day = Dates.today(box.now)
        return "\(hello). \(day)" + (isCut && !box.isOffline ? "\nGmail ne répond pas : la suite arrivera à son retour." : "")
    }
}

private struct HomeRow: View {
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    var item: Home.Item

    var body: some View {
        let conversation = item.conversation, isChase = box.mine.wrote(item.message)
        HStack(alignment: .top, spacing: 12) {
            Avatar(kind: conversation.kind, people: conversation.people, isService: conversation.isService, size: 40, ring: Theme.raised).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                RowHead { Text(conversation.title).font(.pli(15, 650)) } detail: {
                    Text(isChase ? "il y a \(Dates.span(item.message.date, now: box.now))" : Dates.list(item.message.date, now: box.now)).font(.pli(12)).monospacedDigit().foregroundStyle(Theme.muted)
                }
                Text(conversation.kind == .group && !isChase ? "\(firstName(item.message.from)) : \(item.text)" : item.text).font(.pli(14)).foregroundStyle(Theme.foreground.opacity(0.86)).lineLimit(size.isAccessibilitySize ? 3 : 2).multilineTextAlignment(.leading)
            }
        }.padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
