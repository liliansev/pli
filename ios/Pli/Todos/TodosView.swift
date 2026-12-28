import PliKit
import SwiftUI

struct TodosView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    @State private var showsDone = false
    @State private var postpones = false

    var body: some View {
        let days = box.todoDays, done = box.doneTodos
        List {
            if days.isEmpty { empty(done).plainRow() }
            ForEach(days) { day in
                head(day).plainRow()
                ForEach(day.todos) { row($0, day, isLast: $0.id == day.todos.last?.id) }
            }
            if !done.isEmpty {
                Button { withAnimation(.snappy(duration: 0.2)) { showsDone.toggle() } } label: {
                    HStack(spacing: 8) { title("Faites", "\(done.count)"); Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.muted).rotationEffect(.degrees(showsDone ? 90 : 0)).padding(.top, 14); Spacer() }.contentShape(.rect)
                }.buttonStyle(.plain).plainRow().accessibilityValue(showsDone ? "Affichées" : "Masquées")
                if showsDone { ForEach(done) { row($0, nil, isLast: $0.id == done.last?.id) } }
            }
        }
        .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).scrollContentBackground(.hidden).background(Theme.background)
        .animation(.snappy(duration: 0.25), value: box.todos)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                NoticeBar(box: box)
                FloatingButton(title: "Nouvelle tâche", symbol: "plus", isMain: true) { app.note() }.frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 16)
            }.padding(.bottom, 10)
        }
        .navigationTitle("À faire")
        .sheet(isPresented: $postpones) {
            DateSheet(box: box, moment: nil, title: "Replanifier", allowsNone: false) { if let date = $0 { box.replan(box.openTodos.filter(box.isLate), date) } }.modifier(Dress())
        }
    }

    @ViewBuilder private func empty(_ done: [Todo]) -> some View {
        let today = box.doneToday
        Group {
            if done.isEmpty { EmptyState(title: "Rien à faire", text: "Écris une tâche ici, ou balaye un e-mail vers la droite pour qu’il en devienne une.") }
            else { EmptyState(title: "Tout est fait", text: today == 0 ? "Tu peux souffler." : today == 1 ? "Une tâche terminée aujourd’hui.\nTu peux souffler." : "\(today) tâches terminées aujourd’hui.\nTu peux souffler.", isDone: true) }
        }.padding(.top, 90)
    }
    /// Côte à côte, ou l'un sous l'autre en très grand texte : un mot ne se coupe pas en deux.
    private func aligned(_ alignment: VerticalAlignment, _ spacing: CGFloat) -> AnyLayout {
        size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
    }
    private func title(_ text: String, _ detail: String) -> some View {
        let layout = aligned(.firstTextBaseline, 8)
        return layout { Text(text).font(.pli(18, 700)); if !detail.isEmpty { Text(detail).font(.pli(16)).monospacedDigit().foregroundStyle(Theme.muted) } }
            .padding(.leading, 16).padding(.top, 20).padding(.bottom, 4).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
    private func head(_ day: TodoDay) -> some View {
        let layout = aligned(.lastTextBaseline, 8)
        return layout {
            title(day.title, day.detail)
            if !size.isAccessibilitySize { Spacer(minLength: 0) }
            // Un retard se rattrape rarement le jour même : tout repart d'un geste.
            if day.when == .late { Button("Replanifier") { postpones = true }.buttonStyle(.word).font(.pli(16, 600)).foregroundStyle(Theme.vivid).padding(.horizontal, 16).padding(.vertical, size.isAccessibilitySize ? 0 : -10) }
        }
    }
    private func row(_ todo: Todo, _ day: TodoDay?, isLast: Bool) -> some View {
        TodoRow(box: box, todo: todo, day: day) { box.check(todo, todo.done == nil) }
        .overlay(alignment: .bottom) { if !isLast { Theme.border.frame(height: 1).padding(.leading, 55).padding(.trailing, 16) } }.plainRow()
        .swipeActions(edge: .leading) { Button(todo.done == nil ? "C’est fait" : "À refaire", systemImage: todo.done == nil ? "checkmark" : "arrow.uturn.backward") { box.check(todo, todo.done == nil) }.tint(Theme.primary) }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Supprimer", systemImage: "trash") { box.remove(todo) }.tint(Theme.destructive)
            if todo.done == nil { Button(todo.isFree ? "Modifier" : "Autre jour", systemImage: todo.isFree ? "pencil" : "calendar") { app.decide(todo) }.tint(Theme.vivid) }
        }
        .contextMenu {
            Button(todo.done == nil ? "C’est fait" : "Remettre à faire", systemImage: todo.done == nil ? "checkmark.circle" : "arrow.uturn.backward") { box.check(todo, todo.done == nil) }
            if todo.done == nil { Button(todo.isFree ? "Modifier…" : "Replanifier…", systemImage: todo.isFree ? "pencil" : "calendar") { app.decide(todo) } }
            Button("Supprimer la tâche", systemImage: "trash", role: .destructive) { box.remove(todo) }
        }
    }
}
