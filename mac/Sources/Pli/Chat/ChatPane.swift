import PliKit
import SwiftUI

/// La discussion ouverte et ses boutons du haut. Elle est neuve à chaque fois : ni son défilement ni son champ ne passent à la suivante.
/// Eux restent en place, et seul ce qu'ils visent change.
struct ChatPane: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var key: String
    /// Ce que le volet ouvert à côté prend aux messages. Les boutons du haut, eux, passent au-dessus de lui.
    var inset: CGFloat = 0
    /// À l'étroit, le nom passe avant : les libellés restent dans le menu et sous la touche L.
    @State private var isTight = false

    var body: some View {
        ChatView(box: box, conversationKey: key, isTight: isTight, inset: inset).id(key)
            .onGeometryChange(for: Bool.self) { [inset] in $0.size.width + inset < 460 } action: { isTight = $0 }
            .toolbar { toolbar }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        // Sans ce ressort, les boutons se collent au nom dès que la barre latérale n'a plus sa colonne.
        if #available(macOS 26, *) { ToolbarSpacer(.flexible, placement: .primaryAction) }
        ToolbarItemGroup(placement: .primaryAction) {
            // Barre du haut : elle passe au-dessus du voile d'une carte ouverte, on l'éteint donc avec le reste.
            let covered = app.isCovered, isSorting = box.sorting != nil
            if let conversation = box.current {
                let threads = box.scope(conversation), reminder = box.reminder(for: conversation)
                if box.canArchive, !isSorting { Button("Archiver", systemImage: "archivebox") { box.dismiss([conversation], .archive) }.help("Archiver (E)").disabled(covered) }
                if !box.isElsewhere, !isSorting {
                    Button("Me le rappeler", systemImage: reminder == nil ? "clock" : "clock.fill") { app.remind([conversation]) }.help(reminder == nil ? "Me le rappeler (B)" : "Modifier le rappel (B)").disabled(covered)
                }
                if !box.isElsewhere, !isTight, !isSorting { Button("À faire", systemImage: "checklist") { app.plan(conversation) }.help("À faire (T)").disabled(covered) }
                if !threads.isEmpty, !box.isElsewhere, !isTight { Button("Libellés", systemImage: "tag") { app.label([conversation]) }.help("Libellés (L)").disabled(covered) }
                Menu("Autres actions", systemImage: "ellipsis.circle") { EntryList(groups: app.entries([conversation])) }.menuIndicator(.hidden).help("Autres actions").disabled(covered)
            }
            // Un seul bouton pour le volet : infos et pièces jointes y sont côte à côte.
            Button(app.panel == nil ? "Afficher le volet" : "Masquer le volet", systemImage: "sidebar.right") { app.togglePanel() }
                .help(app.panel.map { "Masquer le volet (\($0.keys))" } ?? "Infos et pièces jointes (⌘I)").disabled(covered)
        }
    }
}

extension Mailbox {
    /// La discussion ouverte est encore dans Inbox.
    var canArchive: Bool { current.map { !isElsewhere && scope($0).contains(where: \.inInbox) } == true }
}
