import PliKit
import SwiftUI

/// Chercher dans tout Gmail : d'abord ce que l'iPhone a déjà, puis le reste.
struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Bindable var box: Mailbox
    @FocusState private var isTyping: Bool
    @State private var files: [Piece] = []
    @State private var foundFor = ""
    /// La saisie et le moteur restent immédiats. La première liste attend une courte
    /// pause pour que les résultats d’une seule lettre ne traversent pas l’écran.
    @State private var showsResults = false

    var body: some View {
        VStack(spacing: 0) {
            SearchField(hint: "Un nom, une demande, une date", text: $box.searchText, isTyping: $isTyping)
            if box.isSearching, showsResults || !isTyping || box.searchText.isEmpty {
                ConversationList(box: box, files: foundFor == box.searchText ? files : [])
            } else { recent }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { isTyping = false; app.place = .people } label: {
                    HStack(spacing: 6) { Image(systemName: "person.2").accessibilityHidden(true); Text("Contacts").fixedSize() }.font(.pli(14, 600))
                }
            }
        }
        .background { Theme.chat.ignoresSafeArea() }.scrollDismissesKeyboard(.immediately)
        // La première réponse peut arriver quand le champ a déjà changé.
        .task(id: [box.search, box.searchText]) {
            let query = box.search
            guard !query.isEmpty else { showsResults = false; return }
            guard !showsResults else { return }
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            guard !Task.isCancelled, box.searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            showsResults = true
        }
        .task(id: box.searchText) {
            let query = box.searchText
            // Une extension seule se cherche aussi dans les noms indexés. Avec
            // une date ou une personne, garder tous les critères de la recherche.
            let parts = NaturalSearch.query(query).split(separator: " ").filter { $0 != "has:attachment" }
            let term = parts.count == 1 && parts[0].hasPrefix("filename:")
                ? String(parts[0].dropFirst("filename:".count))
                : query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard term.count >= 2 else { files = []; foundFor = ""; return }
            do { try await Task.sleep(for: .milliseconds(210)) } catch { return }
            let matches = await box.localFiles(matching: term)
            guard !Task.isCancelled, box.searchText == query, app.box === box else { return }
            files = matches
            foundFor = query
        }
        // Une recherche validée ou suivie jusqu’à un message se retrouve dans les recherches récentes.
        .onSubmit { showsResults = true; app.remember(search: box.searchText) }
        .onChange(of: app.opened) { _, key in if key != nil, app.place == .search, box.isSearching { app.remember(search: box.searchText) } }
        .onChange(of: app.seeks, initial: true) { _, now in if now { app.seeks = false; type() } }
        // On vient ici pour taper. Une recherche déjà faite se relit d'abord.
        .onAppear { if box.searchText.isEmpty, app.opened == nil { type() } }
    }
    private var recent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Essaie une recherche").font(.pli(15, 700)).accessibilityAddTraits(.isHeader).padding(.horizontal, 16).padding(.top, 14)
                ForEach(["Non lus cette semaine", "Avec pièce jointe", "Les derniers PDF"], id: \.self) { example in
                    Button { box.searchText = example; isTyping = false } label: {
                        Label(example, systemImage: "magnifyingglass").font(.pli(15)).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 16)
                    }.buttonStyle(.row)
                }
                if !app.searches.isEmpty { HStack {
                    Text("Recherches récentes").font(.pli(15, 700)).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button("Effacer") { app.forgetSearches() }.buttonStyle(.word).font(.pli(14, 600)).foregroundStyle(Theme.primary)
                }.padding(.horizontal, 16).padding(.top, 8) }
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
