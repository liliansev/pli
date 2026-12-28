import PliKit
import SwiftUI

/// Chercher dans tout Gmail : d'abord ce que l'iPhone a déjà, puis le reste.
struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Bindable var box: Mailbox
    @FocusState private var isTyping: Bool

    var body: some View {
        Group {
            if box.isSearching { ConversationList(box: box) { EmptyView() }.safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar(box: box).padding(.bottom, 10) } }
            else { VStack { EmptyState(title: "Chercher un e-mail", text: "Un nom, un mot du message ou une adresse.").padding(.top, 120); Spacer() }.background(Theme.background) }
        }
        .searchable(text: $box.searchText, prompt: "Chercher").searchFocused($isTyping)
        .onChange(of: app.seeks, initial: true) { _, now in
            guard now else { return }
            app.seeks = false
            // Le champ n'est là qu'une fois l'onglet posé.
            Task { try? await Task.sleep(for: .milliseconds(350)); isTyping = true }
        }
        .navigationTitle("Recherche")
        .onDisappear { if !box.searchText.isEmpty, box.openKey == nil { box.searchText = "" } }
    }
}
