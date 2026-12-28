import AppKit
import PliKit
import SwiftUI

/// La ligne que la souris éclaire. Les touches s'y appliquent sans qu'on ait à cliquer, et rien d'autre ne s'éclaire : ce qu'on voit est ce qui sera touché.
@MainActor @Observable final class Pointer {
    enum Row: Hashable { case talk(String), waiting(String), todo(UUID), draft(String), contact(String) }
    private(set) var row: Row?
    /// La personne de l'accueil à qui on veut répondre.
    var answering: String?
    /// Où était la souris quand le clavier a pris la main : tant qu'elle n'a pas bougé, une ligne qui glisse dessous ne s'éclaire pas.
    @ObservationIgnored private var parked: CGPoint?
    /// Où elle était la dernière fois qu'une ligne l'a sentie passer.
    @ObservationIgnored private var felt: CGPoint?
    /// Où elle était quand la ligne éclairée est partie toute seule. macOS ne dit pas toujours laquelle a glissé à sa place.
    @ObservationIgnored private var handed: CGPoint?
    /// Partie d'elle-même, pas sous une touche : l'écran a peut-être changé, ou la liste défilé.
    @ObservationIgnored private var slipped = false
    @ObservationIgnored private var rolled = false
    @ObservationIgnored private var present: [Row: Int] = [:]
    /// La vue qu'on lit, et celle où la ligne s'est éclairée.
    @ObservationIgnored var stage: () -> String = { "" }
    @ObservationIgnored private var litIn = ""
    /// Le dessin de la ligne éclairée : il dit si elle est encore à l'écran.
    @ObservationIgnored fileprivate var seen: (row: Row, view: () -> NSView?)?
    static var place: () -> CGPoint = { NSEvent.mouseLocation }

    func enter(_ next: Row) {
        let here = Self.place()
        guard parked != here else { return }
        (parked, handed, felt, litIn, rolled) = (nil, nil, here, stage(), false)
        if row != next { row = next }
    }
    /// Si la souris n'a pas bougé, c'est la ligne qui s'en va, pas elle.
    func leave(_ old: Row) { if row == old { hand(to: nil, when: felt == Self.place()); slipped = true } }
    func appear(_ row: Row) { present[row, default: 0] += 1 }
    func vanish(_ row: Row) {
        leave(row)
        if let count = present[row], count > 1 { present[row] = count - 1 } else { present[row] = nil }
    }
    /// Le clavier passe d'une ligne à l'autre : plus rien n'est éclairé.
    func park() { (row, parked, handed) = (nil, Self.place(), nil) }
    /// La ligne visée est partie : la suivante, glissée à sa place, s'éclaire à son tour.
    func hand(to next: Row?, when still: Bool = true) { (row, handed, slipped) = (next, still ? Self.place() : nil, false) }
    /// La souris a bougé depuis : c'est à elle de dire où elle est.
    func settle() { if let handed, handed != Self.place() { (row, self.handed) = (nil, nil) } }

    func roll() { rolled = true }

    enum Aim { case row(Row), open, nothing }
    /// Ce qu'une touche vise. Une ligne partie de sous la souris ne laisse pas la touche tomber sur l'e-mail ouvert.
    func aim() -> Aim {
        // Avec VoiceOver, la souris est souvent oubliée quelque part : c'est la ligne lue qui compte.
        if NSWorkspace.shared.isVoiceOverEnabled { return .open }
        settle()
        // On a fait défiler, une discussion a pris la place de la liste, ou une autre liste la sienne : il n'y a plus de ligne à viser.
        if slipped, rolled || present.isEmpty || litIn != stage() { (handed, slipped) = (nil, false) }
        if let row, isHidden(row) { self.row = nil }
        if let row, handed == nil || present[row] != nil { return .row(row) }
        return handed == nil ? .open : .nothing
    }
    /// Sortie de l'écran en faisant défiler, sans que la souris bouge : on ne touche pas ce qu'on ne voit plus.
    private func isHidden(_ row: Row) -> Bool {
        guard let seen, seen.row == row, let view = seen.view(), view.window != nil else { return false }
        return view.onScreen.isEmpty
    }
}

extension View {
    /// Une ligne qui s'éclaire sous la souris, et que les touches visent alors.
    func lights(_ row: Pointer.Row) -> some View { modifier(Lit(row: row)) }
    /// Son fond, sur l'accueil. La personne ouverte en a un en permanence (`always`) : un voile de plus dit laquelle les touches visent.
    func litGround(_ isLit: Bool, radius: CGFloat, always: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(.primary.opacity(isLit ? 0.05 : 0), in: shape).background(isLit || always ? Theme.fill : .clear, in: shape)
    }
}

