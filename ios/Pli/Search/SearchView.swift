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
            if box.isSearching { ConversationList(box: box) }
            else if !app.searches.isEmpty { recent }
            else { EmptyState(title: "Chercher un e-mail", text: "Dans toute ta boîte Gmail, archives comprises.").padding(.top, 90); Spacer(minLength: 0) }
        }
        .background { Theme.chat.ignoresSafeArea() }.scrollDismissesKeyboard(.immediately)
        // Une recherche qui a servi, validée ou suivie jusqu'à un message, se retrouve ici.
        .onSubmit { app.remember(search: box.searchText) }
        .onChange(of: app.opened) { _, key in if key != nil, app.place == .search, box.isSearching { app.remember(search: box.searchText) } }
        .onChange(of: app.seeks, initial: true) { _, now in if now { app.seeks = false; type() } }
        // On vient ici pour taper. Une recherche déjà faite se relit d'abord.
        .onAppear { if box.searchText.isEmpty, app.opened == nil { type() } }
    }
    private var recent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Recherches récentes").font(.pli(15, 700)).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button("Effacer") { app.forgetSearches() }.buttonStyle(.word).font(.pli(14, 600)).foregroundStyle(Theme.primary)
                }.padding(.horizontal, 16).padding(.top, 8)
                ForEach(app.searches, id: \.self) { words in
                    Button { isTyping = false; box.searchText = words; app.remember(search: words) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "clock").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 26).accessibilityHidden(true)
                            Text(words).font(.pli(15, 500)).lineLimit(1)
                            Spacer(minLength: 0)
                        }.padding(.horizontal, 16).frame(minHeight: 44)
                    }.buttonStyle(.row)
                }
            }
        }.scrollDismissesKeyboard(.immediately)
    }
    /// Le champ n'est là qu'une fois l'onglet posé.
    private func type() { Task { try? await Task.sleep(for: .milliseconds(120)); isTyping = true } }
}
