import PliKit
import SwiftUI

/// Une tâche dans une liste : la cocher, ou l'ouvrir. Sous son titre, quand, puis avec qui.
struct TodoRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    /// La hauteur d'une ligne du titre : le rond reste en face de la première.
    @ScaledMetric(relativeTo: .subheadline) private var line: CGFloat = 19
    var box: Mailbox
    var todo: Todo
    /// Le groupe où elle se trouve : son titre dit peut-être déjà le jour.
    var day: TodoDay?
    var run: () -> Void

    var body: some View {
        // Les proportions de Todoist : un rond de 22, le texte à 49 points du bord, 61 points par tâche. Notre police est plus large que la sienne : 15 points ici valent 16 là-bas.
        HStack(alignment: .top, spacing: 0) {
            TodoCheck(todo: todo, run: run).padding(.top, max(0, (line - 19) / 2))
            Button { app.show(todo) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(todo.title).font(.pli(15, 450)).strikethrough(todo.done != nil, color: Theme.muted).foregroundStyle(todo.done == nil ? Theme.foreground : Theme.muted).lineLimit(3)
                    todoDetail(box, todo, day)?.font(.pli(13)).foregroundStyle(Theme.muted).lineLimit(size.isAccessibilitySize ? 3 : 1)
                }.multilineTextAlignment(.leading).padding(.top, 12.5).padding(.bottom, 11).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.press).allowsHitTesting(!todo.isFree || todo.done == nil)
        }.padding(.leading, 3).padding(.trailing, 14)
    }
}

/// La case ronde d'une tâche. Elle se remplit avant que la ligne s'en aille.
struct TodoCheck: View {
    var todo: Todo
    var run: () -> Void
    @State private var leaving = false

    var body: some View {
        let on = todo.done != nil || leaving
        Button {
            guard !leaving else { return }
            guard todo.done == nil else { return run() }
            withAnimation(.easeOut(duration: 0.12)) { leaving = true }
            Task { try? await Task.sleep(for: .milliseconds(280)); run(); leaving = false }
        } label: {
            ZStack {
                Circle().fill(on ? Theme.primary : .clear)
                Circle().strokeBorder(on ? Theme.primary : Theme.muted.opacity(0.75), lineWidth: 1.6)
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.onPrimary) }
            }.frame(width: 22, height: 22).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).sensoryFeedback(.success, trigger: leaving) { _, now in now }.accessibilityLabel("\(todo.done == nil ? "Cocher" : "Remettre à faire") : \(todo.title)").accessibilityInputLabels(todo.done == nil ? ["Cocher", "Cocher \(todo.title)"] : ["Remettre à faire"])
    }
}

/// Au-dessus de la réponse : ce que cette discussion me demande encore. Cocher, quoi, pour quand.
struct TodoStrip: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    var list: [Todo]

    var body: some View {
        // Répondre suffit souvent : c'est celle-là qu'on propose de cocher.
        let todo = box.sortingTodo ?? list.first(where: box.isAnswered) ?? list[0], asks = box.isAnswered(todo) && box.sorting == nil, isBig = size.isAccessibilitySize
        let layout = isBig ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        HStack(spacing: 0) {
            TodoCheck(todo: todo) { box.finish(todo) }
            layout { Button { app.decide(todo) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(todo.title).font(.pli(15, 600)).foregroundStyle(Theme.foreground)
                    Group { if asks { Text("Tu as répondu, c’est fait ?") } else { todoWhen(box, todo) ?? Text("Choisir un jour") } }.font(.pli(13)).foregroundStyle(Theme.muted)
                }.lineLimit(isBig ? 2 : 1).multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.press)
            if asks { Button("Pas encore") { box.keep(todo) }.buttonStyle(.word).font(.pli(14, 600)).foregroundStyle(Theme.primary).padding(.horizontal, isBig ? 0 : 8).fixedSize() } }
        }
        .id(todo.id).padding(.leading, 4).padding(.trailing, 8).padding(.vertical, 5).glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous)).padding(.horizontal, 14).padding(.top, 10).frame(maxWidth: 760)
    }
}

/// Quand s'y mettre, ou quand l'e-mail revient. `nil` : aucune date.
/// `day` : le groupe où elle est montrée. Ce que dit son titre ne se redit pas.
@MainActor func todoWhen(_ box: Mailbox, _ todo: Todo, _ day: TodoDay? = nil) -> Text? {
    let now = box.now, mark = Text(Image(systemName: "calendar")).accessibilityLabel(" "), isTold = day?.isSingle == true
    if let one = todo.reminder, !one.landed {
        let when = isTold ? Text(Dates.timeOf(one.due)) : Text("\(mark) \(Dates.brief(one.due, now: now))")
        return one.unlessAnswered ? Text("\(when), sauf réponse") : when
    }
    if todo.reminder?.unlessAnswered == true { return Text("toujours pas de réponse").foregroundStyle(Theme.primary).fontWeight(.semibold) }
    guard let due = todo.due else { return nil }
    let late = box.isLate(todo), today = Calendar.current.isDate(due, inSameDayAs: now)
    if isTold { return nil }
    return Text("\(mark) \(late && day == nil ? "en retard, " : "")\(Dates.dueDay(due, now: now))").foregroundStyle(late ? Theme.destructive : today ? Theme.primary : Theme.muted).fontWeight(late || today ? .semibold : .regular)
}
/// Et à quelle cadence elle revient, si elle revient.
private func todoAgain(_ todo: Todo, _ when: Text?) -> Text? {
    guard let name = todo.repeats?.name else { return when }
    let again = Text("\(Text(Image(systemName: "repeat")).accessibilityLabel("se répète")) \(name)")
    return when.map { Text("\($0) · \(again)") } ?? again
}
/// Pour quand, avec qui, et si j'ai déjà répondu. `nil` : écrite par moi, et sans date.
@MainActor func todoDetail(_ box: Mailbox, _ todo: Todo, _ day: TodoDay? = nil) -> Text? {
    if todo.isFree { return todo.done.map { Text("fait \(Dates.dueDay($0, now: box.now))") } ?? todoAgain(todo, todoWhen(box, todo, day)) }
    let who = Text(todo.who)
    if let done = todo.done { return Text("\(who) · fait \(Dates.dueDay(done, now: box.now))") }
    let when = todoWhen(box, todo, day)
    // « Relancer Karim » dit déjà avec qui.
    let line = when.map { todo.title.contains(todo.who) ? $0 : Text("\($0) · \(who)") } ?? who
    return box.isAnswered(todo) ? Text("\(line) · tu as répondu") : line
}
