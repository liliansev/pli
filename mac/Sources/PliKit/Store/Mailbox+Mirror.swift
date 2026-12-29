import Foundation

/// Mes tâches, recopiées dans une autre app. Pli reste le chef : ce qu'on efface là-bas reste ici.
/// C'est aussi par là que mes appareils se les passent : une copie écrite par le Pli d'un autre appareil devient une tâche ici.
/// Un rappel que j'écris moi-même dans cette liste aussi.
extension Mailbox {
    /// Branche la copie, ou l'arrête. `afresh` : on vient de la demander, les copies effacées autrefois reviennent.
    public func mirror(in next: (any TodoMirror)?, afresh: Bool = false) {
        mirrorTask?.cancel()
        (mirror, mirrorTrouble) = (next, nil)
        mirrorsAfresh = afresh
        matchSoon()
    }
    /// Quelque chose a changé d'un côté ou de l'autre. Plusieurs changements de suite n'en font qu'un.
    public func matchSoon() {
        guard mirror != nil, !isClosed else { return }
        mirrorTask?.cancel()
        mirrorTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { await self?.matchTodos() }
        }
    }

    /// Tout de suite, et rendu une fois fait : l'app va s'endormir, ou vient d'être réveillée.
    public func matchNow() async {
        guard mirror != nil, !isClosed else { return }
        mirrorTask?.cancel()
        mirrorTask = Task { await matchTodos() }
        // Un changement arrivé entre-temps a pu en relancer une autre.
        while let task = mirrorTask { await task.value; if mirrorTask == task { break } }
    }

    private func mirrorFailed(_ error: any Error) {
        guard case MirrorError.noList = error else { mirrorTrouble = error as? MirrorError == .noAccess ? .noAccess : .unwritable; return }
        // La liste a été effacée là-bas : la recréer irait contre ce geste.
        preferences.copiesTodos = false
        mirror = nil
        mirrorTrouble = .noList
        show("La liste « Pli » n’est plus dans Rappels : la copie est arrêtée, tes tâches restent ici.")
    }
    /// Une copie qui n'a pas encore sa tâche ici.
    private typealias Stranger = (slip: Slip, id: UUID, trail: TodoTrail)
    /// Les copies d'un autre appareil et les rappels écrits à la main, encore à faire, dont je n'ai pas la tâche.
    private func strangers(_ slips: [Slip], in box: UInt32) -> [Stranger] {
        let torn = preferences.tornCopies.map(Self.torn), (ids, mine) = (Set(torn.map(\.id)), Set(todos.map(\.id) + torn.compactMap(\.todo))), known = Set(todos.compactMap { $0.copy?.id })
        return slips.compactMap { slip in
            guard !slip.isDone, let id = slip.todo ?? (slip.isByHand ? slip.born : nil), !mine.contains(id), !ids.contains(slip.id), !known.contains(slip.id), !slip.title.trimmed.isEmpty,
                  let trail = slip.isByHand ? TodoTrail(box: box, at: slip.time) : TodoLink.trail(slip.note), trail.box == box, trail.gone == nil else { return nil }
            return (slip, id, trail)
        }
    }

    func matchTodos() async {
        guard let mirror, !isClosed else { return }
        let slips: [Slip]
        do { slips = try await mirror.slips(known: todos.compactMap { $0.copy?.id } + preferences.tornCopies.map(Self.torn).map(\.id)) } catch {
            if self.mirror === mirror, !isClosed, !Task.isCancelled { mirrorFailed(error) }
            return
        }
        guard self.mirror === mirror, !isClosed, !Task.isCancelled else { return }
        let box = TodoTrail.box(me.email), now = clock()
        // Leur e-mail d'abord : sans lui, la tâche n'aurait ni discussion à ouvrir, ni annonce. Hors ligne, elle vient quand même.
        let unknown = Set(strangers(slips, in: box).flatMap(\.trail.threads)).filter { summaries[$0] == nil }.subtracting(askedThreads)
        if !unknown.isEmpty {
            let started = epoch
            meet(await library.take(ThreadSummary.self, from: .summaries, Array(unknown)).values)
            let missing = unknown.filter { summaries[$0] == nil }
            if !missing.isEmpty, let read = try? await loader.summaries(Array(missing), .reading) { receive(read, since: started) }
            guard self.mirror === mirror, !isClosed, !Task.isCancelled else { return }
            askedThreads.formUnion(unknown)
            // Les copies ont pu changer pendant ce temps.
            return await matchTodos()
        }

        // Rien n'attend plus d'ici à la fin : ce qu'on écrit là-bas est noté ici dans le même geste, jamais en double.
        let named = Dictionary(slips.map { ($0.id, $0) }) { first, _ in first }
        func isGone(_ slip: Slip) -> Bool { TodoLink.trail(slip.note)?.gone != nil }
        let linked = Dictionary(slips.compactMap { slip in isGone(slip) ? nil : slip.todo.map { ($0, slip) } }) { first, _ in first }
        var isRefused = false
        func write(_ slip: Slip) -> Slip? {
            do { var one = slip; one.id = try mirror.write(slip, note: slip.note); return one } catch { isRefused = true; return nil }
        }
        func erase(_ id: String) -> Bool { do { try mirror.erase(id); return true } catch { isRefused = true; return false } }

        let arrived = strangers(slips, in: box)
        preferences.tornCopies = preferences.tornCopies.filter { text in
            let torn = Self.torn(text)
            guard var slip = named[torn.id] ?? torn.todo.flatMap({ linked[$0] }) else { return false }
            // Suivie ailleurs : effacée sans un mot, elle resterait à faire là-bas.
            guard var trail = TodoLink.trail(slip.note), trail.isShared else { return !erase(slip.id) }
            trail.gone = now
            (slip.note, slip.isDone) = (TodoLink.put(trail, in: slip.note), true)
            return write(slip) == nil
        }
        // L'autre appareil a eu un mois pour l'apprendre.
        for slip in slips { if let gone = TodoLink.trail(slip.note)?.gone, gone < now.addingTimeInterval(-30 * 86_400) { _ = erase(slip.id) } }

        let before = todos, new = adopt(arrived, erase)
        var past: [Todo] = []
        let kept = (todos + new).compactMap { todo -> Todo? in
            var next = todo
            let known = todo.copy.flatMap { copy in named[copy.id] ?? (copy.isGone || linked[todo.id] != nil ? nil : slips.first { $0.todo == todo.id }) }
            // Retirée sur l'autre appareil : ici aussi, sauf si on l'y a remise. Dans les deux cas, le mot a servi.
            let isRemoved = known.map(isGone) == true
            if isRemoved, let known { _ = erase(known.id) }
            guard let there = isRemoved ? linked[todo.id] : known ?? linked[todo.id] else {
                if isRemoved { return nil }
                if todo.copy != nil, !mirrorsAfresh { next.copy?.isGone = true; return next }
                next.copy = nil
                // Ce qui est déjà fait n'a rien à y faire.
                guard todo.done == nil else { return next }
                let new = Slip(id: "", todo: todo.id, title: todo.title, due: todo.due, isDone: false, note: TodoLink.put(todo.repeats, of: todo.id, in: "\(todo.who)\n\(TodoLink.text(todo.id, TodoTrail(todo, box: box)))".trimmed))
                next.copy = write(new).map { Todo.Copy($0, mine: todo.mark) }
                return next
            }
            let old = TodoLink.trail(there.note)
            var both = todo.matched(with: there)
            next.title = both.title
            next.move(to: both.due)
            // Changée sur l'autre appareil, sa cadence change ici, sauf si j'y ai touché aussi.
            let turns = TodoLink.cadence(there.note)
            if todo.isFree, old != nil, turns?.code != todo.copy?.turns, todo.repeats?.code == todo.copy?.turns { next.repeats = turns }
            if next.due == nil { next.repeats = nil }
            // Cochée là-bas, une tâche qui se répète repart. Déjà repartie d'ici, c'était la même fois : celle qui est faite en garde la trace.
            var isTurned = false
            if both.isDone, todo.done == nil, next.repeats != nil {
                if todo.due != todo.copy?.due, before.contains(where: { $0.done != nil && $0.isFree && $0.made == todo.made && $0.due == todo.copy?.due }) { isTurned = true } else if let one = next.turn(now: now) { isTurned = true; past.append(one) }
                if isTurned { (both.isDone, both.due) = (false, next.due) }
            }
            if both.isDone != (todo.done != nil) { next.set(done: both.isDone ? now : nil, held(todo), now: now) }
            // L'heure n'existe que dans l'adresse : Rappels ne garde que le jour.
            let isMine = isTurned || todo.mark != nil && todo.mark != todo.copy?.mine
            if let at = old?.at, !isMine, at != todo.copy?.at || next.reminder == nil && next.due != todo.due { next.set(at: at, threads: old?.threads ?? todo.origin, now: now) }
            // Réglée là-bas, après coup : c'est à cette heure-là qu'il faut prévenir.
            let isTimed = todo.isFree && !isMine && there.time != nil && there.time != todo.copy?.time
            if isTimed, let time = there.time { next.set(at: time, threads: [], now: now) }
            var trail = TodoTrail(next, box: box)
            // Une heure passée ici, ou un sujet inconnu ici, vaut toujours ailleurs : sans changement de ma part, la note garde les siens.
            trail.at = isMine || isTimed ? trail.at ?? old?.at : old?.at ?? trail.at
            trail.threads = Array(((old?.threads ?? []) + trail.threads).unique.prefix(4))
            let came = arrived.first { $0.id == todo.id }
            // Écrite à la main, l'autre appareil a pu la prendre au même moment que moi : on fait comme s'il la suivait.
            trail.isShared = old?.isShared == true || came != nil || todo.id == there.born
            // Une heure changée ici se dit aussi là-bas, sinon Rappels sonnerait à l'ancienne.
            if todo.isFree, isMine, there.time != nil { both.time = both.due == nil ? nil : trail.at }
            // Écrite à la main, elle reçoit son adresse sous ce que j'y avais noté.
            both.note = came?.slip.isByHand == true ? "\(there.note)\n\(TodoLink.text(todo.id, trail))".trimmed : TodoLink.put(trail, of: todo.id, in: there.note)
            both.note = TodoLink.put(next.repeats, of: todo.id, in: both.note)
            // Refusée, la copie garde ce qu'elle dit vraiment : la différence sera réécrite la prochaine fois.
            next.copy = Todo.Copy(both == there ? there : write(both) ?? there, mine: next.mark)
            return next
        }
        let next = kept + past
        mirrorsAfresh = false
        let trouble: MirrorTrouble? = isRefused ? .unwritable : nil
        if trouble != mirrorTrouble { mirrorTrouble = trouble }
        guard next != before else { return }
        // Sans passer par `todos` : cet écho n'a pas à relancer une comparaison.
        preferences.todos[me.email] = next.isEmpty ? nil : next
        rebuild()
    }

    /// Ces copies deviennent des tâches. La même demande notée des deux côtés avant de se connaître n'en fait qu'une, sous le même nom partout.
    private func adopt(_ arrived: [Stranger], _ erase: (String) -> Bool) -> [Todo] {
        var new: [Todo] = []
        for (slip, id, trail) in arrived where !(todos + new).contains(where: { $0.id == id }) {
            let isFree = trail.threads.isEmpty, twin = isFree ? nil : todos.first { $0.message == trail.message && $0.done == nil }
            if let twin, let copy = twin.copy, !copy.isGone {
                // Chaque appareil a la sienne : tous deux gardent celle qui vient en premier.
                guard id.uuidString < twin.id.uuidString else { continue }
                _ = erase(copy.id)
            }
            let who = isFree ? "" : slip.note.split(separator: "\n").first.map(String.init).flatMap { TodoLink.find($0) == nil ? $0.trimmed : nil } ?? slip.title.trimmed
            var todo = Todo(id: id, title: slip.title.trimmed, message: trail.message, thread: trail.threads.first ?? "", who: who, made: clock())
            todo.due = slip.due
            if let at = trail.at { todo.set(at: at, threads: trail.threads, now: clock()) }
            if isFree, slip.due != nil { todo.repeats = TodoLink.cadence(slip.note) }
            todo.copy = Todo.Copy(slip, mine: todo.mark)
            // Une date choisie ici, et pas là-bas, compte toujours.
            if let twin, slip.due == nil, let due = twin.due { (todo.due, todo.reminder) = (due, twin.reminder); todo.reminder?.id = id }
            if let twin { preferences.todos[me.email]?.removeAll { $0.id == twin.id } }
            new.append(todo)
            // L'accueil ne redemande pas ce qui est déjà noté.
            if !isFree, preferences.settled[me.email]?[trail.message] == nil { mark(trail.message, settled: true) }
        }
        return new
    }

    /// La tâche s'en va d'ici : sa copie aussi, à la reprise si la copie est arrêtée.
    func tear(_ todo: Todo) { if let copy = todo.copy, !copy.isGone { preferences.tornCopies.append("\(copy.id)|\(todo.id.uuidString)") } }
    /// Le nom de la copie, et celui de sa tâche : iCloud change parfois le premier.
    private static func torn(_ text: String) -> (id: String, todo: UUID?) { let parts = text.split(separator: "|", maxSplits: 1); return (parts.first.map(String.init) ?? "", parts.count > 1 ? UUID(uuidString: String(parts[1])) : nil) }
    /// Elle revient. Sa copie déjà effacée sera refaite.
    func untorn(_ todo: Todo) -> Todo {
        guard let copy = todo.copy, !copy.isGone else { return todo }
        var next = todo
        if preferences.tornCopies.contains(where: { Self.torn($0).id == copy.id }) { preferences.tornCopies.removeAll { Self.torn($0).id == copy.id } } else { next.copy = nil }
        return next
    }
}

/// Pourquoi la copie ne suit plus.
public enum MirrorTrouble: Sendable { case noAccess, noList, unwritable }
