import Foundation

/// Un morceau de la liste « À faire », lue comme un agenda : ce qui est en retard, puis chaque jour qui vient.
public struct TodoDay: Identifiable, Hashable, Sendable {
    public enum When: Hashable, Sendable { case late, today, undated, day(Date), later }
    public var when: When
    public var todos: [Todo]
    /// « Demain », « Jeudi ».
    public var title: String
    /// Le jour en toutes lettres, à côté : « mardi 29 décembre ». Vide : le titre suffit.
    public var detail = ""
    public var id: When { when }
    /// Le titre dit déjà le jour : une ligne n'a plus que son heure à donner.
    public var isSingle: Bool { switch when { case .today, .day: true; case .late, .undated, .later: false } }

    /// Les six jours qui viennent ont chacun leur titre. Au-delà, un seul groupe : une ligne y dit son jour.
    static func list(_ todos: [Todo], now: Date, _ calendar: Calendar = .current, group: (Todo) -> TodoGroup) -> [TodoDay] {
        let today = calendar.startOfDay(for: now), end = calendar.date(byAdding: .day, value: 7, to: today) ?? today
        func place(_ todo: Todo) -> When {
            switch group(todo) {
            case .late: return .late
            case .today: return .today
            case .undated: return .undated
            case .later: return todo.moment.flatMap { $0 < end ? .day(calendar.startOfDay(for: $0)) : nil } ?? .later
            }
        }
        var order: [When] = [], held: [When: [Todo]] = [:]
        for todo in todos { let when = place(todo); if held[when] == nil { order.append(when) }; held[when, default: []].append(todo) }
        return order.map { when in
            let name = Self.name(when, today: today, calendar)
            return TodoDay(when: when, todos: held[when] ?? [], title: name.title, detail: name.detail)
        }
    }
    private static func name(_ when: When, today: Date, _ calendar: Calendar) -> (title: String, detail: String) {
        switch when {
        case .late: return (TodoGroup.late.title, "")
        case .today: return (TodoGroup.today.title, Dates.fullDay(today))
        case .undated: return (TodoGroup.undated.title, "")
        case .later: return (TodoGroup.later.title, "")
        case .day(let day):
            if calendar.date(byAdding: .day, value: 1, to: today) == day { return ("Demain", Dates.fullDay(day)) }
            let name = Dates.weekdayName(day)
            return (name.prefix(1).uppercased() + name.dropFirst(), Dates.plainDay(day))
        }
    }
}

extension Mailbox {
    /// La liste jour par jour. Un jour sans rien ne se montre pas.
    public var todoDays: [TodoDay] { TodoDay.list(openTodos, now: now, group: group) }
    /// Cochées depuis ce matin.
    public var doneToday: Int { todos.count { $0.done.map { Calendar.current.isDate($0, inSameDayAs: now) } == true } }

    /// Un autre jour pour plusieurs tâches d'un coup. Leurs e-mails quittent Inbox et reviennent ce jour-là. « Annuler » défait le tout.
    public func replan(_ list: [Todo], _ moment: Date) {
        let list = list.compactMap { one in todos.first { $0.id == one.id && $0.done == nil } }
        guard list.count > 1 else { return list.forEach { replan($0, moment) } }
        let drafts = isElsewhere ? [] : list.compactMap { todo -> TodoDraft? in
            guard !todo.isFree, var draft = savedTodo(todo) else { return nil }
            draft.waits = todo.reminder?.unlessAnswered ?? draft.waits
            return draft
        }
        // Celles que j'ai écrites, ou dont l'e-mail n'est pas sur cet appareil : seule leur date change.
        let mailed = Set(drafts.map(\.message.id)), alone = list.filter { $0.isFree || !mailed.contains($0.message) }, ids = Set(alone.map(\.id)), now = clock()
        if !alone.isEmpty {
            todos = todos.map { one in
                guard ids.contains(one.id) else { return one }
                var next = one
                next.plan(moment, unlessAnswered: one.reminder?.unlessAnswered == true, now: now)
                if next.moment != one.moment { next.heard = now }
                return next
            }
            rebuild()
        }
        let last = notice?.id
        addTodos(drafts, due: moment, unlessAnswered: true)
        let mails = notice?.id == last ? nil : undoSteps.last { $0.notice == notice?.id }
        show("\(list.count) tâches à faire \(Dates.moment(moment, now: now))") { [weak self] in
            mails?.run()
            guard let self, !alone.isEmpty else { return }
            // Une copie a pu naître ou changer entre-temps : on garde ce qu'elle dit maintenant.
            todos = todos.map { one in
                guard var back = alone.first(where: { $0.id == one.id }) else { return one }
                back.copy = one.copy
                return back
            }
            rebuild()
        }
    }
}
