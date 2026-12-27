import Foundation

/// Le journal du compte ouvert. Il se remplit tout seul, et ne se compare qu'à lui-même.
extension Mailbox {
    public internal(set) var journal: Journal {
        get { preferences.journals[me.email] ?? Journal() }
        set { preferences.journals[me.email] = newValue.isEmpty ? nil : newValue }
    }
    /// Le tri en cours, tel qu'il est maintenant. Une annulation le corrige.
    func noteSitting() { if let sorting { note(sorting) } }
    func note(_ sorting: Sorting) {
        guard preferences.countsWeek, sorting.id != forgottenSorting else { return }
        var next = journal
        next.note(.init(id: sorting.id, date: sorting.began, count: sorting.steps.count, seconds: sorting.spent))
        if next != journal { journal = next }
    }
    /// Le temps qu'il me faudrait pour tout trier, à mon rythme : « 6 min ».
    public var sortingTime: String? {
        guard preferences.countsWeek, toSort.count > 0, let pace = journal.pace else { return nil }
        return Sorting.span(Double(toSort.count) * pace)
    }
    func noteReply() { if preferences.countsWeek { journal.noteReply(clock()) } }
    /// Repart de zéro. Le tri en cours s'oublie aussi : sinon il reviendrait au geste suivant.
    public func clearJournal() {
        (forgottenSorting, lastSorting) = (sorting?.id, nil)
        journal = Journal()
    }
}
