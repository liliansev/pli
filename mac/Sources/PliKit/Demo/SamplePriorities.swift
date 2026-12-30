import Foundation

extension Mailbox {
    /// Trois exemples au premier lancement. Ils se cochent et se modifient comme les autres.
    func addSamplePriorities() {
        guard me.demo, todos.isEmpty else { return }
        let now = clock(), today = Calendar.current.startOfDay(for: now)
        var examples = [
            Todo(title: "Préparer le devis pour Sofia", due: today, message: "", thread: "", who: "", made: now),
            Todo(title: "Réserver les canoës pour le week-end", due: Calendar.current.date(byAdding: .day, value: 1, to: today),
                 message: "", thread: "", who: "", made: now)
        ]
        if let row = shown.first(where: { $0.subject == "Déclaration de TVA" && mine.wrote($0.last) }) {
            let mail = row.last
            var chase = Todo(title: "Confirmer la date du prélèvement", message: mail.id, thread: mail.threadId, who: row.title, made: mail.date)
            chase.plan(now, row.threads, unlessAnswered: true, now: mail.date)
            chase.reminder?.landed = true
            examples.append(chase)
        }
        todos = examples
        rebuild()
    }
}
