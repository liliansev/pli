import Foundation

/// Mes tâches, recopiées dans une autre app. Pli reste le chef : ce qu'on efface là-bas reste ici.
extension Mailbox {
    /// Branche la copie, ou l'arrête. `afresh` : on vient de la demander, les copies effacées autrefois reviennent.
    public func mirror(in next: (any TodoMirror)?, afresh: Bool = false) {
        mirrorTask?.cancel()
        (mirror, mirrorTrouble) = (next, nil)
        if afresh, todos.contains(where: { $0.copy?.isGone == true }) { todos = todos.map { var one = $0; if one.copy?.isGone == true { one.copy = nil }; return one } }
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

    func matchTodos() async {
        guard let mirror, !isClosed else { return }
        let slips: [Slip]
        do { slips = try await mirror.slips(known: todos.compactMap { $0.copy?.id } + preferences.tornCopies) } catch {
            guard self.mirror === mirror, !isClosed, !Task.isCancelled else { return }
            guard case MirrorError.noList = error else { mirrorTrouble = error as? MirrorError == .noAccess ? .noAccess : .unwritable; return }
            // La liste a été effacée là-bas : la recréer irait contre ce geste.
            preferences.copiesTodos = false
            self.mirror = nil
            mirrorTrouble = .noList
            return show("La liste « Pli » n’est plus dans Rappels : la copie est arrêtée, tes tâches restent ici.")
        }
        // Rien n'attend plus d'ici à la fin : ce qu'on écrit là-bas est noté ici dans le même geste, jamais en double.
        guard self.mirror === mirror, !isClosed, !Task.isCancelled else { return }
        let named = Dictionary(slips.map { ($0.id, $0) }) { first, _ in first }
        let linked = Dictionary(slips.compactMap { slip in slip.todo.map { ($0, slip) } }) { first, _ in first }
        var isRefused = false
        func write(_ slip: Slip, _ todo: Todo) -> String? {
            do { return try mirror.write(slip, note: "\(todo.who)\n\(TodoLink.text(todo.id))") } catch { isRefused = true; return nil }
        }

        preferences.tornCopies = preferences.tornCopies.filter { id in
            guard named[id] != nil else { return false }
            do { try mirror.erase(id); return false } catch { isRefused = true; return true }
        }
        let next = todos.map { todo in
            var next = todo
            guard let there = todo.copy.flatMap({ named[$0.id] }) ?? linked[todo.id] else {
                if todo.copy != nil { next.copy?.isGone = true; return next }
                // Ce qui est déjà fait n'a rien à y faire.
                guard todo.done == nil else { return todo }
                let new = Slip(id: "", todo: todo.id, title: todo.title, due: todo.due, isDone: false)
                if let id = write(new, todo) { next.copy = Todo.Copy(id: id, title: todo.title, due: todo.due, isDone: false) }
                return next
            }
            let both = todo.matched(with: there)
            (next.title, next.due) = (both.title, both.due)
            if both.isDone != (todo.done != nil) { next.done = both.isDone ? clock() : nil }
            // Refusée, la copie garde ce qu'elle dit vraiment : la différence sera réécrite la prochaine fois.
            let told = both == there ? there : write(both, todo).map { var one = both; one.id = $0; return one } ?? there
            next.copy = Todo.Copy(id: told.id, title: told.title, due: told.due, isDone: told.isDone)
            return next
        }
        let trouble: MirrorTrouble? = isRefused ? .unwritable : nil
        if trouble != mirrorTrouble { mirrorTrouble = trouble }
        guard next != todos else { return }
        // Sans passer par `todos` : cet écho n'a pas à relancer une comparaison.
        preferences.todos[me.email] = next.isEmpty ? nil : next
        rebuild()
    }

    /// La tâche s'en va d'ici : sa copie aussi, à la reprise si la copie est arrêtée.
    func tear(_ todo: Todo) { if let copy = todo.copy, !copy.isGone { preferences.tornCopies.append(copy.id) } }
    /// Elle revient. Sa copie déjà effacée sera refaite.
    func untorn(_ todo: Todo) -> Todo {
        guard let copy = todo.copy, !copy.isGone else { return todo }
        var next = todo
        if preferences.tornCopies.contains(copy.id) { preferences.tornCopies.removeAll { $0 == copy.id } } else { next.copy = nil }
        return next
    }
}

/// Pourquoi la copie ne suit plus.
public enum MirrorTrouble: Sendable { case noAccess, noList, unwritable }
