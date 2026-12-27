import PliKit
import SwiftUI

struct TodoRequest: Identifiable {
    let id = UUID()
    /// Ce que Pli propose, ou l'e-mail d'une tâche déjà notée. Absent s'il n'est plus sur ce Mac.
    var draft: Mailbox.TodoDraft?
    var conversation: Conversation?
    var only: [ThreadSummary]?
    var current: Todo?
}

/// Une demande devient une tâche : son titre est déjà écrit, sa date déjà lue. Entrée suffit, et range l'e-mail ; ⌘ Entrée le laisse dans Inbox.
struct TodoCard: View {
    var box: Mailbox
    var request: TodoRequest
    var close: () -> Void
    @State private var title: String
    @State private var due: Date?
    @State private var picking = false
    @State private var day: VacationCalendar
    /// La personne a repris la main : une lecture qui finit après ne réécrit plus rien.
    @State private var isTouched = false
    @State private var draft: Mailbox.TodoDraft?
    @FocusState private var writing: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    init(box: Mailbox, request: TodoRequest, close: @escaping () -> Void) {
        (self.box, self.request, self.close) = (box, request, close)
        let due = request.current == nil ? request.draft?.due : request.current?.due, now = box.clock()
        _title = State(initialValue: request.current?.title ?? request.draft?.title ?? "")
        _due = State(initialValue: due)
        _draft = State(initialValue: request.draft)
        _day = State(initialValue: VacationCalendar(day: due, now: now))
    }

    private var now: Date { box.clock() }
    private var today: Date { Calendar.current.startOfDay(for: now) }
    private var canSave: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// L'e-mail est encore dans Inbox : on choisit s'il y reste.
    private var isHere: Bool { draft?.threads.contains(where: \.inInbox) == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("À faire").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text(about).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                CloseButton(close: close)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            VStack(alignment: .leading, spacing: 12) {
                field
                dates
                if picking {
                    DayGrid(day: $day) { $0 < today } choose: { due = $0; isTouched = true }
                }
                HStack(spacing: 10) {
                    if let todo = request.current { Button("Retirer") { close(); box.remove(todo) }.buttonStyle(.pliQuiet).padding(.leading, -10) }
                    if let draft, box.isArchived(draft) { Text("E-mail déjà archivé").font(.pli(12.5)).foregroundStyle(Theme.muted) }
                    Spacer(minLength: 0)
                    if isHere {
                        action("Enregistrer", "⌘↩", "L’e-mail reste dans Inbox") { save(archives: false) }.buttonStyle(.pli).keyboardShortcut(.return, modifiers: .command)
                        action("Enregistrer et archiver", "↩", "L’e-mail quitte Inbox") { save(archives: true) }.buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction)
                    } else {
                        action("Enregistrer", "↩") { save(archives: false) }.buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction)
                            // La même touche partout : ⌘ Entrée enregistre aussi quand il n'y a rien à archiver.
                            .background { Button("") { save(archives: false) }.keyboardShortcut(.return, modifiers: .command).opacity(0).disabled(!canSave).focusable(false).allowsHitTesting(false).accessibilityHidden(true) }
                    }
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.bottom, 18)
        }
        .frame(width: 470)
        .animation(still ? nil : .easeOut(duration: 0.12), value: picking)
        .task {
            writing = true
            guard request.current == nil, let before = draft, before.isGuess, let conversation = request.conversation,
                  let better = await box.rereadTodo(before, conversation, only: request.only), !isTouched, title == before.title else { return }
            (draft, title, due) = (better, better.title, better.due)
        }
    }

    private var about: String {
        guard let draft else { return request.current?.who ?? "" }
        let subject = stripSubjectPrefix(draft.message.subject)
        return subject.isEmpty ? draft.who : "\(draft.who) · \(subject)"
    }

    private var field: some View {
        TextField("Ce qu’il y a à faire", text: Binding { title } set: { next in
            // Entrée valide la carte : une tâche tient en une phrase.
            guard !next.contains("\n") else { return save(archives: isHere) }
            if next != title { isTouched = true }
            title = next
        }, axis: .vertical)
            .textFieldStyle(.plain).labelsHidden().accessibilityLabel("Ce qu’il y a à faire").font(.pli(14.5, 550)).lineLimit(1...4).focused($writing)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Theme.fill, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(writing ? Theme.primary.opacity(0.6) : Theme.border) }
            .accessibilityLabel("Ce qu’il y a à faire")
    }

    private var dates: some View {
        let choices = TodoDay.choices(now: now)
        // La date lue dans le message, ou choisie dans le mois : elle a sa pastille, à son nom.
        let own = due.flatMap { due in choices.contains { $0.date == due } ? nil : due }
        return HStack(spacing: 6) {
            Pill("Sans date", on: due == nil, outlined: true) { pick(nil) }
            ForEach(choices) { choice in Pill(choice.title, on: due == choice.date, outlined: true) { pick(choice.date) } }
            Pill(own.map { let name = Dates.dueDay($0, now: now); return name.prefix(1).uppercased() + name.dropFirst() } ?? "Autre…", on: own != nil, outlined: true) { (day, picking) = (VacationCalendar(day: due, now: now), !picking) }
                .tip("Choisir un jour dans le mois")
        }.accessibilityElement(children: .contain).accessibilityLabel("Pour quand")
    }
    private func pick(_ date: Date?) { (due, picking, isTouched) = (date, false, true) }

    /// Un bouton, et la touche qui le fait.
    private func action(_ title: String, _ key: String, _ help: String? = nil, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { HStack(spacing: 7) { Text(title); Text(key).font(.pli(11.5, 650)).opacity(0.75) } }
            .disabled(!canSave).tip(help ?? "").accessibilityLabel(title).accessibilityHint(help ?? "")
    }
    private func save(archives: Bool) {
        guard canSave else { return }
        close()
        if let draft { box.addTodo(draft, title: title, due: due, archives: archives) } else if let todo = request.current { box.change(todo, title: title, due: due) }
    }
}

