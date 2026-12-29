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
        // En verre, comme « Filtrer » : pas de fond ici, c'est celui du système qu'on voit.
        .scrollBounceBehavior(.basedOnSize).presentationDetents([.height(height)]).presentationDragIndicator(.visible)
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
    @State private var isSaved = false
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
                .font(.pli(17, 650)).lineLimit(1...4).focused($writing).submitLabel(.done).accessibilityLabel("Ce qu’il y a à faire")
            MomentChoice(box: box, moment: $moment, waits: draft.waits) { isTouched = true; writing = false }
            Text(outcome).font(.pli(14)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            if draft.waits, moment != nil { Toggle("Seulement si personne ne répond", isOn: Binding { onlySilence } set: { (onlySilence, isTouched) = ($0, true) }).font(.pli(15)).tint(Theme.primary) }
            VStack(spacing: 10) {
                if isHere {
                    Button("Enregistrer et archiver") { save(archives: true) }.buttonStyle(.pli(.strong, wide: true))
                    Button("Enregistrer") { save(archives: false) }.buttonStyle(.pli(.glass, wide: true))
                } else { Button("Enregistrer") { save(archives: false) }.buttonStyle(.pli(.strong, wide: true)) }
            }.disabled(!canSave).padding(.top, 4)
        }
        // Refermée d'un geste, ce qu'on avait changé se retrouve à la prochaine ouverture.
        .onAppear {
            guard let plan = app.plans[draft.message.id] else { return }
            (title, onlySilence, isTouched) = (plan.title, plan.onlySilence, true)
            // Un moment passé depuis ne se propose plus.
            if plan.moment.map({ $0 > box.clock() }) != false { moment = plan.moment }
        }
        .onDisappear { app.plans[draft.message.id] = isTouched && !isSaved ? .init(title: title, moment: moment, onlySilence: onlySilence) : nil }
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
        isSaved = true
        dismiss()
        // Rangée depuis sa discussion : on revient à la liste.
        if archives, !app.isSorting, app.opened != nil, app.opened == conversation?.key { app.opened = nil; box.close() }
        box.addTodo(draft, title: title, due: moment, unlessAnswered: onlySilence, archives: archives)
    }
}

