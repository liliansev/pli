import AppKit
import PliKit
import SwiftUI

/// Une ligne qu'on déplace à la souris : laquelle, et où elle se poserait si on la lâchait.
/// Les listes de macOS ne disent pas sur quelle ligne on lâche : on suit donc la souris nous-mêmes. Un simple clic leur est rendu tel quel.
@MainActor @Observable final class Shuffle {
    struct Spot: Equatable { var over: SideItem; var place: Landing; var depth = 0 }
    private(set) var spot: Spot?
    /// Le nom qui suit la souris, et où elle est dans la fenêtre.
    private(set) var title: String?
    private(set) var mouse = CGPoint.zero

    @ObservationIgnored private var moved: Handle?
    @ObservationIgnored private var item: SideItem?
    @ObservationIgnored private var press: NSEvent?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var scrolling: Timer?
    @ObservationIgnored fileprivate let handles = NSHashTable<Handle>.weakObjects()

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.takes(event) == true } ? nil : event
        }
    }
    func stop() {
        cancel()
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    private func takes(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            cancel()
            guard let window = event.window, window.isKeyWindow, window.attachedSheet == nil, event.modifierFlags.isDisjoint(with: [.command, .control, .shift, .option]),
                  let handle = handle(at: event.locationInWindow, in: window) else { return false }
            (moved, press) = (handle, event)
            return true
        case .leftMouseDragged:
            guard let press, let moved else { return false }
            let at = event.locationInWindow
            if item == nil {
                guard hypot(at.x - press.locationInWindow.x, at.y - press.locationInWindow.y) > 4 else { return true }
                (item, title) = (moved.item, moved.title)
                scrolling = .scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.scroll() } }
            }
            mouse = at
            aim()
            return true
        case .leftMouseUp:
            guard let press else { return false }
            guard let item else {
                // Ce n'était qu'un clic : la liste le reçoit en entier.
                cancel()
                if let window = press.window { NSApp.postEvent(event, atStart: true); window.sendEvent(press) }
                return true
            }
            mouse = event.locationInWindow
            aim()
            let place = spot?.place, box = moved?.box
            cancel()
            // Le trait s'efface d'abord : dans la même mise à jour, la liste oublie parfois de redessiner le nouvel ordre.
            if let place, let box {
                Task {
                    try? await Task.sleep(for: .milliseconds(30))
                    withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .snappy(duration: 0.2)) { box.move(item, to: place) }
                }
            }
            return true
        default:
            guard item != nil else { return false }
            if event.keyCode == 53 { cancel() }
            return true
        }
    }
    private func cancel() {
        scrolling?.invalidate()
        (scrolling, moved, item, press) = (nil, nil, nil, nil)
        if title != nil { title = nil }
        if spot != nil { spot = nil }
    }

    /// La ligne sous la souris, si rien ne la couvre.
    private func handle(at point: CGPoint, in window: NSWindow) -> Handle? {
        guard let root = window.contentView?.superview ?? window.contentView, let hit = root.hitTest(root.convert(point, from: nil)) else { return nil }
        return handles.allObjects.first { $0.window === window && $0.enclosingScrollView === hit.enclosingScrollView && $0.convert($0.onScreen, to: nil).contains(point) }
    }
    /// Entre deux lignes il y a un vide : la plus proche compte. Un groupe, lui, vise le titre le plus proche.
    private func aim() {
        guard let item, let window = press?.window else { return }
        let near = handles.allObjects.compactMap { handle -> (Handle, CGRect, CGFloat)? in
            guard handle.window === window, handle.item.kind == item.kind, !handle.onScreen.isEmpty else { return nil }
            let frame = handle.convert(handle.bounds, to: nil), away = max(frame.minY - mouse.y, mouse.y - frame.maxY, 0)
            guard mouse.x > frame.minX - 40, mouse.x < frame.maxX + 40, item.kind == .group || away < 14 else { return nil }
            return (handle, frame, away)
        }.min { $0.2 < $1.2 }
        let next = near.flatMap { handle, frame, _ in handle.spot(for: item, x: mouse.x - frame.minX, y: min(max((frame.maxY - mouse.y) / max(frame.height, 1), 0), 1)) }
        if spot != next { spot = next }
    }
    /// Près d'un bord, la liste avance d'elle-même.
    private func scroll() {
        guard let scroll = moved?.enclosingScrollView ?? handles.allObjects.first(where: { $0.window === press?.window })?.enclosingScrollView, let page = scroll.documentView else { return }
        let clip = scroll.contentView, inset = scroll.contentInsets, frame = scroll.convert(scroll.bounds, to: nil)
        let above = frame.maxY - inset.top - mouse.y, below = mouse.y - frame.minY - inset.bottom
        let step: CGFloat = above < 24 ? -5 : below < 24 ? 5 : 0, low = -inset.top, high = max(low, page.frame.height - clip.bounds.height + inset.bottom)
        let next = min(max(clip.bounds.minY + step, low), high)
        guard step != 0, next != clip.bounds.minY else { return }
        clip.scroll(to: CGPoint(x: clip.bounds.minX, y: next))
        scroll.reflectScrolledClipView(clip)
        aim()
    }

    /// Le repère invisible d'une ligne : où elle est, et ce qu'elle accepte.
    fileprivate final class Handle: NSView {
        var item = SideItem(.line, ""), title = "", rows: [LabelRow] = [], margin: CGFloat = 0, indent: CGFloat = 1
        var box: Mailbox?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func spot(for moved: SideItem, x: CGFloat, y: Double) -> Spot? {
            guard moved != item, let box else { return nil }
            switch item.kind {
            case .label:
                guard let row = rows.first(where: { $0.id == item.id }) else { return nil }
                return LabelRow.landing(of: moved.id, over: row, in: rows, y: y, depth: Int(max(0, x - margin) / indent)).map { Spot(over: item, place: $0.place, depth: $0.depth) }
            // Un groupe prend la place de celui qu'on vise.
            case .group:
                let order = box.sideGroups.map(\.rawValue)
                guard let from = order.firstIndex(of: moved.id), let to = order.firstIndex(of: item.id) else { return nil }
                return Spot(over: item, place: from < to ? .after(item.id) : .before(item.id))
            default: return Spot(over: item, place: y < 0.5 ? .before(item.id) : .after(item.id))
            }
        }
    }
}

