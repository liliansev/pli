import PliKit
import SwiftUI

struct TodoRequest: Identifiable {
    let id = UUID()
    /// Ce que Pli propose, ou l'e-mail d'une tâche déjà notée. Vide s'il n'est plus sur ce Mac ; plusieurs, une tâche chacun.
    var drafts: [Mailbox.TodoDraft]
    var conversation: Conversation?
    var only: [ThreadSummary]?
    var current: Todo?
    /// Une date est déjà choisie : l'e-mail reviendra.
    var isDated = false
}

/// Une demande devient une tâche : son titre est déjà écrit, sa date déjà lue. Avec une date, l'e-mail revient dans Inbox à ce moment-là.
/// Entrée suffit, et range l'e-mail ; ⌘ Entrée le laisse dans Inbox.
struct TodoCard: View {
    var box: Mailbox
    var request: TodoRequest
    var close: () -> Void
    @State private var title: String
    @State private var moment: Date?
    @State private var onlySilence: Bool
    @State private var picking = false
    @State private var day: VacationCalendar
    @State private var hour: Int
    /// La personne a repris la main : une lecture qui finit après ne réécrit plus rien.
    @State private var isTouched = false
    @State private var drafts: [Mailbox.TodoDraft]
    @State private var isSilent = false
    @FocusState private var writing: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    init(box: Mailbox, request: TodoRequest, close: @escaping () -> Void) {
        (self.box, self.request, self.close) = (box, request, close)
        let now = box.clock(), first = request.drafts.count == 1 ? request.drafts.first : nil
        var moment = request.current == nil ? first?.due : request.current?.moment
        if request.isDated, moment.map({ $0 <= now }) != false { moment = ReminderTime.usual(now: now, waits: Self.waits(request)) }
        _title = State(initialValue: request.current?.title ?? first?.title ?? "")
        _moment = State(initialValue: moment)
        _onlySilence = State(initialValue: request.current?.reminder?.unlessAnswered ?? true)
        _drafts = State(initialValue: request.drafts)
        _day = State(initialValue: VacationCalendar(day: moment, now: now))
        let near = moment.map { Calendar.current.component(.hour, from: $0) } ?? 9
        _hour = State(initialValue: ReminderTime.hours.contains(near) ? near : 9)
    }

