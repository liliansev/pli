import SwiftUI

/// Une liste qui flotte : ses lignes tiennent dans une carte posée sur le fond, comme sur le Mac. La carte s'arrête avec la dernière ligne.
/// Une `Section` par carte.
struct FloatingList<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        List { Group { content }.listSectionMargins(.horizontal, 8) }
            .listStyle(.insetGrouped).environment(\.defaultMinListRowHeight, 0).listSectionSpacing(10)
            .contentMargins(.top, 6, for: .scrollContent).scrollContentBackground(.hidden)
            // Derrière le clavier aussi, dont les coins sont ronds.
            .background { Theme.chat.ignoresSafeArea() }
    }
}

extension View {
    /// Une ligne de cette carte. Un peu d'air en haut de la première et en bas de la dernière : les coins ronds serrent leur contenu.
    func cardRow(isFirst: Bool = false, isLast: Bool = false) -> some View {
        padding(.top, isFirst ? 4 : 0).padding(.bottom, isLast ? 4 : 0).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Theme.raised)
    }
    /// Une ligne posée à même le fond, entre deux cartes : sans marge, ni trait, ni fond du système.
    func plainRow() -> some View { listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.clear) }
}