/// La case ronde d'une tâche. On la coche d'un clic, elle se remplit avant que la ligne s'en aille.
struct TodoCheck: View {
    var box: Mailbox
    var todo: Todo
    var size: CGFloat = 20
    @State private var over = false
    @State private var leaving = false

    var body: some View {
        let done = todo.done != nil || leaving
        Button(action: toggle) {
            ZStack {
                Circle().fill(done ? Theme.primary : over ? Theme.primary.opacity(0.13) : .clear)
                Circle().strokeBorder(done || over ? Theme.primary : Theme.muted.opacity(0.75), lineWidth: 1.5)
                Image(systemName: "checkmark").font(.system(size: size * 0.48, weight: .bold)).foregroundStyle(done ? Theme.onPrimary : Theme.primary).opacity(done || over ? 1 : 0)
            }.frame(width: size, height: size).padding(5).contentShape(.circle)
        }
        .buttonStyle(.plain).focusable(false).pointed { over = $0 }.padding(-5)
        .tip(todo.done == nil ? "C’est fait" : "Remettre à faire").accessibilityLabel(todo.done == nil ? "C’est fait" : "Remettre à faire")
    }
    private func toggle() {
        guard todo.done == nil else { return box.check(todo, false) }
        guard !leaving else { return }
        withAnimation(.easeOut(duration: 0.12)) { leaving = true }
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            box.check(todo)
            leaving = false
        }
    }
}

