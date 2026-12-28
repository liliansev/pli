import PliKit
import SwiftUI

/// Chercher dans tout Gmail : d'abord ce que l'iPhone a déjà, puis le reste.
struct SearchView: View {
    @Bindable var box: Mailbox

    var body: some View {
        Group {
            if box.isSearching { ConversationList(box: box) { EmptyView() }.safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar(box: box).padding(.bottom, 10) } }
            else { VStack { EmptyState(title: "Chercher un e-mail", text: "Un nom, un mot du message ou une adresse.").padding(.top, 120); Spacer() }.background(Theme.background) }
        }
        .searchable(text: $box.searchText, prompt: "Chercher")
        .navigationTitle("Recherche")
        .onDisappear { if !box.searchText.isEmpty, box.openKey == nil { box.searchText = "" } }
    }
}
