import PliKit
import SwiftUI

/// Écrire une tâche, noter ce qu'un e-mail demande, ou décider ce que devient une tâche déjà notée.
struct TodoSheet: View {
    /// Vide : une tâche à écrire, sans e-mail.
    struct Request: Identifiable {
        let id = UUID()
        var conversation: Conversation?
        var draft: Mailbox.TodoDraft?
        var todo: Todo?
    }
    var box: Mailbox
    var request: Request
    @State private var height: CGFloat = 420

    var body: some View {
        ScrollView {
            Group {
                if let todo = request.todo, !todo.isFree { TodoChoice(box: box, todo: todo) }
                else if let draft = request.draft { NewTodo(box: box, conversation: request.conversation, draft: draft) }
                else { OwnTodo(box: box, todo: request.todo) }
            }.padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 12).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize).background(Theme.background)
        .presentationDetents([.height(height)]).presentationDragIndicator(.visible).presentationBackground(Theme.background)
    }
}

/// Son titre est déjà écrit, sa date déjà lue. Avec une date, l'e-mail revient dans Inbox à ce moment-là.
private struct NewTodo: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    var conversation: Conversation?
    @State var draft: Mailbox.TodoDraft
    @State private var title: String
    @State private var moment: Date?
    @State private var onlySilence = true
    /// La personne a repris la main : une lecture qui finit après ne réécrit plus rien.
    @State private var isTouched = false
    @FocusState private var writing: Bool

    init(box: Mailbox, conversation: Conversation?, draft: Mailbox.TodoDraft) {
        (self.box, self.conversation) = (box, conversation)
        _draft = State(initialValue: draft)
        _title = State(initialValue: draft.title)
        _moment = State(initialValue: draft.due)
    }
    private var isHere: Bool { draft.threads.contains(where: \.inInbox) }
    private var canSave: Bool { !title.allSatisfy(\.isWhitespace) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Ce qu’il y a à faire", text: Binding { title } set: { next in if next != title { (title, isTouched) = (next.replacingOccurrences(of: "\n", with: " "), true) } }, axis: .vertical)
                .font(.pli(20, 650)).lineLimit(1...4).focused($writing).submitLabel(.done).accessibilityLabel("Ce qu’il y a à faire")
            MomentChoice(moment: $moment, now: box.clock(), waits: draft.waits, allowsNone: true) { isTouched = true; writing = false }
            Text(outcome).font(.pli(15)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            if draft.waits, moment != nil { Toggle("Seulement si personne ne répond", isOn: $onlySilence).font(.pli(16)).tint(Theme.primary) }
            VStack(spacing: 10) {
                if isHere {
                    Button("Enregistrer et archiver") { save(archives: true) }.buttonStyle(.pli(.strong, wide: true))
                    Button("Enregistrer") { save(archives: false) }.buttonStyle(.pli(.quiet, wide: true))
                } else { Button("Enregistrer") { save(archives: false) }.buttonStyle(.pli(.strong, wide: true)) }
            }.disabled(!canSave).padding(.top, 4)
        }
        .task {
            guard draft.isGuess, let conversation, let better = await box.rereadTodo(draft, conversation), !isTouched, title == draft.title else { return }
            (draft, title) = (better, better.title)
            if let due = better.due { moment = due }
        }
    }
    private var outcome: String {
        guard let moment else { return "Avec une date, l’e-mail revient dans Inbox." }
        return "L’e-mail revient dans Inbox \(Dates.moment(moment, now: box.now))\(draft.waits && onlySilence ? ", si personne n’a répondu" : "")."
    }
    private func save(archives: Bool) {
        guard canSave else { return }
        dismiss()
        // Rangée depuis sa discussion : on revient à la liste.
        if archives, !app.isSorting, app.opened != nil, app.opened == conversation?.key { app.opened = nil; box.close() }
        box.addTodo(draft, title: title, due: moment, unlessAnswered: onlySilence, archives: archives)
    }
}

