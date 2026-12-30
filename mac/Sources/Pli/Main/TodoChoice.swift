import PliKit
import SwiftUI

extension ReminderTime {
    /// Remise à un autre jour, une tâche qui se répète garde son heure.
    static func choices(now: Date, waits: Bool = false, again: Cadence?) -> [Choice] {
        choices(now: now, waits: waits).map { one in
            guard !["Ce matin", "Ce soir"].contains(one.title), let date = again?.moment(on: one.date) else { return one }
            var next = one
            next.date = date
            return next
        }
    }
}

/// Un jour dans le mois, puis une heure.
struct MomentPicker: View {
    @Binding var day: VacationCalendar
    @Binding var hour: Int
    var now: Date
    var isShort = false
    var choose: (Date?) -> Void

    static func at(_ day: Date, _ hour: Int) -> Date? { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day) }
    private func hours(_ day: Date) -> [Int] { ReminderTime.hours.filter { Self.at(day, $0).map { $0 > now } == true } }

    var body: some View {
        VStack(spacing: 8) {
            DayGrid(day: $day, isShort: isShort) { hours($0).isEmpty } choose: { date in
                // Le jour cliqué, pas celui que la vue connaît encore : elle n'est pas redessinée à cet instant.
                let open = hours(date), time = open.contains(hour) ? hour : open[0]
                hour = time
                choose(Self.at(date, time))
            }
            Segments("Heure", selection: $hour, (day.start.map(hours) ?? ReminderTime.hours).map { ("\($0) h", $0) })
        }.onChange(of: hour) { _, hour in if let day = day.start { choose(Self.at(day, hour)) } }
    }
}

/// Une tâche déjà notée n'est plus à écrire : on la remet à un autre jour, on la coche, ou on la supprime. Un seul choix, rien à enregistrer.
struct TodoChoice: View {
    var box: Mailbox
    var todo: Todo
    var close: () -> Void
    /// La ligne visée, au clavier ou à la souris : une seule à la fois, comme dans un menu.
    @State private var aimed: String
    @State private var picking = false
    @State private var moment: Date?
    @State private var day: VacationCalendar
    @State private var hour = 9
    @FocusState private var hasKeys: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    private let draft: Mailbox.TodoDraft?
    private let dates: [ReminderTime.Choice]

    init(box: Mailbox, todo: Todo, close: @escaping () -> Void) {
        (self.box, self.todo, self.close) = (box, todo, close)
        let now = box.clock(), draft = box.savedTodo(todo), waits = draft?.waits == true
        // Sa date d'aujourd'hui n'est pas un autre jour.
        let dates = ReminderTime.choices(now: now, waits: waits, again: todo.repeats).filter { $0.date != todo.moment }, usual = waits ? "Dans 3 jours" : "Demain"
        (self.draft, self.dates) = (draft, dates)
        _aimed = State(initialValue: (dates.first { $0.title == usual } ?? dates.last)?.title ?? "Autre jour…")
        _day = State(initialValue: VacationCalendar(day: nil, now: now))
    }

