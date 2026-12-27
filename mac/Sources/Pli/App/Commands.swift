import PliKit
import SwiftUI

/// Un menu ne suit ce qui change dans l'app que si une vue le dessine.
private struct Live<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View { content() }
}

struct PliCommands: Commands {
    var app: AppModel
    private let look = Look.shared
    @AppStorage("showsSidebar") private var showsSidebar = true

    private var box: Mailbox? { app.box }
    /// Une fenêtre d'écriture ou de lecture devant : les actions de tri ne la concernent pas.
    private var list: [Conversation] { app.isFront && !app.isCovered && !app.showsFilters && app.question == nil ? box?.selected ?? [] : [] }

    /// ⌘Z revient d'abord sur ce qu'on tape, puis sur la dernière action.
    private var typing: UndoManager? { (NSApp.keyWindow?.firstResponder as? NSTextView).flatMap { $0.isEditable ? $0.undoManager : nil } }

    var body: some Commands {
        CommandGroup(replacing: .newItem) { Live {
            Button("Nouveau message") { app.compose() }.keyboardShortcut("n").disabled(box == nil)
            Button("Relever le courrier") { Task { await box?.sync(); await box?.refresh() } }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(box == nil)
        } }
        CommandGroup(replacing: .undoRedo) { Live {
            Button(box?.undoTitle.map { "Annuler : \($0)" } ?? "Annuler") {
                if let typing, typing.canUndo { typing.undo() } else { box?.undoLast() }
            }.keyboardShortcut("z")
            Button("Rétablir") { typing?.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
        } }
        CommandGroup(after: .textEditing) { Live {
            Button("Rechercher") { app.showMain(); app.search() }.keyboardShortcut("f").disabled(box == nil)
        } }
        CommandGroup(before: .toolbar) { Live {
            let split = app.session.preferences.splitsInbox
            Button("Retour") { app.goBack() }.keyboardShortcut("[").disabled(box == nil || !app.isFront)
            Button("Avancer") { app.goForward() }.keyboardShortcut("]").disabled(box == nil || !app.isFront)
            Divider()
            Button("Accueil") { app.showMain(); box?.goHome() }.keyboardShortcut("h", modifiers: [.command, .shift]).disabled(box == nil)
            ForEach(Folder.allCases, id: \.self) { folder in
                // Le carnet, les rappels et les tâches sont arrivés après : les autres gardent leur chiffre.
                let digit = Folder.allCases.filter { ![.contacts, .reminders, .todos].contains($0) }.firstIndex(of: folder).map { $0 + 1 } ?? 9
                Button(split && folder == .inbox ? Shelf.people.title : folder.title) { app.showMain(); box?.setView(folder.rawValue) }
                    .keyboardShortcut(folder == .reminders || folder == .todos ? nil : KeyboardShortcut(KeyEquivalent(Character(String(digit))))).disabled(box == nil)
            }
            if split {
                Button(Shelf.news.title) { app.showMain(); box?.setView("INBOX", .news) }.keyboardShortcut("8").disabled(box == nil)
                ForEach(app.session.preferences.inboxShelves.dropFirst(2), id: \.self) { shelf in
                    Button(shelf.title) { app.showMain(); box?.setView("INBOX", shelf) }.disabled(box == nil)
                }
            }
            if let box, !box.views.isEmpty {
                Divider()
                ForEach(box.views) { view in Button(view.name) { app.showMain(); box.setView(view.id) } }
            }
            Divider()
            Button("Filtres") {
                app.showMain()
                if let box, box.isHome { box.setView(Folder.inbox.rawValue) } else if app.isSingle { box?.close() }
                app.showsFilters = true
            }.keyboardShortcut("f", modifiers: [.command, .option]).disabled(box?.canFilter != true)
            Button("Nouvelle vue…") {
                app.showMain()
                if let box, box.canCreateViewFromList { app.newView(box.draftView) } else { app.newView() }
            }.keyboardShortcut("n", modifiers: [.command, .option]).disabled(box == nil)
            Divider()
            Picker("Liste des discussions", selection: Binding { look.density } set: { look.density = $0 }) { ForEach(Density.allCases) { Text($0.title).tag($0) } }
            Picker("Thème", selection: Binding { look.theme } set: { look.theme = $0 }) { ForEach(ThemeChoice.allCases) { Text($0.title).tag($0) } }
            Divider()
            Button("Agrandir le texte") { look.step(1) }.keyboardShortcut("+")
            Button("Réduire le texte") { look.step(-1) }.keyboardShortcut("-")
            Button("Taille normale") { look.textSize = 14 }.keyboardShortcut("0")
            Divider()
            Button((app.isNarrow ? app.showsDrawer : showsSidebar) ? "Masquer la barre latérale" : "Afficher la barre latérale") { app.toggleSidebar() }.keyboardShortcut("s", modifiers: [.command, .control]).disabled(box == nil)
            Divider()
        } }
        CommandMenu("Discussion") { Live {
            let rows = list
            let canSort = !rows.isEmpty && box?.isElsewhere == false
            Button(box?.sorting == nil ? "Faire le tri" : "Quitter le tri") { if box?.sorting == nil { app.showMain(); app.sort() } else { box?.stopSorting() } }
                .keyboardShortcut("t", modifiers: [.command, .shift]).disabled(box == nil)
            let one = rows.count == 1 ? rows.first : nil, runs = box?.sorting?.sprint?.isOver == false
            Button(runs ? "Arrêter le compteur" : "Régler en 2 minutes") { app.showMain(); app.sprint(one) }
                .keyboardShortcut("2", modifiers: [.command, .control]).disabled(app.isCovered || (box?.sorting == nil ? one.map { box?.isSortable($0) != true } ?? true : box?.sorting?.at == nil))
            Button("Newsletters et notifications…") { app.showMain(); app.clean(.clutter) }.disabled(box == nil)
            Button("Repartir à neuf…") { app.showMain(); app.clean(.fresh) }.disabled(box == nil)
            Button("Tes records…") { app.showMain(); app.showRecords() }.disabled(box == nil || !app.session.preferences.keepsRecords)
            Divider()
            Button("Répondre") { app.focusReply += 1 }.keyboardShortcut("r").disabled(!canSort || rows.count > 1)
            Button("Transférer le dernier message") {
                if let last = box?.timeline.last(where: { $0.message != nil })?.message { app.compose(forward: last) }
            }.keyboardShortcut("f", modifiers: [.command, .shift]).disabled(!canSort || rows.count > 1)
            Divider()
            let threads = rows.flatMap { box?.scope($0) ?? [] }
            let disabled = !canSort || threads.isEmpty
            Button("Archiver") { box?.dismiss(list, .archive) }.keyboardShortcut("a", modifiers: [.command, .control]).disabled(disabled || !threads.contains(where: \.inInbox))
            Button("Me le rappeler…") { app.remind(list) }.keyboardShortcut("r", modifiers: [.command, .control]).disabled(!canSort)
            Button("À faire…") { if let one = list.first { app.plan(one) } }.keyboardShortcut("t", modifiers: [.command, .control]).disabled(!canSort || rows.count > 1)
            Button("Libellés…") { app.label(list) }.keyboardShortcut("l").disabled(disabled)
            Button(threads.contains(where: \.isUnread) ? "Marquer comme lu" : "Marquer comme non lu") {
                box?.toggleRead(list)
            }.keyboardShortcut("u", modifiers: [.command, .shift]).disabled(disabled)
            Button("Signaler comme spam") { box?.dismiss(list, .spam) }.keyboardShortcut("j", modifiers: [.command, .shift]).disabled(disabled)
            Divider()
            Button("Mettre à la corbeille") {
                // ⌘⌫ dans un champ efface la ligne, comme partout sur le Mac. La discussion n'y est pour rien.
                if NSApp.currentEvent?.type == .keyDown, let field = NSApp.keyWindow?.firstResponder as? NSTextView, field.isEditable { field.deleteToBeginningOfLine(nil) }
                else { box?.dismiss(list, .trash) }
            }.keyboardShortcut(.delete).disabled(disabled)
            Button("Supprimer définitivement…") { app.askDestroy(list) }.disabled(threads.isEmpty || box?.isElsewhere != true)
            Divider()
            Button("Discussion précédente") { box?.step(-1) }.keyboardShortcut(.upArrow, modifiers: [.command, .option]).disabled(box == nil || app.isCovered)
            Button("Discussion suivante") { box?.step(1) }.keyboardShortcut(.downArrow, modifiers: [.command, .option]).disabled(box == nil || app.isCovered)
            Divider()
            Button(app.panel == .files ? "Masquer les pièces jointes" : "Afficher les pièces jointes") { app.toggle(.files) }.keyboardShortcut("i", modifiers: [.command, .shift]).disabled(box?.openKey == nil || app.isCovered)
            Button(app.panel == .info ? "Masquer les infos" : "Afficher les infos") { app.toggle(.info) }.keyboardShortcut("i").disabled(box?.openKey == nil || app.isCovered)
        } }
        CommandGroup(replacing: .help) { Live {
            Button("Raccourcis clavier") { app.showMain(); app.showsShortcuts = true }
                .keyboardShortcut("/", modifiers: .command, localization: .custom).disabled(box == nil)
        } }
    }
}
