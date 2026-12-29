import PliKit
import SwiftUI

/// Tout ce qu'il y a dans Pli : les écrans, puis le reste de Gmail. Toucher ouvre ; appuyer longuement prend un dossier, une vue ou un libellé pour le ranger ailleurs.
struct SideBar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    @State private var drag = Drag()
    private static let margin: CGFloat = 20

    var body: some View {
        VStack(spacing: 0) {
            top
            MovableList(box: box, drag: drag, margin: Self.margin) { box.labelRows } content: { lines.padding(.top, 10).padding(.bottom, 24) }
                .scrollIndicators(.hidden)
                // Une ligne qui monte s'efface sous l'en-tête, sans s'y couper.
                .overlay(alignment: .top) { LinearGradient(colors: [Theme.chat, Theme.chat.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 18).allowsHitTesting(false) }
        }
        .overlay(alignment: .bottom) { NoticeBar(box: box).padding(.bottom, 8) }
        .modifier(Holding(drag: drag))
    }

    /// À qui est cette boîte, et les réglages.
    private var top: some View {
        HStack(spacing: 12) {
            Envelope(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(box.me.name).font(.pli(15, 700))
                Text(box.me.email).font(.pli(12)).foregroundStyle(Theme.muted).truncationMode(.middle)
            }.lineLimit(1).accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button { app.showsSettings = true } label: { Image(systemName: "gearshape").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.foreground).frame(width: 44, height: 44).contentShape(.circle) }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Réglages")
        }.padding(.leading, Self.margin).padding(.trailing, 12).padding(.top, 4).padding(.bottom, 8).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var lines: some View {
        let labels = box.labelRows
        return VStack(alignment: .leading, spacing: 0) {
            place(.inbox, count: box.unread(Folder.inbox.rawValue))
            place(.home)
            place(.todos, count: box.dueTodos.count)
            place(.people)
            head("Dossiers")
            ForEach(box.sideFolders, id: \.self) { folder in line(SideItem(.folder, folder.rawValue), folder.title) { icon(folder.symbol) } }
            head("Ranger Inbox")
            plain("Faire le ménage", "sparkles") { leave { app.panel = .clutter } }
            plain("Repartir à neuf", "sunrise") { leave { Task { await box.recallFresh(); app.panel = .fresh } } }
            if !box.views.isEmpty {
                head("Vues")
                ForEach(box.views) { view in line(SideItem(.view, view.id), view.name) { icon(view.symbol) } }
            }
            if !labels.isEmpty {
                head("Libellés")
                ForEach(labels) { row in line(SideItem(.label, row.id), row.title, row: row) { LabelDot(label: row.label) } }
                Text("Appuie longuement sur une ligne pour la déplacer. Un libellé posé sur un autre se range dedans, dans Gmail aussi.")
                    .font(.pli(13)).foregroundStyle(Theme.muted).padding(.horizontal, Self.margin).padding(.top, 18)
            }
        }
    }
    private func leave(_ run: () -> Void) { app.showsSide = false; run() }
    private func show(_ view: String) { leave { app.place = .inbox; box.setView(view) } }
    private func isOn(_ view: String) -> Bool { app.place == .inbox && box.view == view }

    private func icon(_ symbol: String) -> some View { Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.primary) }
    /// Un des écrans de Pli.
    private func place(_ place: Place, count: Int = 0) -> some View {
        let isOn = place == .inbox ? isOn(Folder.inbox.rawValue) : app.place == place
        return plain(place.title, place.symbol(isOn), count: count, isOn: isOn) { if place == .inbox { show(Folder.inbox.rawValue) } else { leave { app.place = place } } }
    }
    /// Combien attendent là : les non lus d'un libellé ou d'une vue, tous les brouillons. Les autres dossiers n'attendent rien.
    private func count(_ item: SideItem) -> Int {
        switch item.kind { case .label, .view: box.unread(item.id); case .folder where item.id == Folder.draft.rawValue: box.draftCount; default: 0 }
    }
    private func head(_ title: String) -> some View {
        Text(title).font(.pli(13, 700)).foregroundStyle(Theme.muted).padding(.horizontal, Self.margin).padding(.top, 20).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
    }
    /// Une ligne qui reste à sa place.
    private func plain(_ title: String, _ symbol: String, count: Int = 0, isOn: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button { if drag.isFree { run() } } label: { face(title, count: count, isOn: isOn) { icon(symbol) } }
            .buttonStyle(.press).accessibilityAddTraits(isOn ? .isSelected : [])
    }
    private func face(_ title: String, count: Int, isOn: Bool, leading: CGFloat = 0, trailing: CGFloat? = nil, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 12) {
            icon().frame(width: 26).accessibilityHidden(true)
            Text(title).font(.pli(15, isOn ? 700 : 500)).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if count > 0 { Text(count > 999 ? "999+" : "\(count)").font(.pli(14, isOn ? 700 : 500)).monospacedDigit().foregroundStyle(isOn ? Theme.foreground : Theme.muted) }
        }.padding(.leading, Self.margin + leading).padding(.trailing, trailing ?? Self.margin + 4).padding(.vertical, 6).frame(minHeight: 44)
            .background { if isOn { Capsule().fill(Theme.primary.opacity(0.1)).padding(.horizontal, 8) } }.contentShape(.rect)
    }

    private func line(_ item: SideItem, _ title: String, row: LabelRow? = nil, @ViewBuilder icon: () -> some View) -> some View {
        let isOn = isOn(item.id), depth = CGFloat(min(row?.depth ?? 0, 6))
        return HStack(spacing: 0) {
            // Le doigt qui vient de poser une ligne ne l'ouvre pas.
            Button { if drag.isFree { show(item.id) } } label: { face(title, count: count(item), isOn: isOn, leading: depth * Drag.indent, trailing: row?.hasChildren == true ? 4 : nil, icon: icon) }
                .buttonStyle(.press).accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityAction(named: "Monter") { box.nudge(item, down: false) }
                .accessibilityAction(named: "Descendre") { box.nudge(item, down: true) }
            if let row, row.hasChildren {
                Button { withAnimation(still ? nil : .snappy(duration: 0.2)) { box.toggleLabel(row.id) } } label: {
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted).rotationEffect(.degrees(row.folded ? -90 : 0)).frame(width: 48, height: 44).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityLabel(row.folded ? "Déplier \(title)" : "Replier \(title)")
            }
        }
        .modifier(Movable(drag: drag, item: item, title: title, margin: Self.margin))
    }
}
