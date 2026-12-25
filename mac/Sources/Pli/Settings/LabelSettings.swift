import PliKit
import SwiftUI

struct LabelSettings: View {
    let box: Mailbox
    @State private var search = ""
    @State private var editing: LabelDraft?
    @State private var picked: String?
    @FocusState private var searching: Bool

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let rows = LabelRow.settings(box.labels, search: search)
        ScrollViewReader { reader in
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    searchField
                        .onKeyPress(.downArrow) { step(1, in: rows, reader); return .handled }
                        .onKeyPress(.upArrow) { step(-1, in: rows, reader); return .handled }
                        .onSubmit {
                            if let row = rows.first(where: { $0.id == picked }) ?? rows.first { editing = LabelDraft(row) }
                            else if !query.isEmpty { editing = LabelDraft(name: query) }
                        }
                    Button("Nouveau libellé", systemImage: "plus") {
                        editing = LabelDraft(name: rows.isEmpty ? query : "")
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large).fixedSize()
                }
                if rows.isEmpty { empty.frame(maxWidth: .infinity, maxHeight: .infinity) }
                else { list(rows) }
            }
            .padding(20)
            .onChange(of: search) {
                picked = nil
                if let first = rows.first { reader.scrollTo(first.id, anchor: .top) }
            }
            .sheet(item: $editing, onDismiss: { searching = true }) { draft in
                LabelEditor(box: box, draft: draft) { saved in
                    editing = nil
                    guard let saved else { return }
                    if !query.isEmpty && !saved.name.localizedStandardContains(query) { search = "" }
                    Task { @MainActor in reader.scrollTo(saved.id) }
                }
            }
        }
    }

    private func list(_ rows: [LabelRow]) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    LabelLine(row: row, filtering: !query.isEmpty, highlighted: row.id == picked) { editing = LabelDraft(row) }
                        .onHover { over in
                            if over { picked = row.id }
                            else if picked == row.id { picked = nil }
                        }
                        .overlay(alignment: .bottom) {
                            if row.id != rows.last?.id { Divider().padding(.horizontal, 16) }
                        }
                }
            }
            .background(Theme.background, in: shape)
        }
        .clipShape(shape)
    }

    private func step(_ delta: Int, in rows: [LabelRow], _ reader: ScrollViewProxy) {
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.id == picked } ?? -1
        let id = rows[min(rows.count - 1, max(0, current + delta))].id
        picked = id
        reader.scrollTo(id)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("", text: $search)
                .textFieldStyle(.plain).focused($searching).autocorrectionDisabled()
                .accessibilityLabel("Rechercher un libellé")
                .overlay(alignment: .leading) {
                    if search.isEmpty { Text("Rechercher un libellé").foregroundStyle(Theme.muted).allowsHitTesting(false).accessibilityHidden(true) }
                }
                .onExitCommand { if search.isEmpty { searching = false } else { search = "" } }
            if !search.isEmpty {
                Button("Effacer la recherche", systemImage: "xmark.circle.fill") { search = ""; searching = true }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .labelField(focused: searching)
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Text(query.isEmpty ? "Aucun libellé" : "Aucun résultat").font(.pli(15, 700))
            Text(query.isEmpty ? "Crée un libellé pour regrouper les e-mails d’un projet ou d’un client." : "Essaie un autre nom ou crée ce libellé.")
                .font(.pli(13)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 310)
        }
    }
}

private struct LabelLine: View {
    let row: LabelRow
    let filtering: Bool
    let highlighted: Bool
    let edit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        let active = highlighted || focused
        Button(action: edit) {
            HStack(spacing: 11) {
                Swatch(color: row.label.shownColor, size: 13)
                Text(filtering ? row.label.name : row.title)
                    .font(.pli(13.5, row.hasChildren ? 700 : 500))
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                // Réserver la même place au survol pour que les noms longs ne bougent pas.
                ZStack(alignment: .trailing) {
                    Text("Modifier").font(.pli(12.5, 600)).foregroundStyle(Theme.primary).opacity(active ? 1 : 0)
                    if row.hasChildren && !filtering {
                        Text("\(row.childCount) sous-libellé\(row.childCount == 1 ? "" : "s")")
                            .font(.pli(12)).foregroundStyle(Theme.muted).opacity(active ? 0 : 1)
                    }
                }.fixedSize()
            }
            .padding(.leading, filtering ? 0 : CGFloat(min(row.depth, 6)) * 24)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 46).contentShape(.rect)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(active ? Theme.accent : .clear).padding(.horizontal, 5).padding(.vertical, 4)
            }
        }
        .buttonStyle(.plain).focused($focused).focusEffectDisabled()
        .accessibilityLabel("Modifier \(row.label.name)")
    }
}

