import PliKit
import SwiftUI

/// Toucher modifie ; appuyer longuement prend le libellé pour le ranger ailleurs, comme dans la barre latérale.
/// La carte est faite ici : un formulaire sait changer l'ordre de ses lignes, pas en ranger une dans une autre.
struct LabelsPage: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    /// Tenue par la feuille des réglages : le nom pris passe aussi par-dessus la barre du titre.
    var drag: Drag
    @State private var editing: LabelDraft?
    /// Du bord de l'écran à la carte, puis de la carte à ses lignes.
    private static let edge: CGFloat = 16, inset: CGFloat = 20

    var body: some View {
        let rows = box.labelRows(matching: "")
        MovableList(box: box, drag: drag, margin: Self.edge + Self.inset) { box.labelRows(matching: "") } content: {
            VStack(alignment: .leading, spacing: 8) {
                VStack(spacing: 0) {
                    if rows.isEmpty { Text("Aucun libellé pour l’instant.").foregroundStyle(Theme.muted).padding(.horizontal, Self.inset).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                    ForEach(rows) { row in line(row, isLast: row.id == rows.last?.id) }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground)).clipShape(.rect(cornerRadius: 26, style: .continuous))
                if !rows.isEmpty { Hint(rows.count > 1 && !app.session.isPresentation ? "Appuie longuement sur un libellé pour le déplacer. Posé sur un autre, il se range dedans, dans Gmail aussi." : "Touche un libellé pour le modifier.").padding(.horizontal, Self.inset) }
            }
            .padding(.horizontal, Self.edge).padding(.top, 10).padding(.bottom, 24)
        }
        .font(.pli(15)).background(Theme.chat).navigationTitle("Libellés").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { editing = LabelDraft() } label: { TopIcon("Nouveau libellé", "plus") } } }
        .sheet(item: $editing) { LabelEditor(box: box, draft: $0).modifier(Dress()) }
    }

    private func line(_ row: LabelRow, isLast: Bool) -> some View {
        let item = SideItem(.label, row.id), indent = CGFloat(min(row.depth, 6)) * Drag.indent
        return Button {
            // Le doigt qui vient de poser un libellé ne l'ouvre pas.
            if drag.isFree { editing = LabelDraft(row) }
        } label: {
            HStack(spacing: 14) { LabelDot(label: row.label); Text(row.title).foregroundStyle(Theme.foreground).multilineTextAlignment(.leading); Spacer(minLength: 0); Chevron() }
                .padding(.vertical, 8).frame(minHeight: 44).padding(.leading, Self.inset + indent).padding(.trailing, Self.inset)
        }
        .buttonStyle(.row)
        .accessibilityAction(named: "Monter") { box.nudge(item, down: false) }
        .accessibilityAction(named: "Descendre") { box.nudge(item, down: true) }
        .overlay(alignment: .bottom) { if !isLast { Divider().padding(.leading, Self.inset + indent + 26).padding(.trailing, Self.inset) } }
        .modifier(Movable(drag: drag, item: item, title: row.title, margin: Self.inset))
    }
}

private struct LabelEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    @State var draft: LabelDraft
    @State private var saving = Saving()
    @State private var isDeleting = false
    @FocusState private var isNaming: Bool

    var body: some View {
        let problem = draft.problem(in: box.labels), parents = draft.parents(in: box.labels)
        var colors = LabelColors.all.map { ($0.name, $0.color) }
        if let own = draft.original?.shownColor, !colors.contains(where: { $0.1 == own }) { colors.append(("Couleur actuelle", own)) }
        return NavigationStack {
            SettingsForm(title: draft.original == nil ? "Nouveau libellé" : "Libellé") {
                Section { TextField("Nom", text: $draft.name, prompt: Text("ex. Factures").foregroundStyle(Theme.muted)).focused($isNaming).autocorrectionDisabled().submitLabel(.done) } header: { Text("Nom") } footer: { if let text = saving.error ?? problem { Hint(text, isError: true) } }
                Section("Couleur") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 6) {
                        ForEach(colors, id: \.0) { name, color in
                            Button { draft.color = color } label: {
                                Circle().fill(Color(uiColor: UIColor(hex: color.backgroundColor) ?? .systemGray)).frame(width: 36, height: 36).padding(4).overlay { if draft.color == color { Circle().strokeBorder(Theme.foreground, lineWidth: 2.5) } }.frame(maxWidth: .infinity, minHeight: 52).contentShape(.rect)
                            }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(draft.color == color ? .isSelected : [])
                        }
                    }
                }
                if !parents.isEmpty { Section { FormPicker("Rangé dans", $draft.parent, [("", "Aucun")] + parents.map { ($0.name, $0.name) }) } }
                if draft.original != nil { Section { FormAction("Supprimer le libellé…", isDanger: true) { isDeleting = true } } }
            }
            .disabled(saving.isOn).sensoryFeedback(.selection, trigger: draft.color)
            .task { if draft.original == nil { isNaming = true } }
            .toolbar {
                CancelItem(isOff: saving.isOn) { dismiss() }
                SaveItem(title: draft.original == nil ? "Créer" : "Enregistrer", isOff: saving.isOn || !draft.changed || problem != nil) { saving.run(closing: dismiss) { if let old = draft.original { try await box.updateLabel(old, name: draft.path, color: draft.color) } else { _ = try await box.createLabel(draft.path, draft.color) } } }
            }
            .alert("Supprimer « \(draft.original?.name ?? "") » ?", isPresented: $isDeleting) { Button("Supprimer", role: .destructive) { saving.run(closing: dismiss) { if let old = draft.original { try await box.deleteLabel(old) } } }; Button("Annuler", role: .cancel) {} } message: { Text(app.session.isPresentation ? "Tu gardes tous les messages." : "Le libellé sera retiré de Gmail. Tu gardes tous les messages.") }
        }.modifier(Holds(isOn: saving.isOn || draft.changed)).overlay(alignment: .bottom) { NoticeBar(box: box).padding(.bottom, 12) }
    }
}
