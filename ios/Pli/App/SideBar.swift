import PliKit
import SwiftUI

/// Le reste de Gmail : ses dossiers, puis mes libellés. Toucher ouvre ; appuyer longuement prend la ligne pour la ranger ailleurs.
struct FolderSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    @State private var drag = Drag()
    /// La feuille à ouvrir une fois celle-ci partie : deux à la fois, la seconde ne viendrait pas.
    @State private var next: Panel?
    private static let margin: CGFloat = 20

    var body: some View {
        NavigationStack {
            MovableList(box: box, drag: drag, margin: Self.margin) { box.labelRows } content: { lines.padding(.bottom, 24) }
            .safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar(box: box).padding(.vertical, box.notice == nil ? 0 : 8) }
            .background(Theme.background).navigationTitle("Dossiers").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer", systemImage: "xmark") { dismiss() } } }
        }
        .modifier(Holding(drag: drag))
        .presentationDetents([.medium, .large])
        .onDisappear { if let next { app.panel = next } }
    }

    private var lines: some View {
        let labels = box.labelRows
        return VStack(alignment: .leading, spacing: 0) {
            plain("Inbox", Folder.inbox.symbol, count: box.unread(Folder.inbox.rawValue), isOn: box.view == Folder.inbox.rawValue) { box.setView(Folder.inbox.rawValue); dismiss() }
            ForEach(box.sideFolders, id: \.self) { folder in
                line(SideItem(.folder, folder.rawValue), folder.title) { Image(systemName: folder.symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.primary) }
            }
            head("Ranger Inbox")
            plain("Faire le ménage", "sparkles") { next = .clutter; dismiss() }
            plain("Repartir à neuf", "archivebox") { next = .fresh; dismiss() }
            if !box.views.isEmpty {
                head("Vues")
                ForEach(box.views) { view in line(SideItem(.view, view.id), view.name) { Image(systemName: view.symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.primary) } }
            }
            if !labels.isEmpty {
                head("Libellés")
                ForEach(labels) { row in line(SideItem(.label, row.id), row.title, row: row) { dot(row) } }
                Text("Appuie longuement sur une ligne pour la déplacer. Un libellé posé sur un autre se range dedans, dans Gmail aussi.")
                    .font(.pli(13)).foregroundStyle(Theme.muted).padding(.horizontal, Self.margin).padding(.top, 18)
            }
        }
    }
    /// Combien attendent là : les non lus d'un libellé ou d'une vue, tous les brouillons. Les autres dossiers n'attendent rien.
    private func count(_ item: SideItem) -> Int {
        switch item.kind { case .label, .view: box.unread(item.id); case .folder where item.id == Folder.draft.rawValue: box.draftCount; default: 0 }
    }
    private func head(_ title: String) -> some View {
        Text(title).font(.pli(14, 700)).foregroundStyle(Theme.muted).padding(.horizontal, Self.margin).padding(.top, 18).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
    }
    /// Une ligne qui reste à sa place : Inbox d'abord, et ce qui la range.
    private func plain(_ title: String, _ symbol: String, count: Int = 0, isOn: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button { if drag.isFree { run() } } label: { face(title, count: count, isOn: isOn) { Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.primary) } }
            .buttonStyle(.row).accessibilityAddTraits(isOn ? .isSelected : [])
    }
    private func face(_ title: String, count: Int, isOn: Bool, leading: CGFloat = 0, trailing: CGFloat? = nil, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 12) {
            icon().frame(width: 26).accessibilityHidden(true)
            Text(title).font(.pli(15, isOn ? 700 : 500)).lineLimit(2)
            Spacer(minLength: 8)
            if count > 0 { Text(count > 999 ? "999+" : "\(count)").font(.pli(14, isOn ? 700 : 500)).monospacedDigit().foregroundStyle(isOn ? Theme.foreground : Theme.muted) }
        }.padding(.leading, Self.margin + leading).padding(.trailing, trailing ?? Self.margin + 4).padding(.vertical, 6).frame(minHeight: 46)
            .background { if isOn { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.selection).padding(.horizontal, 8) } }
    }
    private func dot(_ row: LabelRow) -> some View {
        LabelDot(label: row.label)
    }

    private func line(_ item: SideItem, _ title: String, row: LabelRow? = nil, @ViewBuilder icon: () -> some View) -> some View {
        let isOn = box.view == item.id, depth = CGFloat(min(row?.depth ?? 0, 6))
        return HStack(spacing: 0) {
            Button {
                // Le doigt qui vient de poser une ligne ne l'ouvre pas.
                guard drag.isFree else { return }
                box.setView(item.id)
                dismiss()
            } label: {
                face(title, count: count(item), isOn: isOn, leading: depth * Drag.indent, trailing: row?.hasChildren == true ? 4 : nil, icon: icon)
            }
            .buttonStyle(.row).accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityAction(named: "Monter") { box.nudge(item, down: false) }
            .accessibilityAction(named: "Descendre") { box.nudge(item, down: true) }
            if let row, row.hasChildren {
                Button { withAnimation(still ? nil : .snappy(duration: 0.2)) { box.toggleLabel(row.id) } } label: {
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted).rotationEffect(.degrees(row.folded ? -90 : 0)).frame(width: 48, height: 46).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityLabel(row.folded ? "Déplier \(title)" : "Replier \(title)")
            }
        }
        .modifier(Movable(drag: drag, item: item, title: title, margin: Self.margin))
    }
}
