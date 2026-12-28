import PliKit
import SwiftUI

struct TodosView: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @State private var showsDone = false

    var body: some View {
        let groups = box.todoGroups, done = box.doneTodos
        List {
            if groups.isEmpty {
                EmptyState(title: done.isEmpty ? "Rien à faire" : "Tout est fait", text: "Écris une tâche ici, ou balaye un e-mail vers la droite pour qu’il en devienne une.").padding(.top, 90).plainRow()
            }
            ForEach(groups, id: \.when) { when, todos in
                title(when.title, todos.count).plainRow()
                ForEach(todos) { row($0, isLast: $0.id == todos.last?.id) }
            }
            if !done.isEmpty {
                Button { withAnimation(.snappy(duration: 0.2)) { showsDone.toggle() } } label: {
                    HStack(spacing: 8) { title("Faites", done.count).frame(maxWidth: nil); Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.muted).rotationEffect(.degrees(showsDone ? 90 : 0)).padding(.top, 14); Spacer() }.contentShape(.rect)
                }.buttonStyle(.plain).plainRow().accessibilityValue(showsDone ? "Affichées" : "Masquées")
                if showsDone { ForEach(done) { row($0, isLast: $0.id == done.last?.id) } }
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
    }

    private func title(_ text: String, _ count: Int) -> some View {
        HStack(spacing: 8) { Text(text).font(.pli(17, 700)); Text("\(count)").font(.pli(16, 500)).monospacedDigit().foregroundStyle(Theme.muted) }
            .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 4).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
    private func row(_ todo: Todo, isLast: Bool) -> some View {
        TodoRow(box: box, todo: todo, isGrouped: true) { box.check(todo, todo.done == nil) }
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