private struct Lit: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.cover) private var cover
    let row: Pointer.Row
    @State private var inside = false
    func body(content: Content) -> some View {
        // En continu : après les flèches, un petit mouvement dans la même ligne suffit à la rallumer.
        content.onContinuousHover { phase in
            if case .active = phase { inside = true; if cover?.isBehind != true { app.pointer.enter(row) } }
            else { inside = false; app.pointer.leave(row) }
        }
        .onChange(of: cover?.isBehind == true) { _, behind in if behind { app.pointer.leave(row) } else if inside { app.pointer.enter(row) } }
        .onChange(of: row) { old, new in
            app.pointer.vanish(old); app.pointer.appear(new)
            if inside, cover?.isBehind != true { app.pointer.enter(new) }
        }
        .onAppear { app.pointer.appear(row) }.onDisappear { app.pointer.vanish(row) }
        .background { LitMark(pointer: app.pointer, row: row) }
    }
}
/// Un repère invisible derrière la ligne éclairée, et elle seule.
private struct LitMark: View {
    var pointer: Pointer
    var row: Pointer.Row
    var body: some View { if pointer.row == row { Mark(pointer: pointer, row: row).allowsHitTesting(false).accessibilityHidden(true) } }

    private struct Mark: NSViewRepresentable {
        var pointer: Pointer
        var row: Pointer.Row
        func makeNSView(context: Context) -> NSView { NSView() }
        func updateNSView(_ view: NSView, context: Context) { pointer.seen = (row, { [weak view] in view }) }
    }
}

/// Les gestes du clavier sur la ligne éclairée. Avant tout le monde : le clavier peut être dans la discussion, la barre latérale ou un e-mail mis en page.
@MainActor enum RowKeys {
    enum Gesture { case archive, trash, spam, plan, later, label, toggleRead, unread, answer }

    static func install(_ app: AppModel) {
        app.pointer.stage = { [weak app] in app?.box.map { "\($0.isHome) \($0.isSearching) \($0.view) \($0.shelf)" } ?? "" }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in MainActor.assumeIsolated { takes(event, app) } ? nil : event }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .scrollWheel]) { event in
            let rolls = event.type == .scrollWheel
            MainActor.assumeIsolated { if rolls { app.pointer.roll() } else { app.pointer.settle() } }
            return event
        }
    }

    private static func takes(_ event: NSEvent, _ app: AppModel) -> Bool {
        guard let box = app.box, let window = event.window, window.identifier?.rawValue == "main", window.attachedSheet == nil,
              app.isFront, !app.isCovered, !app.showsFilters, app.question == nil, box.sorting == nil else { return false }
        // Dans un champ, les lettres sont du texte.
        if let field = window.firstResponder as? NSTextView, field.isEditable { return false }
        if moves(event) { app.pointer.park(); return false }
        guard let gesture = gesture(event) else { return false }
        // Plusieurs lignes choisies : c'est d'elles qu'il s'agit.
        guard box.selection.count < 2, box.pickedDrafts.count < 2 else { return false }
        let row: Pointer.Row
        switch app.pointer.aim() {
        case .row(let lit): row = lit
        case .open: return false
        case .nothing: return true
        }
        // Un bouton que Tab a atteint garde sa touche.
        if event.keyCode == 36, NSApp.isFullKeyboardAccessEnabled, !(window.firstResponder is NSTableView) { return false }
        if !event.isARepeat { app.run(gesture, on: row, in: box) }
        return true
    }

    /// Les touches qui passent d'une ligne à l'autre : le clavier prend la main.
    private static func moves(_ event: NSEvent) -> Bool {
        if [115, 116, 119, 121, 125, 126].contains(event.keyCode) { return true }
        let flags = event.modifierFlags.intersection([.command, .control, .option]), letter = event.charactersIgnoringModifiers?.lowercased()
        return flags.isEmpty && (letter == "j" || letter == "k") || flags == .command && letter == "a"
    }

    private static func gesture(_ event: NSEvent) -> Gesture? {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift]), letter = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let isDelete = event.keyCode == 51 || event.keyCode == 117
        switch flags {
        case [], .shift:
            if isDelete { return .trash }
            // « # » se tape avec une autre touche selon le clavier : c'est le caractère écrit qui compte.
            if event.characters == "#" { return .trash }
            return switch letter { case "e": .archive; case "t": .plan; case "b": .later; case "l": .label; case "m": .toggleRead; case "u": .unread; case "r", "\r", "\u{3}": .answer; default: nil }
        case .command:
            if isDelete { return .trash }
            return switch letter { case "l": .label; case "r": .answer; default: nil }
        case [.command, .control]:
            return switch letter { case "a": .archive; case "t": .plan; case "r": .later; default: nil }
        case [.command, .shift]:
            return switch letter { case "u": .toggleRead; case "j": .spam; default: nil }
        default: return nil
        }
    }
}