    private static func waits(_ request: TodoRequest) -> Bool { !request.drafts.isEmpty && request.drafts.allSatisfy(\.waits) }
    /// Le dernier mot est de moi : c'est leur réponse que j'attends.
    private var waits: Bool { Self.waits(request) }
    private var isMany: Bool { drafts.count > 1 }
    private var now: Date { box.clock() }
    private var isComing: Bool { moment.map { $0 > now } == true }
    private var canSave: Bool { isMany || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// L'e-mail est encore dans Inbox : on choisit s'il y reste. Corriger une tâche déjà notée ne le déplace pas.
    private var isHere: Bool { request.current == nil && drafts.contains { $0.threads.contains(where: \.inInbox) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.current == nil ? "À faire" : "Modifier la tâche").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text(about).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                CloseButton(close: close)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            // Petite fenêtre, mois ouvert : on va à l'essentiel, puis le milieu défile. Les boutons restent.
            ViewThatFits(in: .vertical) { fields(); fields(isShort: true); ScrollView { fields(isShort: true) } }
            ViewThatFits(in: .horizontal) { buttons(keys: true); buttons(keys: false) }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 18)
        }
        .frame(maxWidth: 470)
        .background { if isMany { Color.clear.holdsKeys($writing) } }
        // Les flèches passent d'une date à l'autre, sans quitter le titre.
        .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
            guard !picking else { return .ignored }
            step(press.key == .downArrow ? 1 : -1)
            return .handled
        }
        .goesBack(picking) { picking = false }
        .animation(still ? nil : .easeOut(duration: 0.12), value: picking)
        .task { isSilent = await AppDelegate.shared?.notificationsAreRefused() == true }
        .task {
            writing = true
            guard request.current == nil, !isMany, let before = drafts.first, before.isGuess, let conversation = request.conversation,
                  let better = await box.rereadTodo(before, conversation, only: request.only), !isTouched, title == before.title else { return }
            (drafts, title) = ([better], better.title)
            if let due = better.due { moment = due }
        }
    }

    private func fields(isShort: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !isMany, !(isShort && picking) { field }
            dates
            if picking { calendar(isShort) }
            outcome
            if isSilent, isComing { NotificationsRefused() }
        }.padding(.horizontal, 20)
    }

    private var about: String {
        guard !isMany else { return "\(drafts.count) discussions, une tâche chacune" }
        guard let draft = drafts.first else { return request.current?.who ?? "" }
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

    /* --- Pour quand --- */

    private var choices: [ReminderTime.Choice] { ReminderTime.choices(now: now, waits: waits) }
    private var dates: some View {
        let choices = choices
        // La date lue dans le message, ou choisie dans le mois : elle a sa pastille, à son nom.
        let own = moment.flatMap { moment in choices.contains { $0.date == moment } ? nil : moment }
        return PillFlow {
            Pill("Sans date", on: moment == nil, outlined: true) { pick(nil) }
            ForEach(choices) { choice in Pill(choice.title, on: moment == choice.date, outlined: true) { pick(choice.date) } }
            Pill(own.map { let name = Dates.dueDay($0, now: now); return name.prefix(1).uppercased() + name.dropFirst() } ?? "Autre…", on: own != nil, outlined: true) {
                day = VacationCalendar(day: isComing ? moment : nil, now: now)
                picking.toggle()
            }.tip("Choisir un jour et une heure")
        }.accessibilityElement(children: .contain).accessibilityLabel("Pour quand")
    }
    private func pick(_ date: Date?) { (moment, picking, isTouched) = (date, false, true) }
    private func step(_ offset: Int) {
        let all = [nil] + choices.map { Optional($0.date) }
        let at = all.firstIndex(of: moment) ?? (offset > 0 ? -1 : all.count)
        pick(all[min(max(at + offset, 0), all.count - 1)])
    }

    private func calendar(_ isShort: Bool) -> some View { MomentPicker(day: $day, hour: $hour, now: now, isShort: isShort) { (moment, isTouched) = ($0, true) } }

    /// Ce que la date change pour l'e-mail, en toutes lettres.
    @ViewBuilder private var outcome: some View {
        let mails = isMany ? "Les e-mails reviennent" : "L’e-mail revient"
        let text: String = if let moment, isComing { "\(mails) dans Inbox \(Dates.moment(moment, now: now))\(waits && onlySilence ? ", si personne n’a répondu" : "")." }
            else if moment != nil { "Cette date est passée. Choisis-en une autre pour faire revenir l’e-mail." }
            else if picking { "Choisis un jour." }
            else { isMany ? "Avec une date, les e-mails reviennent dans Inbox." : "Avec une date, l’e-mail revient dans Inbox." }
        Text(text).font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        if waits, isComing {
            Toggle(isOn: $onlySilence) { Text("Seulement si personne ne répond").font(.pli(13, 550)).frame(maxWidth: .infinity, alignment: .leading) }
                .toggleStyle(.switch).tint(Theme.primary).controlSize(.small)
        }
    }

    /* --- Enregistrer --- */

    /// `keys` : la touche écrite à côté du titre, quand il y a la place.
    private func buttons(keys: Bool) -> some View {
        HStack(spacing: 10) {
            if let todo = request.current { Button("Supprimer") { close(); box.remove(todo) }.buttonStyle(.pliQuiet).padding(.leading, -10) }
            if !isMany, let draft = drafts.first, box.isArchived(draft) { Text("E-mail déjà archivé").font(.pli(12.5)).foregroundStyle(Theme.muted) }
            Spacer(minLength: 0)
            if isHere {
                action("Enregistrer", keys ? "⌘↩" : nil, isMany ? "Les e-mails restent dans Inbox" : "L’e-mail reste dans Inbox") { save(archives: false) }.buttonStyle(.pli).keyboardShortcut(.return, modifiers: .command)
                action("Enregistrer et archiver", keys ? "↩" : nil, isMany ? "Les e-mails quittent Inbox" : "L’e-mail quitte Inbox") { save(archives: true) }.buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction)
            } else {
                action("Enregistrer", keys ? "↩" : nil) { save(archives: false) }.buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction)
                    // La même touche partout : ⌘ Entrée enregistre aussi quand il n'y a rien à archiver.
                    .background { Button("") { save(archives: false) }.keyboardShortcut(.return, modifiers: .command).opacity(0).disabled(!canSave).focusable(false).allowsHitTesting(false).accessibilityHidden(true) }
            }
        }
    }
    /// Un bouton, et la touche qui le fait.
    private func action(_ title: String, _ key: String?, _ help: String? = nil, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { HStack(spacing: 7) { Text(title).lineLimit(1).fixedSize(); if let key { Text(key).font(.pli(11.5, 650)).opacity(0.75) } } }
            .disabled(!canSave).tip(help ?? "").accessibilityLabel(title).accessibilityHint(help ?? "")
    }
    private func save(archives: Bool) {
        guard canSave else { return }
        close()
        if drafts.isEmpty, let todo = request.current { box.change(todo, title: title, due: moment, unlessAnswered: todo.reminder?.unlessAnswered == true) }
        else { box.addTodos(drafts, title: isMany ? nil : title, due: moment, unlessAnswered: onlySilence, archives: archives) }
    }
}

