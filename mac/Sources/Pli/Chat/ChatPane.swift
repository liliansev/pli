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
        ToolbarItem(placement: .primaryAction) {
            // Barre du haut : elle passe au-dessus du voile d'une carte ouverte, on l'éteint donc avec le reste.
            let covered = app.isCovered
            HStack(spacing: 0) {
                if let conversation = box.current {
                    let threads = box.scope(conversation)
                    // « Archiver » et « À faire » sont en bas, sous la main.
                    if !threads.isEmpty, !box.isElsewhere, !isTight { Button("Libellés", systemImage: "tag") { app.label([conversation]) }.tip("Libellés (L)").disabled(covered) }
                    Menu("Autres actions", systemImage: "ellipsis.circle") { EntryList(groups: app.entries([conversation])) }.menuStyle(.button).menuIndicator(.hidden).tip("Autres actions de la discussion").accessibilityLabel("Autres actions de la discussion").disabled(covered)
                }
                // Un seul bouton pour le volet : infos et pièces jointes y sont côte à côte.
                Button(app.panel == nil ? "Afficher le volet" : "Masquer le volet", systemImage: "sidebar.right") { app.togglePanel() }
                    .tip(app.panel.map { "Masquer le volet (\($0.keys))" } ?? "Infos et pièces jointes (⌘I)").disabled(covered)
            }.toolCapsule(isBare: app.panel != nil)
        }
    }
}

extension Mailbox {
    /// La discussion ouverte est encore dans Inbox.
    var canArchive: Bool { current.map { !isElsewhere && scope($0).contains(where: \.inInbox) } == true }
}