/// Une tâche que j'écris moi-même, posée sur le clavier. Une phrase suffit : la date s'y lit. La même feuille sert à la corriger.
private struct OwnTodo: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    var todo: Todo?
    @State private var title: String
    @State private var moment: Date?
    @State private var marks: [Range<String.Index>] = []
    @State private var cadence: Cadence?
    /// Un jour choisi du doigt l'emporte sur celui que dit la phrase.
    @State private var isPicked: Bool
    @State private var isSilent = false
    @State private var writing: Bool
    @State private var showsDate = false
    /// Combien viennent d'être notées sans refermer la feuille.
    @State private var added = 0

    init(box: Mailbox, todo: Todo?) {
        (self.box, self.todo) = (box, todo)
        _title = State(initialValue: todo?.title ?? "")
        _moment = State(initialValue: todo?.moment)
        _cadence = State(initialValue: todo?.repeats)
        _isPicked = State(initialValue: todo != nil)
        _writing = State(initialValue: todo == nil)
    }
    private var canSave: Bool { !title.allSatisfy(\.isWhitespace) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TodoField(text: Binding { title } set: { write($0) }, marks: marks, isWriting: $writing, onReturn: save)
                .background(alignment: .topLeading) { if title.isEmpty { Text(added == 0 ? "Ce qu’il y a à faire" : "C’est noté. Autre chose ?").font(.pli(17, 600)).foregroundStyle(Theme.muted).accessibilityHidden(true) } }
            HStack(spacing: 10) {
                Button { writing = false; showsDate = true } label: { day }.buttonStyle(.press).accessibilityLabel(moment.map { "\($0 == Calendar.current.startOfDay(for: $0) ? Dates.fullDay($0) : Dates.moment($0, now: box.now))\(cadence.map { ", \($0.name)" } ?? ""). Changer" } ?? "Choisir un jour")
                if let todo { Button { dismiss(); box.remove(todo) } label: { round("trash", ink: Theme.destructive, paper: Theme.frost) }.buttonStyle(.press).accessibilityLabel("Supprimer la tâche") }
                Spacer(minLength: 0)
                Button(action: save) { round(todo == nil ? "arrow.up" : "checkmark", ink: Theme.onSignal, paper: Theme.signal) }.buttonStyle(.press).disabled(!canSave).opacity(canSave ? 1 : Theme.off).accessibilityLabel(todo == nil ? "Ajouter la tâche" : "Enregistrer")
            }
            if isSilent, moment != nil { Text("Les notifications de Pli sont coupées sur cet iPhone : rien ne sonnera.").font(.pli(14)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .sensoryFeedback(.success, trigger: added)
        .sheet(isPresented: $showsDate, onDismiss: { writing = true }) { DateSheet(box: box, moment: moment, todo: todo, cadence: $cadence, onPick: pick).modifier(Dress()) }
        .onAppear { if todo == nil, title.isEmpty, !app.jotting.isEmpty { takeUp() } }
        // Refermée d'un geste, une phrase commencée se retrouve à la prochaine ouverture, avec le jour qu'on lui avait choisi.
        .onDisappear { if let todo { keep(todo) } else { (app.jotting, app.jottedDay) = canSave ? (title, isPicked ? (moment, cadence) : nil) : ("", nil) } }
        .task { isSilent = await app.alerts.isRefused() }
        // Cochée ou effacée ailleurs entre-temps : il n'y a plus rien à corriger.
        .onChange(of: todo.map { todo in box.todos.contains { $0.id == todo.id && $0.done == nil } }) { _, isOpen in if isOpen == false { dismiss() } }
    }
    @ViewBuilder private var day: some View {
        if let moment {
            let isPast = moment <= box.now, name = isPast ? Dates.dueDay(moment, now: box.now) : Dates.dayTime(moment, now: box.now)
            HStack(spacing: 7) { Image(systemName: cadence == nil ? "calendar" : "repeat").font(.system(size: 14, weight: .semibold)); Text(name.prefix(1).uppercased() + name.dropFirst()).font(.pli(15, 600)).monospacedDigit().lineLimit(1) }
                .foregroundStyle(isPast ? Theme.destructive : Theme.primary).padding(.horizontal, 14).frame(minHeight: 40).background(Theme.frost, in: .capsule).frame(minHeight: 44).contentShape(.rect)
        } else { round("calendar", ink: Theme.foreground, paper: Theme.frost) }
    }
    private func round(_ symbol: String, ink: Color, paper: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(ink).frame(width: 40, height: 40).background(paper, in: .circle).frame(width: 44, height: 44).contentShape(.circle)
    }
    /// Choisi du doigt : « tous les lundis », encore dans la phrase, dirait autre chose. « Sans date » : « demain » n'en était pas une, la phrase reste entière.
    private func pick(_ date: Date?) {
        if date != nil, !marks.isEmpty { title = TodoPhrase(title, now: box.clock(), repeats: true).title }
        (moment, marks, isPicked) = (date, [], true)
    }
    private func takeUp() {
        guard let day = app.jottedDay, day.moment.map({ $0 > box.clock() }) != false else { return write(app.jotting) }
        (title, moment, cadence, isPicked) = (app.jotting, day.moment, day.cadence, true)
    }
    /// « Appeler Karim demain à 14h » : le jour et l'heure se choisissent tout seuls.
    private func write(_ next: String) {
        guard next != title else { return }
        title = next
        if todo == nil { app.jotting = next }
        guard !isPicked else { return }
        let said = TodoPhrase(next, now: box.clock(), repeats: true)
        (moment, marks, cadence) = (said.moment, said.marks, said.cadence)
    }
    private func save() {
        guard canSave else { return dismiss() }
        // Elle s'écrit en se refermant.
        guard todo == nil else { return dismiss() }
        box.writeTodo(title: marks.isEmpty ? title : TodoPhrase(title, now: box.clock(), repeats: true).title, due: moment, repeats: cadence)
        // Une idée en amène une autre : la feuille reste prête.
        (title, moment, marks, cadence, isPicked, added) = ("", nil, [], nil, false, added + 1)
        app.jotting = ""
        AccessibilityNotification.Announcement("C’est noté").post()
    }
    /// Par le bouton ou d'un geste, une correction tient. Changée sur le Mac pendant que la feuille était ouverte : seul ce que j'ai touché ici s'écrit.
    private func keep(_ todo: Todo) {
        guard canSave, title != todo.title || moment != todo.moment || cadence != todo.repeats, let now = box.todos.first(where: { $0.id == todo.id }) else { return }
        box.writeTodo(now, title: title == todo.title ? now.title : title, due: moment == todo.moment ? now.moment : moment, repeats: cadence == todo.repeats ? nil : .some(cadence))
    }
}

/// Une tâche déjà notée n'est plus à écrire : on la remet à un autre jour, on la coche, ou on la supprime.
private struct TodoChoice: View {
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    var todo: Todo
    @State private var picking = false

    var body: some View {
        let draft = box.savedTodo(todo), waits = draft?.waits == true, archives = !box.leaving(with: todo).isEmpty
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(todo.title).font(.pli(17, 700)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                todoDetail(box, todo)?.font(.pli(14)).foregroundStyle(Theme.muted)
            }
            VStack(spacing: 12) {
                SheetCard {
                    ForEach(ReminderTime.choices(now: box.clock(), waits: waits).filter { $0.date != todo.moment }) { one in
                        line(one.title, "calendar", detail: Dates.brief(one.date, now: box.now)) { dismiss(); box.replan(todo, one.date) }
                        SheetRule()
                    }
                    line("Autre jour", "calendar.badge.plus") { picking = true }
                }
                SheetCard {
                    line("C’est fait", "checkmark.circle", detail: archives ? "et archiver" : nil) { dismiss(); box.settle(todo) }
                    SheetRule()
                    line("Supprimer la tâche", "trash", detail: archives ? "et archiver" : nil, ink: Theme.destructive) { dismiss(); box.settle(todo, removing: true) }
                }
            }
        }
        .sheet(isPresented: $picking) { DateSheet(box: box, moment: todo.moment.flatMap { $0 > box.now ? $0 : nil }, todo: todo, waits: waits, isFull: false) { if let date = $0 { dismiss(); box.replan(todo, date) } }.modifier(Dress()) }
        // Cochée ou effacée ailleurs entre-temps : il n'y a plus rien à décider.
        .onChange(of: box.todos.contains { $0.id == todo.id && $0.done == nil }) { _, isOpen in if !isOpen { dismiss() } }
    }
    private func line(_ title: String, _ symbol: String, detail: String? = nil, ink: Color? = nil, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { SheetLine(symbol: symbol, title: title, ink: ink) { if let detail { SheetValue(text: detail) } } }.buttonStyle(.row)
    }
}