    private struct Line: Identifiable {
        var id: String
        var symbol: String
        var detail: String?
        var key: String?
        var isRed = false
        var run: () -> Void
    }
    private var days: [Line] {
        let symbols = ["Ce matin": "sunrise", "Ce soir": "moon", "Demain": "sun.max", "Dans 3 jours": "hourglass", "Lundi": "calendar"]
        return dates.map { one in
            Line(id: one.title, symbol: symbols[one.title] ?? "calendar", detail: one.title == "Demain" ? Dates.timeOf(one.date) : Dates.brief(one.date, now: box.now)) { close(); box.replan(todo, one.date) }
        } + [Line(id: "Autre jour…", symbol: "calendar.badge.plus") { picking = true }]
    }
    private var ends: [Line] {
        let detail = box.leaving(with: todo).isEmpty ? nil : "et archiver"
        return [Line(id: "C’est fait", symbol: "checkmark.circle", detail: detail, key: "E") { close(); box.settle(todo) },
                Line(id: "Supprimer la tâche", symbol: "trash", detail: detail, key: "⌫", isRed: true) { close(); box.settle(todo, removing: true) }]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(todo.title).font(.pli(17, 700)).lineLimit(2).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    about?.font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                CloseButton(close: close)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
            if picking {
                ViewThatFits(in: .vertical) { month(false); month(true); ScrollView { month(true) } }
            } else {
                Text(outcome).font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 20).padding(.bottom, 6)
                VStack(spacing: 1) { ForEach(days, content: row) }.padding(.horizontal, 10).accessibilityElement(children: .contain).accessibilityLabel("Replanifier")
                Theme.border.frame(height: 1).padding(.horizontal, 20).padding(.vertical, 8)
                VStack(spacing: 1) { ForEach(ends, content: row) }.padding(.horizontal, 10).padding(.bottom, 12)
            }
        }
        .frame(width: 380)
        .holdsKeys($hasKeys)
        .onKeyPress(phases: [.down, .repeat], action: press)
        .goesBack(picking) { picking = false }
        // Cochée ou effacée ailleurs entre-temps : il n'y a plus rien à décider.
        .onChange(of: box.todos.contains { $0.id == todo.id && $0.done == nil }) { _, isOpen in if !isOpen { close() } }
        .animation(still ? nil : .easeOut(duration: 0.12), value: picking)
        .task(id: picking) {
            // Dans le mois, c'est lui qui tient le clavier.
            for _ in 0..<12 where !Task.isCancelled && !picking && !hasKeys { hasKeys = true; try? await Task.sleep(for: .milliseconds(30)) }
        }
    }

    /// De qui, et pour quand elle était prévue.
    private var about: Text? {
        if todo.isFree { return todoAgain(todo, todoWhen(box, todo)) }
        let subject = draft.map { stripSubjectPrefix($0.message.subject) } ?? "", who = Text(subject.isEmpty ? todo.who : "\(todo.who) · \(subject)")
        return todoWhen(box, todo).map { $0 + Text(" · ") + who } ?? who
    }
    /// Une relance ne revient que sans réponse.
    private var ifSilent: String { draft?.waits == true && todo.reminder?.unlessAnswered != false ? ", si personne n’a répondu" : "" }
    private var outcome: String {
        guard let draft else { return "Replanifier" }
        return draft.threads.contains(where: \.inInbox) ? "Replanifier : l’e-mail quitte Inbox et revient ce jour-là\(ifSilent)." : "Replanifier : l’e-mail revient dans Inbox ce jour-là\(ifSilent)."
    }

    private func row(_ line: Line) -> some View {
        Button(action: line.run) {
            HStack(spacing: 11) {
                Image(systemName: line.symbol).font(.system(size: 13.5, weight: .medium)).frame(width: 20).foregroundStyle(line.isRed ? Theme.destructive : Theme.primary)
                Text(line.id).font(.pli(13.5, 600)).foregroundStyle(line.isRed ? Theme.destructive : Theme.foreground)
                if line.key != nil, let detail = line.detail { Text(detail).font(.pli(13)).foregroundStyle(Theme.muted).padding(.leading, -6) }
                Spacer(minLength: 8)
                if let key = line.key { KeyHint(key) } else if let detail = line.detail { Text(detail).font(.pli(13)).monospacedDigit().foregroundStyle(Theme.muted) }
            }
            .lineLimit(1).padding(.horizontal, 10).frame(height: 36)
            .background(aimed == line.id ? Theme.fill : .clear, in: .rect(cornerRadius: 9, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).focusable(false).pointed { if $0 { aimed = line.id } }
        .accessibilityLabel(line.id).accessibilityValue(line.detail ?? "")
    }

    private func month(_ isShort: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MomentPicker(day: $day, hour: $hour, now: box.now, isShort: isShort) { moment = $0 }
            Text(moment.map { "\(draft == nil ? "À faire" : "L’e-mail revient dans Inbox") \(Dates.moment($0, now: box.now))\(ifSilent)." } ?? "Choisis un jour.").font(.pli(12.5)).foregroundStyle(Theme.muted)
            HStack(spacing: 10) {
                Button("Retour") { picking = false }.buttonStyle(.pli)
                Spacer(minLength: 0)
                Button { if let moment { close(); box.replan(todo, moment) } } label: { HStack(spacing: 7) { Text("Replanifier"); Text("↩").font(.pli(11.5, 650)).opacity(0.75) } }
                    .buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).disabled(moment == nil).accessibilityLabel("Replanifier")
            }
        }.padding(.horizontal, 20).padding(.bottom, 18)
    }

    /* --- Au clavier --- */

    private func press(_ press: KeyPress) -> KeyPress.Result {
        guard !picking, press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        let all = days + ends
        switch press.key {
        case .upArrow, .downArrow:
            let at = all.firstIndex { $0.id == aimed } ?? 0
            aimed = all[min(max(at + (press.key == .downArrow ? 1 : -1), 0), all.count - 1)].id
            if let line = all.first(where: { $0.id == aimed }) { announce([line.id, line.detail].compactMap { $0 }.joined(separator: ", ")) }
        // Une touche restée enfoncée ne choisit pas à notre place.
        case _ where press.phase == .repeat: return .ignored
        case .return: all.first { $0.id == aimed }?.run()
        // La touche ⌫ d'un Mac envoie 7F, pas le caractère que SwiftUI nomme « delete ».
        case .delete, .deleteForward, KeyEquivalent("\u{7f}"): ends[1].run()
        default:
            guard press.characters.lowercased() == "e" else { return .ignored }
            ends[0].run()
        }
        return .handled
    }
}