private extension View {
    func labelField(focused: Bool) -> some View {
        padding(.horizontal, 11).frame(height: 32)
            .background(Theme.background, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(focused ? Theme.primary.opacity(0.55) : .clear) }
    }
}

private struct Swatch: View {
    let color: LabelColor
    let size: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
            .fill(Color(nsColor: NSColor(hex: color.backgroundColor) ?? .gray))
            .frame(width: size, height: size)
    }
}

/// Une seule saisie à la fois, sans déplacer la liste sous le pointeur.
private struct LabelEditor: View {
    let box: Mailbox
    @State var draft: LabelDraft
    let finish: (MailLabel?) -> Void
    @FocusState private var naming: Bool
    @State private var deleting = false
    @State private var busy = false
    @State private var error: String?

    private var original: MailLabel? { draft.original }
    private var problem: String? { draft.problem(in: box.labels) }
    private var canSave: Bool { draft.changed && problem == nil && !busy }

    var body: some View {
        let parents = draft.parents(in: box.labels)
        VStack(alignment: .leading, spacing: 18) {
            Text(original == nil ? "Nouveau libellé" : "Modifier le libellé")
                .font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Nom").font(.pli(13, 600))
                    Spacer()
                    if let problem { Text(problem).font(.callout).foregroundStyle(Theme.destructive) }
                }
                TextField("Nom du libellé", text: $draft.name, prompt: Text("Ex. Factures"))
                    .textFieldStyle(.plain).labelField(focused: naming)
                    .autocorrectionDisabled().focused($naming).onSubmit(save)
            }
            if !parents.isEmpty || !draft.parent.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Libellé parent").font(.pli(13, 600))
                    Picker("Libellé parent", selection: $draft.parent) {
                        Text("Aucun").tag("")
                        ForEach(parents) { label in Text(label.name).tag(label.name) }
                    }.labelsHidden().pickerStyle(.menu).controlSize(.large).lineLimit(1).truncationMode(.middle)
                }
            }
            colors
            if let error {
                Text(error).font(.callout).foregroundStyle(Theme.destructive).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if original != nil {
                    Button("Supprimer…", role: .destructive) { deleting = true }
                        .buttonStyle(.plain).foregroundStyle(Theme.destructive)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Annuler") { finish(nil) }.keyboardShortcut(.cancelAction)
                Button(original == nil ? "Créer" : "Enregistrer", action: save)
                    .keyboardShortcut(.defaultAction).disabled(!canSave)
            }.padding(.top, 4)
        }
        .padding(22).frame(width: 388).disabled(busy).interactiveDismissDisabled(busy)
        .onAppear { naming = true }
        .onChange(of: draft.path) { error = nil }
        .alert("Supprimer « \(original?.name ?? "") » ?", isPresented: $deleting, presenting: original) { label in
            Button("Annuler", role: .cancel) {}
            Button("Supprimer le libellé", role: .destructive) {
                perform { try await box.deleteLabel(label); return nil }
            }
        } message: { _ in
            Text("Le libellé sera retiré de Gmail. Tu conserveras tous les messages.")
        }
    }

    private var colors: some View {
        var choices = LabelColors.all
        if let current = original?.shownColor, !choices.contains(where: { $0.color == current }) {
            choices.append(("Couleur actuelle", current))
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Couleur").font(.pli(13, 600))
                Spacer()
                Text(choices.first { $0.color == draft.color }?.name ?? "").font(.pli(12.5)).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                ForEach(choices, id: \.name) { choice in
                    let on = choice.color == draft.color
                    Button { draft.color = choice.color } label: {
                        Swatch(color: choice.color, size: 26).padding(3)
                            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(on ? Color.primary : Color.clear, lineWidth: 1.5) }
                            .frame(maxWidth: .infinity, minHeight: 34).contentShape(.rect)
                    }
                    .buttonStyle(.plain).help(choice.name)
                    .accessibilityLabel(choice.name).accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.horizontal, -6)
        }
    }

    private func save() {
        guard canSave else { return }
        perform {
            if let original {
                try await box.updateLabel(original, name: draft.path, color: draft.color)
                return box.labels.first { $0.id == original.id }
            }
            return try await box.createLabel(draft.path, draft.color)
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> MailLabel?) {
        guard !busy else { return }
        busy = true
        Task {
            do { finish(try await action()) }
            catch { self.error = explain(error); busy = false }
        }
    }
}