/// Une tâche que j'écris moi-même : ce qu'il y a à faire, et quand si ça compte. La même feuille sert à la corriger.
private struct OwnTodo: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    var todo: Todo?
    @State private var title: String
    @State private var moment: Date?
    /// Un jour choisi du doigt l'emporte sur celui que dit la phrase.
    @State private var isPicked: Bool
    @State private var isSilent = false
    @FocusState private var writing: Bool

    init(box: Mailbox, todo: Todo?) {
        (self.box, self.todo) = (box, todo)
        _title = State(initialValue: todo?.title ?? "")
        _moment = State(initialValue: todo?.moment)
        _isPicked = State(initialValue: todo != nil)
    }
    private var canSave: Bool { !title.allSatisfy(\.isWhitespace) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Ce qu’il y a à faire", text: Binding { title } set: { write($0) }, prompt: Text("Ce qu’il y a à faire").foregroundStyle(Theme.muted), axis: .vertical)
                .font(.pli(20, 650)).lineLimit(1...4).focused($writing).submitLabel(.done).accessibilityLabel("Ce qu’il y a à faire")
            MomentChoice(moment: $moment, now: box.clock(), waits: false, allowsNone: true) { isPicked = true; writing = false }
            Text(outcome).font(.pli(15)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                Button("Enregistrer", action: save).buttonStyle(.pli(.strong, wide: true)).disabled(!canSave)
                if let todo { Button("Supprimer la tâche") { dismiss(); box.remove(todo) }.buttonStyle(.pli(.danger, wide: true)) }
            }.padding(.top, 4)
        }
        .onAppear { if todo == nil { writing = true } }
        .task { isSilent = await app.alerts.isRefused() }
        // Cochée ou effacée ailleurs entre-temps : il n'y a plus rien à corriger.
        .onChange(of: todo.map { todo in box.todos.contains { $0.id == todo.id && $0.done == nil } }) { _, isOpen in if isOpen == false { dismiss() } }
    }
    private var outcome: String {
        guard let moment else { return "Avec une date, Pli te prévient à ce moment-là." }
        guard moment > box.now else { return "Ce jour est arrivé. Tu peux en choisir un autre." }
        return isSilent ? "À faire \(Dates.moment(moment, now: box.now)). Les notifications de Pli sont coupées sur cet iPhone." : "Pli te prévient \(Dates.moment(moment, now: box.now))."
    }
    /// « Appeler Karim demain » : la date se choisit toute seule. Entrée enregistre, une tâche tient en une phrase.
    private func write(_ next: String) {
        guard next != title else { return }
        guard !next.contains("\n") || next.count > title.count + 1 else { return save() }
        title = next.replacingOccurrences(of: "\n", with: " ")
        if !isPicked { moment = Due.find(title, sent: box.clock(), now: box.clock()).flatMap { ReminderTime.on($0, now: box.clock()) } }
    }
    private func save() {
        guard canSave else { return }
        dismiss()
        // Changée sur le Mac pendant que la feuille était ouverte : seul ce que j'ai touché ici s'écrit.
        if let todo, let now = box.todos.first(where: { $0.id == todo.id }) { box.writeTodo(now, title: title == todo.title ? now.title : title, due: moment == todo.moment ? now.moment : moment); return }
        box.writeTodo(todo, title: !isPicked && moment != nil ? Due.without(title, now: box.clock()) : title, due: moment)
    }
}

/// Une tâche déjà notée n'est plus à écrire : on la remet à un autre jour, on la coche, ou on la supprime.
private struct TodoChoice: View {
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    var todo: Todo
    @State private var picking = false
    @State private var moment: Date?