/// Rend une ligne déplaçable parmi les siennes.
struct Movable: ViewModifier {
    let box: Mailbox
    let shuffle: Shuffle
    let item: SideItem
    let title: String
    /// Les libellés à l'écran : eux seuls peuvent entrer l'un dans l'autre.
    var rows: [LabelRow] = []
    /// Où commence le texte du premier niveau, puis le décalage de chaque niveau.
    var margin: CGFloat = 10
    var indent: CGFloat = 14
    var tint = Color.white

    func body(content: Content) -> some View {
        content.background(Anchor(row: self))
            .overlay { Mark(shuffle: shuffle, item: item, margin: margin, indent: indent, tint: tint) }
            .accessibilityAction(named: "Monter") { box.nudge(item, down: false) }
            .accessibilityAction(named: "Descendre") { box.nudge(item, down: true) }
    }

    private struct Anchor: NSViewRepresentable {
        let row: Movable
        func makeNSView(context: Context) -> Shuffle.Handle { Shuffle.Handle() }
        func updateNSView(_ view: Shuffle.Handle, context: Context) {
            (view.box, view.item, view.title, view.rows, view.margin, view.indent) = (row.box, row.item, row.title, row.rows, row.margin, row.indent)
            row.shuffle.handles.add(view)
        }
    }

    /// Un trait là où la ligne se glisserait, un cadre quand elle entrerait dedans. Seul à se redessiner pendant le geste.
    private struct Mark: View {
        let shuffle: Shuffle
        let item: SideItem
        let margin: CGFloat
        let indent: CGFloat
        let tint: Color
        var body: some View {
            if let spot = shuffle.spot, spot.over == item {
                Group {
                    if isFrame(spot) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(tint, lineWidth: 1.5)
                    } else {
                        // Devant une autre ligne que celle-ci : c'est la première d'un groupe ouvert, juste dessous.
                        Capsule().fill(tint).frame(height: 2.5).padding(.leading, margin + CGFloat(min(spot.depth, 6)) * indent).padding(.trailing, 8)
                            .frame(maxHeight: .infinity, alignment: spot.place == .before(item.id) ? .top : .bottom)
                    }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        private func isFrame(_ spot: Shuffle.Spot) -> Bool { if case .inside = spot.place { true } else { item.kind == .group } }
    }
}

extension NSView {
    /// Ce qu'on voit d'elle. Une vue qui ne se découpe pas annonce sinon une zone plus grande qu'elle.
    var onScreen: CGRect { visibleRect.intersection(bounds) }
}

extension View {
    /// La zone où les lignes se déplacent. Le nom de celle qu'on tient y suit la souris.
    func shuffles(_ shuffle: Shuffle) -> some View {
        overlay { Held(shuffle: shuffle).allowsHitTesting(false).accessibilityHidden(true) }
            .onAppear { shuffle.start() }.onDisappear { shuffle.stop() }
    }
}

private struct Held: View {
    let shuffle: Shuffle
    var body: some View {
        GeometryReader { area in
            if let title = shuffle.title {
                Text(title).font(.pli(13, 600)).lineLimit(1).foregroundStyle(Theme.foreground).padding(.horizontal, 12).frame(height: 30)
                    .background(Theme.background, in: .rect(cornerRadius: 9, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border) }
                    .shadow(color: .black.opacity(0.28), radius: 8, y: 3).fixedSize()
                    .offset(place(in: area))
            }
        }
    }
    /// Un peu sous la souris, à droite : la ligne visée reste lisible.
    private func place(in area: GeometryProxy) -> CGSize {
        let window = area.frame(in: .global), height = NSApp.keyWindow?.contentView?.superview?.bounds.height ?? NSApp.keyWindow?.frame.height ?? 0
        return CGSize(width: shuffle.mouse.x - window.minX + 16, height: height - shuffle.mouse.y - window.minY + 12)
    }
}
