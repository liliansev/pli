import PliKit
import SwiftUI

/// Le reste de Gmail : ses dossiers, puis mes libellés. Toucher ouvre ; appuyer longuement prend la ligne pour la ranger ailleurs.
struct FolderSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    @State private var drag = Drag()
    @State private var position = ScrollPosition()
    /// La feuille à ouvrir une fois celle-ci partie : deux à la fois, la seconde ne viendrait pas.
    @State private var next: Panel?
    private static let margin: CGFloat = 20, indent: CGFloat = 24

    var body: some View {
        NavigationStack {
            ScrollView {
                lines
                .padding(.bottom, 24).coordinateSpace(.named("lignes"))
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("panneau")).minY } action: { drag.top = $0; aim() }
                .gesture(Lift { phase, finger in follow(phase, finger) })
            }
            .scrollPosition($position).coordinateSpace(.named("panneau"))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { (drag.width, drag.height) = ($0.width, $0.height) }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { drag.listTop = $0 }
            .safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar(box: box).padding(.vertical, box.notice == nil ? 0 : 8) }
            .background(Theme.background).navigationTitle("Dossiers").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer", systemImage: "xmark") { dismiss() } } }
        }
        // Par-dessus la barre du titre aussi.
        .overlay(alignment: .topLeading) { Held(drag: drag) }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { drag.sheetTop = $0 }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.impact(weight: .medium), trigger: drag.item) { _, now in now != nil }
        .sensoryFeedback(.selection, trigger: drag.spot) { _, now in now != nil }
        .onDisappear { drag.drop(); if let next { app.panel = next } }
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
        Button { if drag.item == nil, !drag.isSettling { run() } } label: { face(title, count: count, isOn: isOn) { Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.primary) } }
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
                guard drag.item == nil, !drag.isSettling else { return }
                box.setView(item.id)
                dismiss()
            } label: {
                face(title, count: count(item), isOn: isOn, leading: depth * Self.indent, trailing: row?.hasChildren == true ? 4 : nil, icon: icon)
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
        .modifier(Mark(drag: drag, item: item, margin: Self.margin, indent: Self.indent))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("lignes")) } action: { drag.rows[item] = (title, $0) }
        .onDisappear { drag.rows[item] = nil }
    }

    /* --- Le geste --- */

    private func follow(_ phase: UIGestureRecognizer.State, _ finger: CGPoint) {
        switch phase {
        case .began:
            let y = finger.y - drag.top
            // Un bouton répond un peu au-delà de ses bords : la ligne éclairée est bien celle qu'on prend.
            // Au-dessus de la première, c'est Inbox, qui ne bouge pas.
            guard y >= drag.rows.values.map(\.frame.minY).min() ?? 0, let (item, row) = drag.rows.min(by: { Self.away($0.value.frame, y) < Self.away($1.value.frame, y) }), Self.away(row.frame, y) < 16 else { return }
            (drag.item, drag.title, drag.finger, drag.start) = (item, row.title, finger, finger.y)
            drag.scrolling = Task { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(16)); scroll() } }
        case .changed:
            guard drag.item != nil else { return }
            drag.finger = finger
            aim()
        case .ended:
            guard let item = drag.item else { return }
            drag.finger = finger
            aim()
            let place = drag.spot?.place
            drag.drop()
            drag.isSettling = true
            Task {
                // Le repère s'efface d'abord, puis la ligne va à sa place.
                try? await Task.sleep(for: .milliseconds(30))
                if let place { withAnimation(still ? nil : .snappy(duration: 0.25)) { box.move(item, to: place) } }
                try? await Task.sleep(for: .milliseconds(150))
                drag.isSettling = false
            }
        default: drag.drop()
        }
    }
    private static func away(_ frame: CGRect, _ y: CGFloat) -> CGFloat { max(frame.minY - y, y - frame.maxY, 0) }
    /// La ligne visée, parmi les siennes : un dossier ne va pas dans les libellés. Au-delà de la dernière, c'est la dernière.
    private func aim() {
        guard let item = drag.item else { return }
        let y = drag.finger.y - drag.top
        let near = drag.rows.filter { $0.key.kind == item.kind }.min { Self.away($0.value.frame, y) < Self.away($1.value.frame, y) }
        var next: Drag.Spot?
        if let (over, row) = near, over != item {
            let part = min(max((y - row.frame.minY) / max(row.frame.height, 1), 0), 1)
            if item.kind == .label {
                let rows = box.labelRows
                next = rows.first { $0.id == over.id }.flatMap { LabelRow.landing(of: item.id, over: $0, in: rows, y: part, depth: Int(max(0, drag.finger.x - Self.margin) / Self.indent)) }
                    .map { Drag.Spot(over: over, place: $0.place, depth: $0.depth) }
            } else { next = Drag.Spot(over: over, place: part < 0.5 ? .before(over.id) : .after(over.id)) }
        }
        if drag.spot != next { drag.spot = next }
    }
    /// Près d'un bord, la liste avance d'elle-même, si le doigt y est allé : une ligne prise là ne se sauve pas. Elle s'arrête au bout des siennes.
    private func scroll() {
        guard let item = drag.item else { return }
        let mine = drag.rows.filter { $0.key.kind == item.kind }.values.map(\.frame)
        guard let first = mine.map(\.minY).min(), let last = mine.map(\.maxY).max() else { return }
        let y = drag.finger.y, top = min(30, drag.start - 12), bottom = max(drag.height - 30, drag.start + 12)
        // Lentement en touchant le bord, plus vite en s'y enfonçant.
        let step: CGFloat = y < top ? -1 - min((top - y) / 8, 6) : y > bottom ? 1 + min((y - bottom) / 8, 6) : 0
        let now = -drag.top, next = min(max(now + step, first - 60, 0), max(0, last + 60 - drag.height))
        if step != 0, abs(next - now) > 0.5, (next > now) == (step > 0) { position.scrollTo(y: next) }
    }
}