    var body: some View {
        let draft = box.savedTodo(todo), waits = draft?.waits == true, archives = !box.leaving(with: todo).isEmpty
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(todo.title).font(.pli(20, 700)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                todoDetail(box, todo)?.font(.pli(15)).foregroundStyle(Theme.muted)
            }
            if picking {
                MomentChoice(moment: $moment, now: box.clock(), waits: waits, allowsNone: false, isOpen: true) {}
                Button("Replanifier") { if let moment { dismiss(); box.replan(todo, moment) } }.buttonStyle(.pli(.strong, wide: true)).disabled(moment == nil)
            } else {
                VStack(spacing: 0) {
                    ForEach(ReminderTime.choices(now: box.clock(), waits: waits).filter { $0.date != todo.moment }) { one in
                        line(one.title, "calendar", detail: Dates.brief(one.date, now: box.now)) { dismiss(); box.replan(todo, one.date) }
                    }
                    line("Autre jour", "calendar.badge.plus") { picking = true }
                    Theme.border.frame(height: 1).padding(.vertical, 8)
                    line("C’est fait", "checkmark.circle", detail: archives ? "et archiver" : nil) { dismiss(); box.settle(todo) }
                    line("Supprimer la tâche", "trash", detail: archives ? "et archiver" : nil, ink: Theme.destructive) { dismiss(); box.settle(todo, removing: true) }
                }
            }
        }
        // Cochée ou effacée ailleurs entre-temps : il n'y a plus rien à décider.
        .onChange(of: box.todos.contains { $0.id == todo.id && $0.done == nil }) { _, isOpen in if !isOpen { dismiss() } }
    }
    private func line(_ title: String, _ symbol: String, detail: String? = nil, ink: Color = Theme.foreground, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 26).foregroundStyle(ink == Theme.foreground ? Theme.primary : ink)
                Text(title).font(.pli(17, 600)).foregroundStyle(ink)
                Spacer(minLength: 8)
                if let detail { Text(detail).font(.pli(15)).foregroundStyle(Theme.muted) }
            }.frame(minHeight: 50).contentShape(.rect)
        }.buttonStyle(.press)
    }
}

/// Les moments proposés d'un geste, et le mois pour les autres.
private struct MomentChoice: View {
    @Binding var moment: Date?
    var now: Date
    var waits: Bool
    var allowsNone: Bool
    @State var isOpen = false
    var onPick: () -> Void

    var body: some View {
        let choices = ReminderTime.choices(now: now, waits: waits)
        let own = moment.flatMap { moment in choices.contains { $0.date == moment } ? nil : moment }
        VStack(alignment: .leading, spacing: 14) {
            if allowsNone || !isOpen {
                Wrap(spacing: 8, stretches: false) {
                    if allowsNone { pill("Sans date", moment == nil) { pick(nil) } }
                    ForEach(choices) { choice in pill(choice.title, moment == choice.date) { pick(choice.date) } }
                    pill(own.map { let name = Dates.dueDay($0, now: now); return name.prefix(1).uppercased() + name.dropFirst() } ?? "Autre jour", own != nil) { withAnimation(.snappy(duration: 0.2)) { isOpen.toggle() }; onPick() }
                }
            }
            if isOpen {
                let day = Binding { max(moment ?? ReminderTime.usual(now: now, waits: waits) ?? now, now) } set: { set($0, nil) }
                DatePicker("Jour", selection: day, in: now..., displayedComponents: .date).datePickerStyle(.graphical).labelsHidden().tint(Theme.primary).environment(\.locale, Locale(identifier: "fr_FR"))
                HStack(spacing: 6) {
                    ForEach(ReminderTime.hours, id: \.self) { hour in
                        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day.wrappedValue)
                        Button("\(hour) h") { set(day.wrappedValue, hour) }.buttonStyle(.press).font(.pli(15, 600)).frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(moment != nil && moment == date ? Theme.onPrimary : Theme.foreground).background(moment != nil && moment == date ? Theme.primary : Theme.accent, in: .capsule)
                            .disabled(date.map { $0 <= now } != false).opacity(date.map { $0 <= now } != false ? Theme.off : 1)
                    }
                }
            }
        }
    }
    private func pick(_ date: Date?) { (moment, isOpen) = (date, false); onPick() }
    /// Le jour choisi garde l'heure, si elle est encore à venir.
    private func set(_ day: Date, _ hour: Int?) {
        let open = ReminderTime.hours.filter { Calendar.current.date(bySettingHour: $0, minute: 0, second: 0, of: day).map { $0 > now } == true }
        let kept = hour ?? moment.map { Calendar.current.component(.hour, from: $0) } ?? 9
        guard let time = open.contains(kept) ? kept : open.first else { return }
        moment = Calendar.current.date(bySettingHour: time, minute: 0, second: 0, of: day)
        onPick()
    }
    private func pill(_ title: String, _ isOn: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Text(title).font(.pli(16, 600)).padding(.horizontal, 16).frame(minHeight: 44).foregroundStyle(isOn ? Theme.onPrimary : Theme.foreground).background(isOn ? Theme.primary : Theme.accent, in: .capsule) }.buttonStyle(.press).accessibilityAddTraits(isOn ? .isSelected : [])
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
                Circle().strokeBorder(on ? Theme.primary : Theme.muted.opacity(0.75), lineWidth: 1.8)
                if on { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.onPrimary) }
            }.frame(width: 26, height: 26).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).sensoryFeedback(.success, trigger: leaving) { _, now in now }.accessibilityLabel(todo.done == nil ? "C’est fait" : "Remettre à faire")
    }
}

