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

    private var box: Mailbox? { app.box }
    /// Une fenêtre d'écriture ou de lecture devant : les actions de tri ne la concernent pas.
    /// Une carte où l'on écrit garde l'écran : on la finit ou on la ferme d'abord.
    private var isHeld: Bool { box == nil || app.holdsText }
    private var isListening: Bool { app.isFront && !app.isCovered && !app.showsFilters && app.question == nil }
    private var list: [Conversation] { isListening && !app.reach.isReading ? box?.selected ?? [] : [] }
    private var drafts: [DraftSummary] { isListening && !app.reach.isReading ? box?.pickedRows ?? [] : [] }

    /// ⌘Z revient d'abord sur ce qu'on tape, puis sur la dernière action.
    private var typing: UndoManager? { (NSApp.keyWindow?.firstResponder as? NSTextView).flatMap { $0.isEditable ? $0.undoManager : nil } }

    var body: some Commands {
        if app.session.isPresentation {
            CommandMenu("Démo") { Live {
                Button("Recevoir un message") { Task { await app.session.receiveExample() } }
                    .keyboardShortcut("m", modifiers: [.command, .shift]).disabled(box?.isConfirmed != true)
                Button("Recevoir un code") { Task { await app.session.receiveExample(code: true) } }
                    .disabled(box?.isConfirmed != true)
                Divider()
                Button("Réinitialiser la démo…") { app.restartDemo() }
                    .keyboardShortcut("r", modifiers: [.command, .shift]).disabled(isHeld || app.question != nil)
            } }
        }
        CommandGroup(after: .appInfo) { Live {
            if Updates.shared.isOn { Button(Updates.shared.isReady ? "Mettre à jour et relancer" : "Rechercher les mises à jour…") { Updates.shared.act() } }
        } }
        CommandGroup(replacing: .newItem) { Live {
            // Dans « À faire », ⌘N écrit une tâche. Une fenêtre d'écriture devant n'est pas concernée.
            let isTodo = app.isFront && app.writesTodo
            Button(isTodo ? "Nouvelle tâche" : "Nouveau message") { if isTodo { app.newTodo() } else { app.compose() } }.keyboardShortcut("n").disabled(box == nil)
            Button(isTodo ? "Nouveau message" : "Nouvelle tâche") { if isTodo { app.compose() } else { app.showMain(); app.newTodo() } }.keyboardShortcut("n", modifiers: [.control, .command]).disabled(isHeld)
            Button("Relever le courrier") { Task { await box?.sync(); await box?.refresh() } }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(box == nil)
        } }
        CommandGroup(after: .newItem) { Live {
            if let composition = app.composition {
                Divider()
                Button("Destinataires") { composition.focus(.to) }.keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Copie") { composition.focus(.cc) }.keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Copie cachée") { composition.focus(.bcc) }.keyboardShortcut("b", modifiers: [.command, .shift])
                Button("Objet") { composition.focus(.subject) }.keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Corps du message") { composition.focus(.body) }.keyboardShortcut("e", modifiers: [.command, .shift])
                Divider()
                Button("Joindre des fichiers…", action: composition.attach).keyboardShortcut("a", modifiers: [.command, .shift])
                Button("Garder le brouillon et fermer", action: composition.close).keyboardShortcut(".", modifiers: .command, localization: .custom)
                Button("Supprimer le brouillon…", action: composition.discard).keyboardShortcut(KeyEquivalent("\u{7f}"), modifiers: [.command, .shift])
            } else if isListening, let box, let key = box.openKey, !box.isDraftList, !app.reach.isReading {
                Divider()
                Button("Joindre des fichiers à la réponse…") {
                    Task { box.attach(await LocalFile.choose(for: key), key) }
                }.keyboardShortcut("a", modifiers: [.command, .shift])
            }
        } }
        CommandGroup(replacing: .printItem) { Live {
            let mail = app.printable
            Button(mail == nil || app.reading != nil ? "Imprimer l’e-mail…" : "Imprimer le dernier e-mail…") { if let mail, let box { Printer.show(mail, box) } }.keyboardShortcut("p").disabled(mail == nil)
        } }
        CommandGroup(replacing: .undoRedo) { Live {
            Button(box?.undoTitle.map { "Annuler : \($0)" } ?? "Annuler") {
                if let typing, typing.canUndo { typing.undo() } else { box?.undoLast() }
            }.keyboardShortcut("z")
            Button("Rétablir") { typing?.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
        } }
        CommandGroup(after: .textEditing) { Live {
            // Depuis un message qu'on écrit dans sa fenêtre, cette touche n'emmène pas ailleurs.
            Button("Rechercher ou agir…") { app.showMain(); app.palette = true }.keyboardShortcut("k").disabled(!isListening || isHeld || box?.sorting != nil)
            Button("Rechercher") { if !app.isInComposer { app.showMain(); app.search() } }.keyboardShortcut("f").disabled(isHeld)
        } }
        CommandGroup(before: .toolbar) { Live {
            let split = app.session.preferences.splitsInbox
            Button("Onglet suivant") { app.cycle(1) }.keyboardShortcut(.tab, modifiers: .control).disabled(!app.canCycle)
            Button("Onglet précédent") { app.cycle(-1) }.keyboardShortcut(.tab, modifiers: [.control, .shift]).disabled(!app.canCycle)
            Divider()
            Button("Retour") { app.goBack() }.keyboardShortcut("[").disabled(box == nil || !app.isFront)
            Button("Avancer") { app.goForward() }.keyboardShortcut("]").disabled(box == nil || !app.isFront)
            Divider()
            Button("Aujourd’hui") { app.showMain(); box?.goHome() }.keyboardShortcut("h", modifiers: [.command, .shift]).disabled(isHeld)
            ForEach(Folder.allCases, id: \.self) { folder in
                // Le carnet et les tâches sont arrivés après : les autres gardent leur chiffre.
                let digit = Folder.allCases.filter { ![.contacts, .todos].contains($0) }.firstIndex(of: folder).map { $0 + 1 } ?? 9
                Button(split && folder == .inbox ? Shelf.people.title : folder.title) { app.showMain(); box?.setView(folder.rawValue) }
                    .keyboardShortcut(folder == .todos ? KeyboardShortcut("t") : KeyboardShortcut(KeyEquivalent(Character(String(digit))))).disabled(isHeld)
            }
            if split {
                Button(Shelf.news.title) { app.showMain(); box?.setView("INBOX", .news) }.keyboardShortcut("8").disabled(isHeld)
                ForEach(app.session.preferences.inboxShelves.dropFirst(2), id: \.self) { shelf in
                    Button(shelf.title) { app.showMain(); box?.setView("INBOX", shelf) }.disabled(isHeld)
                }
            }
            if let box, !box.views.isEmpty {
                Divider()
                ForEach(box.views) { view in Button(view.name) { app.showMain(); box.setView(view.id) }.disabled(isHeld) }
            }
            Divider()
            Button("Filtres") {
                app.showMain()
                if let box, box.isHome { box.setView(Folder.inbox.rawValue) } else if app.isSingle { box?.close() }
                app.showsFilters = true
            }.keyboardShortcut("f", modifiers: [.command, .option]).disabled(isHeld || box?.canFilter != true)
            Button("Nouvelle vue…") {
                app.showMain()
                if let box, box.canCreateViewFromList { app.newView(box.draftView) } else { app.newView() }
            }.keyboardShortcut("n", modifiers: [.command, .option]).disabled(isHeld)
            Divider()
            Picker("Liste des discussions", selection: Binding { look.density } set: { look.density = $0 }) { ForEach(Density.allCases) { Text($0.title).tag($0) } }
            Picker("Thème", selection: Binding { look.theme } set: { look.theme = $0 }) { ForEach(ThemeChoice.allCases) { Text($0.title).tag($0) } }
            Divider()
            Button("Agrandir le texte") { look.step(1) }.keyboardShortcut("+")
            Button("Réduire le texte") { look.step(-1) }.keyboardShortcut("-")
            Button("Taille normale") { look.textSize = 14 }.keyboardShortcut("0")
            Divider()
            Button((app.isNarrow ? app.showsDrawer : app.hasSidebar) ? "Masquer la barre latérale" : "Afficher la barre latérale") { app.toggleSidebar() }.keyboardShortcut("s", modifiers: [.command, .control]).disabled(box == nil)
            Divider()
        } }
        CommandMenu("Discussion") { Live {
            let rows = list
            let canSort = !rows.isEmpty && box?.isElsewhere == false
            Button(box?.sorting == nil ? "Faire le tri" : "Quitter le tri") { if box?.sorting == nil { app.showMain(); app.sort() } else { box?.stopSorting() } }
                .keyboardShortcut("t", modifiers: [.command, .shift]).disabled(isHeld)
            Button("Faire le ménage…") { app.showMain(); app.clean(.clutter) }.disabled(isHeld)
            Button("Repartir à neuf…") { app.showMain(); app.clean(.fresh) }.disabled(isHeld)
            Divider()
            Button("Répondre") { app.focusReply += 1 }.keyboardShortcut("r").disabled(!canSort || rows.count > 1)
            Button("Écrire dans un nouveau sujet") { if let box { app.writeAnew(box) } }.keyboardShortcut("r", modifiers: [.option, .command]).disabled(!canSort || rows.count > 1 || box?.openKey == nil)
            Button("Transférer le dernier message") {
                if let last = box?.timeline.last(where: { $0.message != nil })?.message { app.compose(forward: last) }
            }.keyboardShortcut("f", modifiers: [.command, .shift]).disabled(!canSort || rows.count > 1)
            Divider()
            let threads = rows.flatMap { box?.scope($0) ?? [] }
            let disabled = !canSort || threads.isEmpty
            Button(list.count == 1 && box?.endsTodo(list[0]) == true ? "Archiver et cocher la tâche" : "Archiver") { app.dismiss(list, .archive) }.keyboardShortcut("a", modifiers: [.command, .control]).disabled(disabled || !threads.contains(where: \.inInbox) || box?.sortingTodo != nil)
            Button("À faire…") { app.plan(list) }.keyboardShortcut("t", modifiers: [.command, .control]).disabled(!canSort)
            Button("À faire plus tard…") { app.plan(list, dated: true) }.keyboardShortcut("r", modifiers: [.command, .control]).disabled(!canSort)
            Button("Libellés…") { app.label(list) }.keyboardShortcut("l").disabled(disabled)
            if let rule = app.ruleEntry(rows) { EntryList(groups: [[rule]]) }
            else { Button("Créer une règle…") {}.disabled(true) }
            Button(threads.contains(where: \.isUnread) ? "Marquer comme lu" : "Marquer comme non lu") {
                box?.toggleRead(list)
            }.keyboardShortcut("u", modifiers: [.command, .shift]).disabled(disabled)
            Button("Signaler comme spam") { app.dismiss(list, .spam) }.keyboardShortcut("j", modifiers: [.command, .shift]).disabled(disabled)
            Divider()
            Button(drafts.isEmpty ? "Mettre à la corbeille" : drafts.count > 1 ? "Supprimer les brouillons…" : "Supprimer le brouillon") {
                // ⌘⌫ dans un champ efface la ligne, comme partout sur le Mac. La discussion n'y est pour rien.
                if NSApp.currentEvent?.type == .keyDown, let field = NSApp.keyWindow?.firstResponder as? NSTextView, field.isEditable { field.deleteToBeginningOfLine(nil) }
                else if !drafts.isEmpty { app.askDiscard(drafts) } else { app.dismiss(list, .trash) }
            }.keyboardShortcut(.delete).disabled(disabled && drafts.isEmpty)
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
                .keyboardShortcut("/", modifiers: .command, localization: .custom).disabled(isHeld)
        } }
    }
}