/// La ligne qu'on tient, et où elle se poserait si on la lâchait.
@MainActor @Observable private final class Drag {
    struct Spot: Equatable { var over: SideItem; var place: Landing; var depth = 0 }
    var item: SideItem?
    var spot: Spot?
    var finger = CGPoint.zero
    @ObservationIgnored var title = ""
    @ObservationIgnored var rows: [SideItem: (title: String, frame: CGRect)] = [:]
    /// Le haut des lignes et la taille visible, dans le panneau.
    @ObservationIgnored var top: CGFloat = 0
    @ObservationIgnored var width: CGFloat = 0
    @ObservationIgnored var height: CGFloat = 0
    /// À l'écran : entre les deux, la barre du titre.
    @ObservationIgnored var sheetTop: CGFloat = 0
    @ObservationIgnored var listTop: CGFloat = 0
    /// D'où le doigt est parti.
    @ObservationIgnored var start: CGFloat = 0
    @ObservationIgnored var isSettling = false
    @ObservationIgnored var scrolling: Task<Void, Never>?
    func drop() {
        scrolling?.cancel()
        scrolling = nil
        if item != nil { item = nil }
        if spot != nil { spot = nil }
    }
}

/// L'appui long de l'iPhone, suivi jusqu'au bout. Celui de SwiftUI empêcherait la liste de défiler.
private struct Lift: UIGestureRecognizerRepresentable {
    var follow: (UIGestureRecognizer.State, CGPoint) -> Void
    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.35
        press.delegate = context.coordinator
        return press
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Alone { Alone() }
    /// Une ligne tenue ne fait ni défiler la liste, ni grandir le panneau.
    final class Alone: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ press: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { !(other is UIPanGestureRecognizer) }
    }
    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) { follow(press.state, context.converter.location(in: .named("panneau"))) }
}

/// Le nom qui suit le doigt, un peu au-dessus : on le lit sans soulever la main.
private struct Held: View {
    var drag: Drag
    var body: some View {
        if drag.item != nil {
            let finger = drag.finger
            Text(drag.title).font(.pli(15, 650)).lineLimit(1).foregroundStyle(Theme.onPrimary).padding(.horizontal, 18).frame(height: 44).background(Theme.primary, in: .capsule).shadow(color: .black.opacity(0.25), radius: 12, y: 5)
                .frame(maxWidth: 280).fixedSize().visualEffect { [wide = drag.width, under = drag.listTop - drag.sheetTop] tag, size in tag.offset(x: min(max(finger.x - size.size.width / 2, 12), max(12, wide - size.size.width - 12)), y: max(finger.y + under - size.size.height - 22, 6)) }
                .allowsHitTesting(false).accessibilityHidden(true).transition(.opacity)
        }
    }
}

/// Un trait là où la ligne se glisserait, un cadre quand elle entrerait dedans. Seul à se redessiner pendant le geste.
private struct Mark: ViewModifier {
    var drag: Drag
    var item: SideItem
    var margin: CGFloat
    var indent: CGFloat
    func body(content: Content) -> some View {
        content.opacity(drag.item == item ? 0.35 : 1).overlay {
            if let spot = drag.spot, spot.over == item {
                Group {
                    if case .inside = spot.place { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.primary.opacity(0.1)).strokeBorder(Theme.primary, lineWidth: 2).padding(.horizontal, 8) }
                    else {
                        // Devant une autre ligne que celle-ci : c'est la première d'un groupe ouvert, juste dessous.
                        Capsule().fill(Theme.primary).frame(height: 4).padding(.leading, margin + CGFloat(min(spot.depth, 6)) * indent).padding(.trailing, margin)
                            .frame(maxHeight: .infinity, alignment: spot.place == .before(item.id) ? .top : .bottom)
                    }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