/// Les moments proposés d'un geste, et le calendrier pour les autres.
private struct MomentChoice: View {
    var box: Mailbox
    @Binding var moment: Date?
    var waits: Bool
    var onPick: () -> Void
    @State private var picking = false

    var body: some View {
        let choices = ReminderTime.choices(now: box.clock(), waits: waits)
        let own = moment.flatMap { moment in choices.contains { $0.date == moment } ? nil : moment }
        Wrap(spacing: 7, lines: 0, stretches: false) {
            pill("Sans date", moment == nil) { pick(nil) }
            ForEach(choices) { choice in pill(choice.title, moment == choice.date) { pick(choice.date) } }
            pill(own.map { Dates.dayTime($0, now: box.now) } ?? "Autre jour", own != nil) { picking = true }
        }
        .sheet(isPresented: $picking) { DateSheet(box: box, moment: moment, waits: waits, isFull: false, onPick: pick).modifier(Dress()) }
    }
    private func pick(_ date: Date?) { moment = date; onPick() }
    private func pill(_ title: String, _ isOn: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Text(title).font(.pli(14, 600)).padding(.horizontal, 13).padding(.vertical, 4).frame(minHeight: 34).foregroundStyle(isOn ? Theme.onPrimary : Theme.foreground).background(isOn ? Theme.primary : Theme.frost, in: .capsule).padding(.vertical, 5).contentShape(.rect) }.buttonStyle(.press).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension Dates {
    /// Seul dans un bouton, « 23:30 » ne dit pas de quel jour.
    static func dayTime(_ date: Date, now: Date) -> String {
        let text = (Calendar.current.isDate(date, inSameDayAs: now) ? "aujourd’hui " : "") + brief(date, now: now)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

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