/// Avec qui, pour quand, et si j'ai déjà répondu.
@MainActor func todoDetail(_ box: Mailbox, _ todo: Todo) -> Text {
    let who = Text(todo.who)
    if let done = todo.done { return who + Text(" · fait \(Dates.dueDay(done, now: box.clock()))") }
    var line = who
    if let due = todo.due {
        let late = box.isLate(todo), now = Calendar.current.isDate(due, inSameDayAs: box.clock())
        line = line + Text(" · ") + Text((late ? "en retard, " : "") + Dates.dueDay(due, now: box.clock())).foregroundStyle(late ? Theme.destructive : now ? Theme.primary : Theme.muted).fontWeight(late || now ? .semibold : .regular)
    }
    return box.isAnswered(todo) ? line + Text(" · tu as répondu") : line
}

/// La liste « À faire », à la place des discussions.
struct TodoList: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var focused: FocusState<Bool>.Binding
    @State private var hovered: String?
    @AppStorage("showsDoneTodos") private var showsDone = false

    var body: some View {
        let open = box.openTodos, done = box.doneTodos
        if open.isEmpty, done.isEmpty {
            EmptyState(title: "Rien à faire", text: "Transforme un e-mail en tâche avec T : ce qu’il demande s’écrit ici, et tu choisis s’il quitte Inbox.")
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped()
        } else {
            ScrollViewReader { scroller in
                List(selection: Binding { box.pickedTodo } set: { id in if let todo = box.todos.first(where: { $0.id == id }) { box.open(todo) } }) {
                    ForEach(open, content: row)
                    if open.isEmpty { Text("Tout est fait.").font(.pli(13)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity).frame(height: 56).listRowSeparator(.hidden).selectionDisabled() }
                    if !done.isEmpty {
                        Button { showsDone.toggle() } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(showsDone ? 90 : 0))
                                Text("Faites").font(.pli(12, 700))
                                Text("\(done.count)").font(.pli(12, 600)).monospacedDigit()
                                Spacer(minLength: 0)
                            }.foregroundStyle(Theme.muted).padding(.leading, 12).frame(height: 34).contentShape(.rect)
                        }
                        .buttonStyle(.pliTouch(8)).listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden).selectionDisabled()
                        .accessibilityLabel("Tâches faites, \(done.count)").accessibilityValue(showsDone ? "Affichées" : "Masquées").tip("Gardées un mois, puis effacées")
                        if showsDone { ForEach(done, content: row) }
                    }
                }
                .listStyle(.inset).scrollContentBackground(.hidden).focused(focused)
                .contextMenu(forSelectionType: UUID.self) { ids in
                    if let todo = box.todos.first(where: { ids.contains($0.id) }) { EntryList(groups: entries(todo)) }
                } primaryAction: { _ in app.focusReply += 1 }
                .onKeyPress(phases: .down, action: press)
                .onDeleteCommand { if let todo = picked { box.remove(todo) } }
                .task {
                    await Task.yield()
                    if !Task.isCancelled, !app.searchWhenVisible, !app.isCovered, !(NSApp.keyWindow?.firstResponder is NSText) { focused.wrappedValue = true }
                }
                .task(id: box.pickedTodo) {
                    guard let id = box.pickedTodo else { return }
                    await Task.yield()
                    if !Task.isCancelled { scroller.scrollTo(id) }
                }
            }
        }
    }

    private var picked: Todo? { box.todos.first { $0.id == box.pickedTodo } }
    private func press(_ press: KeyPress) -> KeyPress.Result {
        guard app.isFront, !app.isCovered, app.question == nil, !(NSApp.keyWindow?.firstResponder is NSText), press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        switch press.characters.lowercased() {
        case "j": box.step(1)
        case "k": box.step(-1)
        case "t": if let picked { box.check(picked, picked.done == nil) }
        case "r", "\r": if box.openKey == nil { return .ignored }; app.focusReply += 1
        case "n": app.compose()
        case "/": app.search()
        case "?": app.showsShortcuts = true
        case "\u{1b}" where box.pickedTodo != nil: box.close()
        default: return .ignored
        }
        return .handled
    }

    private func entries(_ todo: Todo) -> [[Entry]] {
        [[Entry(todo.done == nil ? "C’est fait" : "Remettre à faire", todo.done == nil ? "checkmark.circle" : "arrow.uturn.backward", shortcut: "T") { box.check(todo, todo.done == nil) }]
            + (todo.done == nil ? [Entry("Modifier…", "pencil") { app.edit(todo) }] : []),
         [Entry("Retirer de la liste", "trash", destructive: true, shortcut: "⌫") { box.remove(todo) }]]
    }

    private func row(_ todo: Todo) -> some View {
        let selected = box.pickedTodo == todo.id, id = todo.id.uuidString, scale = Look.shared.scale
        return HStack(alignment: .top, spacing: 11) {
            TodoCheck(box: box, todo: todo).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(todo.title).font(.pli(13.5 * scale, 550)).strikethrough(todo.done != nil, color: Theme.muted).foregroundStyle(todo.done == nil ? Theme.foreground : Theme.muted).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                todoDetail(box, todo).font(.pli(12 * scale)).foregroundStyle(Theme.muted).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(NoSystemSelection()).contentShape(.rect)
        .pointed { inside in if inside { hovered = id } else if hovered == id { hovered = nil } }
        .onDisappear { if hovered == id { hovered = nil } }
        .tag(todo.id)
        .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden)
        .listRowBackground(RowHighlight(selected: selected, key: id, hovered: $hovered))
        .accessibilityElement(children: .ignore).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(todo.title).accessibilityValue(todoDetail(box, todo))
        .accessibilityAction(named: Text(todo.done == nil ? "C’est fait" : "Remettre à faire")) { box.check(todo, todo.done == nil) }
    }
}