extension AppModel {
    /// Ce geste, sur cette ligne et pas sur l'e-mail ouvert. Un geste qu'elle ne connaît pas ne fait rien.
    func run(_ gesture: RowKeys.Gesture, on row: Pointer.Row, in box: Mailbox) {
        // Ouverte, la ligne laisse sa place à la suivante, qui s'ouvre. Au bout de la liste, c'est la précédente : rien n'est sous la souris, la touche vise l'e-mail ouvert.
        let isOpen = if case .talk(let key) = row { box.selection.contains(key) } else if case .draft(let id) = row { box.pickedDrafts.contains(id) } else { false }
        let line = line(of: row, in: box), spot = line().firstIndex(of: row)
        switch row {
        case .talk(let key): if let one = box.shown.first(where: { $0.key == key }) { run(gesture, on: one, in: box) }
        case .waiting(let id): if let item = (box.home.answers + box.home.chases).first(where: { $0.id == id }) { run(gesture, on: item, in: box) }
        case .todo(let id): if let todo = box.todos.first(where: { $0.id == id }) { run(gesture, on: todo, in: box) }
        case .draft(let id): if let draft = box.shownDrafts.first(where: { $0.id == id }) { run(gesture, on: draft, in: box) }
        case .contact(let id): if let contact = box.listedContacts.first(where: { $0.id == id }) { run(gesture, on: contact, in: box) }
        }
        let left = line()
        guard let spot, !left.contains(row) else { return }
        let next = left.indices.contains(spot) ? left[spot] : nil
        pointer.hand(to: next, when: next != nil || !isOpen)
    }
    /// Les lignes parmi lesquelles se trouve celle-ci, dans l'ordre de l'écran.
    private func line(of row: Pointer.Row, in box: Mailbox) -> () -> [Pointer.Row] {
        switch row {
        case .talk: return { box.shown.map { .talk($0.key) } }
        case .waiting(let id):
            let isAnswer = box.home.answers.contains { $0.id == id }
            return { (isAnswer ? box.home.answers : box.home.chases).map { .waiting($0.id) } }
        case .todo: return { (box.isHome ? box.urgentTodos : box.todoGroups.flatMap(\.todos)).map { .todo($0.id) } }
        case .draft: return { box.shownDrafts.map { .draft($0.id) } }
        case .contact: return { box.listedContacts.map { .contact($0.id) } }
        }
    }

    private func run(_ gesture: RowKeys.Gesture, on one: Conversation, in box: Mailbox) {
        // Dans la corbeille et les spams, ces gestes n'existent pas.
        guard !box.isElsewhere else { return }
        switch gesture {
        // Ouverte, on voit bien laquelle s'en va. Sinon, le message dit son nom.
        case .archive: box.dismiss([one], .archive, named: box.openKey != one.key)
        case .trash: box.dismiss([one], .trash, named: box.openKey != one.key)
        case .spam: box.dismiss([one], .spam, named: box.openKey != one.key)
        case .plan: plan([one])
        case .later: plan([one], dated: true)
        case .label: label([one])
        case .toggleRead: box.toggleRead([one])
        case .unread: box.markUnread([one])
        case .answer: answer { box.open(one.key) }
        }
    }
    private func run(_ gesture: RowKeys.Gesture, on item: Home.Item, in box: Mailbox) {
        switch gesture {
        case .archive: box.dismiss(item, .archive)
        case .trash: box.dismiss(item, .trash)
        case .spam: box.dismiss(item, .spam)
        case .plan: plan(item)
        case .later: if item.todo != nil { plan(item) } else { plan([item.conversation], message: item.message, dated: true) }
        case .label: labelling = LabelRequest(threads: item.threads)
        case .toggleRead: box.toggleRead(item)
        case .unread: box.markUnread(item)
        case .answer: pointer.answering = item.id
        }
    }
    private func run(_ gesture: RowKeys.Gesture, on todo: Todo, in box: Mailbox) {
        switch gesture {
        case .archive, .plan: box.check(todo, todo.done == nil)
        case .later: if todo.done == nil { deciding = todo }
        case .trash: box.remove(todo)
        case .answer: if todo.isFree { show(todo) } else { answer { box.open(todo) } }
        case .spam, .label, .toggleRead, .unread: break
        }
    }
    private func run(_ gesture: RowKeys.Gesture, on draft: DraftSummary, in box: Mailbox) {
        switch gesture {
        case .trash: askDiscard([draft])
        case .answer: answer { box.pickedDrafts = [draft.id] }
        default: break
        }
    }
    /// Une personne : le geste porte sur tous nos échanges, comme dans son menu.
    private func run(_ gesture: RowKeys.Gesture, on contact: Contact, in box: Mailbox) {
        switch gesture {
        case .archive: Task { await box.archiveAll(contact) }
        case .trash: askTrash(contact)
        case .label: label(contact)
        case .toggleRead where contact.unread > 0: Task { await box.markAllRead(contact) }
        case .toggleRead, .unread: Task { await box.markUnread(contact) }
        case .answer: answer { box.open(contact.id) }
        case .plan, .later, .spam:
            guard let one = box.current, one.key == contact.id else { return box.say("Ouvre d’abord ce contact.") }
            run(gesture, on: one, in: box)
        }
    }

    /// Une relance est déjà notée : on lui choisit un autre jour.
    func plan(_ item: Home.Item) { if let todo = item.todo { deciding = todo } else { plan([item.conversation], message: item.message) } }
    /// Ouvre, puis donne le clavier à la réponse : son champ n'existe qu'une fois la discussion en place.
    func answer(_ open: () -> Void) {
        open()
        Task { try? await Task.sleep(for: .milliseconds(120)); focusReply += 1 }
    }
}
