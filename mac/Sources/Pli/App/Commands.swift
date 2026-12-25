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
    private var list: [Conversation] { app.isFront && !app.isCovered ? box?.selected ?? [] : [] }
    private var canSort: Bool { !list.isEmpty && box?.isElsewhere == false }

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
            ForEach(Array(Folder.allCases.enumerated()), id: \.element) { i, folder in
                Button(split && folder == .inbox ? Shelf.people.title : folder.title) { app.showMain(); box?.setView(folder.rawValue) }.keyboardShortcut(KeyEquivalent(Character(String(i + 1)))).disabled(box == nil)
            }
            if split { Button(Shelf.news.title) { app.showMain(); box?.setView(Folder.inbox.rawValue, .news) }.keyboardShortcut("8").disabled(box == nil) }
            if let box, !box.views.isEmpty {
                Divider()
                ForEach(box.views) { view in Button(view.name) { app.showMain(); box.setView(view.id) } }
            }
            Divider()
            Button("Filtres") {
                app.showMain()
                if app.isSingle { box?.close() }
                app.showsFilters = true
            }.keyboardShortcut("f", modifiers: [.command, .option]).disabled(box?.canFilter != true)
            Button("Nouvelle vue…") { app.showMain(); app.newView(box?.canFilter == true && box?.saved == nil && box?.criteria.isEmpty == false ? box?.draftView ?? SavedView() : SavedView()) }.keyboardShortcut("n", modifiers: [.command, .option]).disabled(box == nil)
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
            Button("Répondre") { app.focusReply += 1 }.keyboardShortcut("r").disabled(!canSort || list.count > 1)
            Button("Transférer le dernier message") {
                if let last = box?.timeline.last(where: { $0.message != nil })?.message { app.compose(forward: last) }
            }.keyboardShortcut("f", modifiers: [.command, .shift]).disabled(!canSort || list.count > 1)
            Divider()
            Button("Archiver") { box?.dismiss(list, .archive) }.keyboardShortcut("a", modifiers: [.command, .control]).disabled(!canSort || !list.contains(where: \.inInbox))
            Button("Libellés…") { app.label(list) }.keyboardShortcut("l").disabled(!canSort)
            Button(list.contains { $0.unread > 0 } ? "Marquer comme lu" : "Marquer comme non lu") {
                guard let box else { return }
                if list.contains(where: { $0.unread > 0 }) { box.markRead(list.flatMap(box.scope)) } else { list.forEach(box.markUnread) }
            }.keyboardShortcut("u", modifiers: [.command, .shift]).disabled(!canSort)
            Button("Signaler comme spam") { box?.dismiss(list, .spam) }.keyboardShortcut("j", modifiers: [.command, .shift]).disabled(!canSort)
            Divider()
            Button("Mettre à la corbeille") { box?.dismiss(list, .trash) }.keyboardShortcut(.delete).disabled(!canSort)
            Button("Supprimer définitivement…") { app.askDestroy(list) }.disabled(list.isEmpty || box?.isElsewhere != true)
            Divider()
            Button("Discussion précédente") { box?.step(-1) }.keyboardShortcut(.upArrow, modifiers: [.command, .option]).disabled(box == nil || app.isCovered)
            Button("Discussion suivante") { box?.step(1) }.keyboardShortcut(.downArrow, modifiers: [.command, .option]).disabled(box == nil || app.isCovered)
            Divider()
            Button(app.showsInfo ? "Masquer les infos" : "Afficher les infos") { app.showsInfo.toggle() }.keyboardShortcut("i").disabled(box?.openKey == nil || app.isCovered)
        } }
        CommandGroup(replacing: .help) { Live {
            Button("Raccourcis clavier") { app.showMain(); app.showsShortcuts = true }.keyboardShortcut("/").disabled(box == nil)
        } }
    }
}
