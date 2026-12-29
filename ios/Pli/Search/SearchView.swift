import PliKit
import SwiftUI

/// Chercher dans tout Gmail : d'abord ce que l'iPhone a déjà, puis le reste.
struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Bindable var box: Mailbox
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 0) {
            SearchField(hint: "Un nom, un mot, une adresse", text: $box.searchText, isTyping: $isTyping)
            if box.isSearching { ConversationList(box: box) { EmptyView() } }
            else { EmptyState(title: "Chercher un e-mail", text: "Dans toute ta boîte Gmail, archives comprises.").padding(.top, 90); Spacer(minLength: 0) }
        }
        .background(Theme.background).scrollDismissesKeyboard(.immediately)
        .onChange(of: app.seeks, initial: true) { _, now in if now { app.seeks = false; type() } }
        // On vient ici pour taper. Une recherche déjà faite se relit d'abord.
        .onAppear { if box.searchText.isEmpty, app.opened == nil { type() } }
        .navigationTitle("Recherche")
    }
    /// Le champ n'est là qu'une fois l'onglet posé.
    private func type() { Task { try? await Task.sleep(for: .milliseconds(120)); isTyping = true } }
}
