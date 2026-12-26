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
        guard preferences.keepsRecords, sorting.id != forgottenSorting else { return }
        let old = journal
        // Un message arrivé juste après n'enlève rien : Inbox était bien vide.
        let wasClear = old.sitting(sorting.id).map { $0.isClear && $0.count == sorting.steps.count } == true
        var next = old
        next.note(.init(id: sorting.id, date: sorting.began, count: sorting.steps.count, quick: sorting.steps.count(where: \.isQuick), seconds: sorting.spent, isClear: wasClear || sorting.id == self.sorting?.id && isSortingClear))
        if next != old { journal = next }
    }
    func noteReply() { if preferences.keepsRecords { journal.noteReply(clock()) } }
    /// Le tri en cours s'oublie aussi : sinon il reviendrait au geste suivant.
    public func clearJournal() {
        (forgottenSorting, lastSorting) = (sorting?.id, nil)
        journal = Journal()
    }
}