/// Une tâche sur l'accueil.
struct TodoRow: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var todo: Todo
    @State private var over = false

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            // Au milieu de la colonne des avatars : les textes restent alignés d'une section à l'autre.
            TodoCheck(box: box, todo: todo).frame(width: 34).padding(.top, 1)
            Button { box.open(todo) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(todo.title).font(.pli(13.5, 550)).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    todoDetail(box, todo).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, over ? 34 : 0).contentShape(.rect)
            }.buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 8)).tip("Ouvrir l’e-mail")
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(over ? Theme.fill : .clear, in: .rect(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .trailing) { if over { IconButton(title: "Modifier", symbol: "pencil", size: 30) { app.edit(todo) }.padding(.trailing, 8) } }
        .pointed { over = $0 }
        .contextMenu {
            Button("C’est fait", systemImage: "checkmark") { box.check(todo) }
            Button("Modifier…", systemImage: "pencil") { app.edit(todo) }
            Button("Retirer de la liste", systemImage: "trash", role: .destructive) { box.remove(todo) }
        }
    }
}

/// Au-dessus de la réponse : ce que cette discussion me demande encore.
struct TodoBar: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var list: [Todo]

    var body: some View {
        // Répondre suffit souvent : c'est celle-là qu'on propose de cocher.
        let todo = list.first(where: box.isAnswered) ?? list[0], answered = box.isAnswered(todo)
        HStack(spacing: 14) {
            Label { Text(answered ? "Tu as répondu. « \(todo.title) », c’est fait ?" : todo.title + (list.count > 1 ? " (+\(list.count - 1))" : "")).lineLimit(1) } icon: { Image(systemName: "checklist").foregroundStyle(Theme.primary) }.font(.pli(12.5, 550)).tip(list.map(\.title).joined(separator: "\n"))
            Spacer(minLength: 0)
            Group {
                if answered { Button("Pas encore") { box.keep(todo) } } else { Button("Modifier") { app.edit(todo) } }
                Button("C’est fait") { box.check(todo) }
            }.buttonStyle(.pliWord).font(.pli(12.5, 700)).fixedSize()
        }
        .padding(.horizontal, 12).frame(height: 32).background(Theme.fill, in: .rect(cornerRadius: 10)).padding(.horizontal, 16).padding(.top, 8).frame(maxWidth: 1000)
        .accessibilityElement(children: .contain)
    }
}