/// Le rond d'une case : vide, visé, coché.
struct CheckDisc: View {
    var on: Bool
    var over: Bool
    var size: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(on ? Theme.primary : over ? Theme.primary.opacity(0.13) : .clear)
            Circle().strokeBorder(on || over ? Theme.primary : Theme.muted.opacity(0.75), lineWidth: 1.5)
            Image(systemName: "checkmark").font(.system(size: size * 0.48, weight: .bold)).foregroundStyle(on ? Theme.onPrimary : Theme.primary).opacity(on || over ? 1 : 0)
        }.frame(width: size, height: size)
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
        // Dans une liste, le clavier reste sur les lignes : une lettre coche.
        Button(action: toggle) { CheckDisc(on: todo.done != nil || leaving, over: over, size: size).padding(5).contentShape(.circle) }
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
/// Avec qui, pour quand, et si j'ai déjà répondu.
@MainActor func todoDetail(_ box: Mailbox, _ todo: Todo, isGrouped: Bool = false) -> Text {
    let who = Text(todo.who)
    if let done = todo.done { return who + Text(" · fait \(Dates.dueDay(done, now: box.now))") }
    let line = todoWhen(box, todo, isGrouped: isGrouped).map { who + Text(" · ") + $0 } ?? who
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
        let groups = box.todoGroups, done = box.doneTodos
        if groups.isEmpty, done.isEmpty {
            EmptyState(title: "Rien à faire", text: "Transforme un e-mail en tâche avec T. Avec une date, il revient dans Inbox ce jour-là.")
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped()
        } else {
            ScrollViewReader { scroller in
                List(selection: Binding { box.pickedTodo } set: { id in if let todo = box.todos.first(where: { $0.id == id }) { box.open(todo) } }) {
                    if groups.isEmpty { Text("Tout est fait.").font(.pli(13)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity).frame(height: 56).listRowSeparator(.hidden).selectionDisabled() }
                    ForEach(groups, id: \.when) { when, todos in
                        HStack(spacing: 6) { Text(when.title).font(.pli(12, 700)); Text("\(todos.count)").font(.pli(12, 600)).monospacedDigit() }
                            .foregroundStyle(Theme.muted).padding(.leading, 12).frame(maxWidth: .infinity, alignment: .leading).frame(height: 34)
                            .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden).selectionDisabled()
                            .accessibilityElement(children: .ignore).accessibilityLabel("\(when.title), \(plural(todos.count, "tâche"))").accessibilityAddTraits(.isHeader)
                        ForEach(todos, content: row)
                    }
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
        case "b": if let picked, picked.done == nil { app.deciding = picked }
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
            + (todo.done == nil ? [Entry("Replanifier…", "clock", shortcut: "B") { app.deciding = todo }, Entry("Modifier…", "pencil") { app.edit(todo) }] : []),
         todo.done == nil ? [app.brief(todo)] : [],
         [Entry("Supprimer la tâche", "trash", destructive: true, shortcut: "⌫") { box.remove(todo) }]]
    }

    private func row(_ todo: Todo) -> some View {
        let selected = box.pickedTodo == todo.id, id = todo.id.uuidString, scale = Look.shared.scale
        return HStack(alignment: .top, spacing: 11) {
            TodoCheck(box: box, todo: todo).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(todo.title).font(.pli(13.5 * scale, 550)).strikethrough(todo.done != nil, color: Theme.muted).foregroundStyle(todo.done == nil ? Theme.foreground : Theme.muted).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                todoDetail(box, todo, isGrouped: true).font(.pli(12 * scale)).foregroundStyle(Theme.muted).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
                // La place du bouton est toujours gardée : un titre long ne change pas de forme sous la souris.
                .padding(.trailing, todo.done == nil ? 28 : 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .overlay(alignment: .trailing) {
            if todo.done == nil {
                ZStack {
                    if app.briefing == todo.id { ProgressView().controlSize(.small) }
                    else if hovered == id || selected { IconButton(title: AppModel.briefs, symbol: "sparkles", size: 30) { app.copyBrief(todo) }.focusable(false) }
                }.frame(width: 30, height: 30).padding(.trailing, 8)
            }
        }
        .background(NoSystemSelection()).contentShape(.rect)
        .pointed { inside in if inside { hovered = id } else if hovered == id { hovered = nil } }
        .onDisappear { if hovered == id { hovered = nil } }
        .tag(todo.id)
        .listRowInsets(EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)).listRowSeparator(.hidden)
        .listRowBackground(RowHighlight(selected: selected, key: id, hovered: $hovered))
        .accessibilityElement(children: .ignore).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(todo.title).accessibilityValue(todoDetail(box, todo))
        .accessibilityAction { box.open(todo) }
        .accessibilityAction(named: Text(todo.done == nil ? "C’est fait" : "Remettre à faire")) { box.check(todo, todo.done == nil) }
        .accessibilityActions { if todo.done == nil { Button(AppModel.briefs) { app.copyBrief(todo) } } }
    }
}

/// Au-dessus de la réponse : ce que cette discussion me demande encore. Tout est à gauche, dans l'ordre où on lit : cocher, quoi, pour quand.
/// Pendant le tri, c'est ici que la tâche se règle : la barre du bas ne propose plus de la noter ni de la ranger, et les touches s'écrivent à côté de ce qu'elles font.
struct TodoBar: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var list: [Todo]

    var body: some View {
        // Répondre suffit souvent : c'est celle-là qu'on propose de cocher.
        let sorted = box.sortingTodo, todo = sorted ?? list.first(where: box.isAnswered) ?? list[0]
        // Pendant qu'on écrit, les lettres sont du texte.
        let hasKeys = sorted != nil && app.writingIn != box.openKey
        ViewThatFits(in: .horizontal) {
            if box.isAnswered(todo) { line(todo, "Tu as répondu, c’est fait ?", hasKeys).fixedSize() }
            line(todo, box.isAnswered(todo) ? "C’est fait ?" : nil, hasKeys)
        }
        .id(todo.id)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 4).padding(.trailing, 12).frame(height: 38).background(Theme.fill, in: .rect(cornerRadius: 12, style: .continuous)).padding(.horizontal, 16).padding(.top, 8).frame(maxWidth: 1000)
        .accessibilityElement(children: .contain)
    }

    private func line(_ todo: Todo, _ question: String?, _ hasKeys: Bool) -> some View {
        HStack(spacing: 6) {
            TodoTick(box: box, todo: todo, question: question, key: hasKeys ? "E" : nil)
            // Pendant le tri, « Laisser » dit déjà « pas encore ».
            if question != nil, box.sorting == nil { pill(nil, Text("Pas encore"), help: "Garder la tâche") { box.keep(todo) } }
            else {
                let help = todo.reminder?.landed == true ? "Plus tard" : todo.moment == nil ? "Choisir un jour" : "Changer le jour"
                pill("clock", (question == nil ? todoWhen(box, todo) : nil) ?? Text(question == nil ? "Choisir un jour" : "Plus tard"), help: help, key: hasKeys ? "T" : nil) { app.deciding = todo }
                    // Les deux minutes sont passées : la remettre à un autre jour est le geste qui aide.
                    .overlay { if hasKeys, box.sorting?.sprint?.isOver == true, !SprintOver.isWriting(box) { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.primary.opacity(0.75), lineWidth: 1.5).allowsHitTesting(false) } }
            }
            if list.count > 1 { Text("+ \(plural(list.count - 1, "autre"))").font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize().padding(.leading, 4).tip(list.filter { $0.id != todo.id }.map(\.title).joined(separator: "\n")) }
        }
    }
    private func pill(_ symbol: String?, _ text: Text, help: String, key: String? = nil, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11.5, weight: .medium)) }
                text.font(.pli(12.5, 600))
                if let key { Text(key).font(.pli(11.5, 650)).foregroundStyle(Theme.muted).padding(.leading, 2) }
            }.lineLimit(1).fixedSize().padding(.horizontal, 9).frame(height: 26).background(Theme.background, in: .rect(cornerRadius: 8, style: .continuous)).contentShape(.rect)
        }.buttonStyle(.pliTouch(8)).tip(key.map { "\(help) (\($0))" } ?? help).accessibilityLabel(help).accessibilityValue(text)
    }
}

