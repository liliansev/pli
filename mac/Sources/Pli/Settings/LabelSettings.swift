import PliKit
import SwiftUI

struct LabelSettings: View {
    let box: Mailbox
    @State private var search = ""
    @State private var editing: LabelDraft?
    @State private var reveal: String?
    @State private var shuffle = Shuffle()

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let rows = box.labelRows(matching: search)
        SettingsList(rows: rows, search: $search, placeholder: "Rechercher un libellé", addTitle: "Nouveau libellé",
                     emptyTitle: "Aucun libellé", emptyHint: "Crée un libellé pour regrouper les e-mails d’un projet ou d’un client.",
                     noResultHint: "Essaie un autre nom ou crée ce libellé.",
                     explanation: query.isEmpty && rows.count > 1 ? "Fais glisser un libellé pour le déplacer, ou pose-le sur un autre pour le ranger dedans." : nil,
                     editing: editing != nil, reveal: reveal) { row in
            reveal = nil
            editing = LabelDraft(row, name: rows.isEmpty ? query : "")
        } accessibilityName: { "Modifier \($0.label.name)" } detail: { row in
            guard row.hasChildren && query.isEmpty else { return nil }
            return "\(row.childCount) sous-libellé\(row.childCount == 1 ? "" : "s")"
        } moves: { row in
            // Pendant une recherche, il manque des lignes : l'ordre ne voudrait plus rien dire.
            Movable(box: box, shuffle: shuffle, item: SideItem(.label, row.id), title: row.title, rows: query.isEmpty ? rows : [], margin: 16, indent: 24, tint: Theme.primary)
        } content: { row in
            HStack(spacing: 11) {
                Swatch(color: row.label.shownColor, size: 13)
                Text(query.isEmpty ? row.title : row.label.name).font(.pli(13.5, row.hasChildren ? 700 : 500))
            }.padding(.leading, query.isEmpty ? CGFloat(min(row.depth, 6)) * 24 : 0)
        }
        .shuffles(shuffle)
        .sheet(item: $editing) { draft in
            LabelEditor(box: box, draft: draft) { saved in
                editing = nil
                guard let saved else { return }
                if !query.isEmpty && !saved.name.localizedStandardContains(query) { search = "" }
                reveal = saved.id
            }.inFront()
        }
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
    @State private var hovered: String?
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
                    if let problem { Text(problem).font(.pli(12.5)).foregroundStyle(Theme.destructive) }
                }
                TextField("Nom du libellé", text: $draft.name, prompt: Text(""))
                    .textFieldStyle(.plain).labelsHidden().accessibilityLabel("Nom du libellé").autocorrectionDisabled().focused($naming).onSubmit(save)
                    .prompt("Ex. Factures", when: draft.name.isEmpty).fieldFrame(focused: naming)
            }
            if !parents.isEmpty || !draft.parent.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Libellé parent").font(.pli(13, 600))
                    PliMenu("Libellé parent", selection: $draft.parent, fills: true, [("Aucun", "")] + parents.map { ($0.name, $0.name) })
                }
            }
            colors
            if let error {
                Text(error).font(.pli(12.5)).foregroundStyle(Theme.destructive).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if original != nil {
                    Button("Supprimer…", role: .destructive) { deleting = true }
                        .buttonStyle(.pliQuiet).padding(.leading, -10)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Annuler") { finish(nil) }.buttonStyle(.pli).keyboardShortcut(.cancelAction)
                Button(original == nil ? "Créer" : "Enregistrer", action: save)
                    .buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).disabled(!canSave)
            }.padding(.top, 4)
        }
        .announces(error ?? problem)
        .padding(22).frame(width: 388).presentationBackground(Theme.background).disabled(busy).interactiveDismissDisabled(busy)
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
                Text(choices.first { $0.color == draft.color }?.name ?? "").font(.pli(12.5)).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 0) {
                ForEach(choices, id: \.name) { choice in
                    let on = choice.color == draft.color
                    Button { draft.color = choice.color } label: {
                        Swatch(color: choice.color, size: 26).padding(3)
                            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(on ? Color.primary : hovered == choice.name ? Theme.vividText : .clear, lineWidth: 1.5) }
                            .frame(maxWidth: .infinity, minHeight: 34).contentShape(.rect)
                    }
                    .buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 10)).tip(choice.name)
                    .pointed { over in
                        if over { hovered = choice.name }
                        else if hovered == choice.name { hovered = nil }
                    }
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