/// Au-dessus de la réponse : ce que cette discussion me demande encore. Cocher, quoi, pour quand.
struct TodoStrip: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var list: [Todo]

    var body: some View {
        // Répondre suffit souvent : c'est celle-là qu'on propose de cocher.
        let todo = box.sortingTodo ?? list.first(where: box.isAnswered) ?? list[0], asks = box.isAnswered(todo) && box.sorting == nil
        HStack(spacing: 0) {
            TodoCheck(todo: todo) { box.finish(todo) }
            Button { app.decide(todo) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(todo.title).font(.pli(16, 600)).foregroundStyle(Theme.foreground)
                    Group { if asks { Text("Tu as répondu, c’est fait ?") } else { todoWhen(box, todo) ?? Text("Choisir un jour") } }.font(.pli(14)).foregroundStyle(Theme.muted)
                }.lineLimit(1).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.press)
            if asks { Button("Pas encore") { box.keep(todo) }.buttonStyle(.word).font(.pli(15, 600)).foregroundStyle(Theme.primary).padding(.horizontal, 8).fixedSize() }
        }
        .id(todo.id).padding(.leading, 4).padding(.trailing, 8).padding(.vertical, 5).glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous)).padding(.horizontal, 14).padding(.top, 10).frame(maxWidth: 760)
    }
}

/// Quand s'y mettre, ou quand l'e-mail revient. `nil` : aucune date.
/// `isGrouped` : le titre du groupe dit déjà « En retard » ou « Aujourd’hui ».
@MainActor func todoWhen(_ box: Mailbox, _ todo: Todo, isGrouped: Bool = false) -> Text? {
    let now = box.now
    if let one = todo.reminder, !one.landed { return Text(Dates.brief(one.due, now: now) + (one.unlessAnswered ? ", sauf réponse" : "")) }
    if todo.reminder?.unlessAnswered == true { return Text("toujours pas de réponse").foregroundStyle(Theme.primary).fontWeight(.semibold) }
    guard let due = todo.due else { return nil }
    let late = box.isLate(todo), today = Calendar.current.isDate(due, inSameDayAs: now)
    if isGrouped, today { return nil }
    return Text((late && !isGrouped ? "en retard, " : "") + Dates.dueDay(due, now: now)).foregroundStyle(late ? Theme.destructive : today ? Theme.primary : Theme.muted).fontWeight(late || today ? .semibold : .regular)
}
/// Avec qui, pour quand, et si j'ai déjà répondu. `nil` : écrite par moi, et sans date.
@MainActor func todoDetail(_ box: Mailbox, _ todo: Todo, isGrouped: Bool = false) -> Text? {
    if todo.isFree { return todo.done.map { Text("fait \(Dates.dueDay($0, now: box.now))") } ?? todoWhen(box, todo, isGrouped: isGrouped) }
    let who = Text(todo.who)
    if let done = todo.done { return Text("\(who) · fait \(Dates.dueDay(done, now: box.now))") }
    let line = todoWhen(box, todo, isGrouped: isGrouped).map { Text("\(who) · \($0)") } ?? who
    return box.isAnswered(todo) ? Text("\(line) · tu as répondu") : line
}