/// La case et ce qu'elle coche, d'un seul tenant : on vise la phrase autant que le rond.
private struct TodoTick: View {
    var box: Mailbox
    var todo: Todo
    var question: String?
    var key: String?
    @State private var over = false
    @State private var leaving = false

    var body: some View {
        let closes = box.sorting != nil && box.closes(todo)
        Button(action: check) {
            HStack(spacing: 10) {
                CheckDisc(on: leaving, over: over, size: 18)
                Text(todo.title).font(.pli(13, 600)).lineLimit(1)
                if let question { Text(question).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize() }
                if let key { Text(key).font(.pli(11.5, 650)).foregroundStyle(Theme.muted).padding(.leading, -2) }
            }.padding(.horizontal, 8).frame(height: 28).contentShape(.rect)
        }
        .buttonStyle(.pliTouch(8)).pointed { over = $0 }
        .tip("\(todo.title)\nC’est fait\(closes ? " : cocher, et archiver la discussion" : "")\(key.map { " (\($0))" } ?? "")")
        .accessibilityLabel("C’est fait").accessibilityValue(todo.title + (question.map { ". \($0)" } ?? "")).accessibilityHint(closes ? "Archive aussi la discussion" : "")
    }
    private func check() {
        guard !leaving else { return }
        withAnimation(.easeOut(duration: 0.12)) { leaving = true }
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            box.finish(todo)
            leaving = false
        }
    }
}
