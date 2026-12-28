import SwiftUI

/// La liste des libellés et celle des règles ont les mêmes gestes.
struct SettingsList<Row: Identifiable, Content: View>: View where Row.ID == String {
    let rows: [Row]
    @Binding var search: String
    let placeholder: String
    let addTitle: String
    let emptyTitle: String
    let emptyHint: String
    let noResultHint: String
    var explanation: String?
    let editing: Bool
    var reveal: String?
    let open: (Row?) -> Void
    let accessibilityName: (Row) -> String
    var detail: (Row) -> String? = { _ in nil }
    /// De quoi déplacer les lignes, quand leur ordre se choisit.
    var moves: ((Row) -> Movable)?
    @ViewBuilder var content: (Row) -> Content

    @State private var picked: String?
    @FocusState private var searching: Bool
    @FocusState private var focused: String?
    private var filtering: Bool { !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollViewReader { reader in
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    searchField
                        .onKeyPress(.downArrow) { step(1, reader); return .handled }
                        .onKeyPress(.upArrow) { step(-1, reader); return .handled }
                        .onSubmit {
                            if !rows.isEmpty || filtering { open(rows.first { $0.id == picked } ?? rows.first) }
                        }
                    Button(addTitle, systemImage: "plus") { open(nil) }
                        .buttonStyle(.pliPrimary).fixedSize()
                }
                if let explanation { Text(explanation).settingsHint() }
                if rows.isEmpty {
                    VStack(spacing: 6) {
                        Text(filtering ? "Aucun résultat" : emptyTitle).font(.pli(15, 700))
                        Text(filtering ? noResultHint : emptyHint)
                            .font(.pli(13)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: 310)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    list
                }
            }
            .padding(20)
            .defaultFocus($searching, true)
            .task {
                // L’onglet doit avoir fini de prendre le focus avant de le donner au champ.
                await Task.yield()
                if !Task.isCancelled && !editing { searching = true }
            }
            .onChange(of: search) {
                picked = nil
                if let first = rows.first { reader.scrollTo(first.id, anchor: .top) }
            }
            .onChange(of: editing) {
                guard !editing else { return }
                if let reveal { reader.scrollTo(reveal) }
                searching = true
            }
        }
    }

    private var list: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    movable(row).overlay(alignment: .bottom) {
                        if row.id != rows.last?.id { Divider().padding(.horizontal, 16) }
                    }
                }
            }.background(Theme.fill, in: shape)
        }.clipShape(shape)
    }

    @ViewBuilder private func movable(_ row: Row) -> some View {
        if let moves { line(row).modifier(moves(row)) } else { line(row) }
    }

    private func line(_ row: Row) -> some View {
        let active = row.id == picked || row.id == focused
        return Button { open(row) } label: {
            HStack(spacing: 11) {
                content(row).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                // Réserver la même place au survol pour que les noms longs ne bougent pas.
                ZStack(alignment: .trailing) {
                    Text("Modifier").font(.pli(12.5, 600)).foregroundStyle(Theme.primary).opacity(active ? 1 : 0)
                    if let hint = detail(row) {
                        Text(hint).font(.pli(12)).foregroundStyle(Theme.muted).opacity(active ? 0 : 1)
                    }
                }.fixedSize()
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 46).contentShape(.rect)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(active ? Theme.selection : .clear).padding(.horizontal, 5).padding(.vertical, 4)
            }
        }
        .buttonStyle(.plain).focused($focused, equals: row.id).focusEffectDisabled()
        .accessibilityLabel(accessibilityName(row))
        .pointed { over in
            if over { picked = row.id }
            else if picked == row.id { picked = nil }
        }
    }

    private func step(_ delta: Int, _ reader: ScrollViewProxy) {
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.id == picked } ?? -1
        let id = rows[min(rows.count - 1, max(0, current + delta))].id
        picked = id
        reader.scrollTo(id)
    }

    private struct IconLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.icon.frame(width: 24, height: 24).contentShape(.rect) }
    }
    private var searchField: some View {
        HStack(spacing: 8) {
            Button(placeholder, systemImage: "magnifyingglass") { searching = true }
                .labelStyle(IconLabel()).buttonStyle(.pliTouch(12)).foregroundStyle(Theme.muted).padding(.horizontal, -4)
                .keyboardShortcut("f").tip("\(placeholder) (⌘F)")
            TextField("", text: $search)
                .textFieldStyle(.plain).focused($searching).autocorrectionDisabled().accessibilityLabel(placeholder)
                .prompt(placeholder, when: search.isEmpty)
                .onExitCommand { if search.isEmpty { searching = false } else { search = "" } }
            if !search.isEmpty {
                Button("Effacer la recherche", systemImage: "xmark.circle.fill") { search = ""; searching = true }
                    .labelStyle(IconLabel()).buttonStyle(.pliTouch(12)).foregroundStyle(Theme.muted).padding(.trailing, -5).tip("Effacer la recherche (Échap)")
            }
        }.fieldFrame(focused: searching)
    }
}
