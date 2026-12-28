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
                ForEach(todos, content: row)
            }
            if !done.isEmpty {
                Button { withAnimation(.snappy(duration: 0.2)) { showsDone.toggle() } } label: {
                    HStack(spacing: 8) { title("Faites", done.count).frame(maxWidth: nil); Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.muted).rotationEffect(.degrees(showsDone ? 90 : 0)).padding(.top, 14); Spacer() }.contentShape(.rect)
                }.buttonStyle(.plain).plainRow().accessibilityValue(showsDone ? "Affichées" : "Masquées")
                if showsDone { ForEach(done, content: row) }
            }
        }
        .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).scrollContentBackground(.hidden).background(Theme.background)
        .animation(.snappy(duration: 0.25), value: box.todos)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                NoticeBar(box: box)
                Button { app.note() } label: {
                    HStack(spacing: 8) { Image(systemName: "plus").font(.system(size: 17, weight: .semibold)); Text("Nouvelle tâche").font(.pli(16, 700)) }.foregroundStyle(Theme.onPrimary).padding(.horizontal, 20).frame(height: 52)
                }.buttonStyle(.plain).glassEffect(.regular.tint(Theme.primary).interactive(), in: .capsule).frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 16)
            }.padding(.bottom, 10)
        }
        .navigationTitle("À faire")
    }

    private func title(_ text: String, _ count: Int) -> some View {
        HStack(spacing: 8) { Text(text).font(.pli(17, 700)); Text("\(count)").font(.pli(16, 500)).monospacedDigit().foregroundStyle(Theme.muted) }
            .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 4).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
    private func row(_ todo: Todo) -> some View {
        HStack(alignment: .top, spacing: 4) {
            TodoCheck(todo: todo) { box.check(todo, todo.done == nil) }
            Button { app.show(todo) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(todo.title).font(.pli(17, 550)).strikethrough(todo.done != nil, color: Theme.muted).foregroundStyle(todo.done == nil ? Theme.foreground : Theme.muted).lineLimit(3)
                    todoDetail(box, todo, isGrouped: true)?.font(.pli(15)).foregroundStyle(Theme.muted).lineLimit(1)
                }.multilineTextAlignment(.leading).padding(.top, 10).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.press).allowsHitTesting(!todo.isFree || todo.done == nil)
        }
        .padding(.leading, 7).padding(.trailing, 16).plainRow()
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Supprimer", systemImage: "trash") { box.remove(todo) }.tint(Theme.destructive)
            if todo.done == nil { Button(todo.isFree ? "Modifier" : "Autre jour", systemImage: todo.isFree ? "pencil" : "calendar") { app.decide(todo) }.tint(Theme.primary) }
        }
        .contextMenu {
            Button(todo.done == nil ? "C’est fait" : "Remettre à faire", systemImage: todo.done == nil ? "checkmark.circle" : "arrow.uturn.backward") { box.check(todo, todo.done == nil) }
            if todo.done == nil { Button(todo.isFree ? "Modifier…" : "Replanifier…", systemImage: todo.isFree ? "pencil" : "calendar") { app.decide(todo) } }
            Button("Supprimer la tâche", systemImage: "trash", role: .destructive) { box.remove(todo) }
        }
    }
}
