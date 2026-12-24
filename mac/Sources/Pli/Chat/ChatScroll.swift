import AppKit
import Observation
import SwiftUI

/// Tient la discussion calée au bon endroit pendant que les messages se chargent.
///
/// SwiftUI ne sait pas rester sur un message précis quand tout grandit autour : on parle directement au défilement du Mac.
@MainActor @Observable final class ChatScroll {
    enum Pin: Equatable { case start, message(String), bottom, free, fromBottom(CGFloat) }

    /// Loin du dernier message : le bouton pour y revenir apparaît.
    private(set) var isAway = false
    @ObservationIgnored private(set) var pin = Pin.start
    /// Le premier message non lu, s'il y en a un.
    @ObservationIgnored var firstNew: String?
    @ObservationIgnored private weak var scroller: NSScrollView?
    @ObservationIgnored private var waits = false
    @ObservationIgnored private var marks: [String: Weak] = [:]
    private struct Weak { weak var view: NSView? }

    fileprivate func mark(_ id: String, _ view: ScrollMark.Mark) {
        marks[id] = Weak(view: view)
        view.onMove = { [weak self] in self?.settleSoon() }
    }

    func attach(_ scroller: NSScrollView) {
        guard self.scroller !== scroller, let document = scroller.documentView else { return }
        self.scroller = scroller
        scroller.contentView.postsBoundsChangedNotifications = true
        scroller.contentView.postsFrameChangedNotifications = true
        document.postsFrameChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: scroller.contentView)
        center.addObserver(self, selector: #selector(resized), name: NSView.frameDidChangeNotification, object: scroller.contentView)
        center.addObserver(self, selector: #selector(resized), name: NSView.frameDidChangeNotification, object: document)
        // Seuls les gestes passent par là, pas les ajustements du système.
        for name in [NSScrollView.willStartLiveScrollNotification, NSScrollView.didLiveScrollNotification] { center.addObserver(self, selector: #selector(scrolled), name: name, object: scroller) }
        settle()
    }

    private var sizes: CGSize { CGSize(width: scroller?.documentView?.frame.height ?? 0, height: scroller?.contentView.bounds.height ?? 0) }
    private var room: CGFloat { max(0, sizes.width - sizes.height) }
    private var y: CGFloat { scroller?.contentView.bounds.minY ?? 0 }

    @objc private func resized() { settle(); settleSoon() }
    /// Les messages ne prennent leur place définitive qu'après l'annonce du changement de taille : on recale une fois tout posé.
    private func settleSoon() {
        guard !waits, pin != .free else { return }
        waits = true
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { self.waits = false; self.settle() } }
    }
    @objc private func moved() {
        let away = room - y > 400
        if away != isAway { isAway = away }
    }

    /// La personne défile : c'est elle qui décide.
    @objc private func scrolled() { pin = room - y < 60 ? .bottom : .free }

    private func frame(_ id: String) -> CGRect? {
        guard let view = marks[id]?.view, let document = scroller?.documentView, view.isDescendant(of: document) else { return nil }
        return view.convert(view.bounds, to: document)
    }
    private func center(_ frame: CGRect) -> CGFloat { frame.minY - max(60, (sizes.height - frame.height) / 2) }

    func settle() {
        guard let scroller, sizes.height > 0 else { return }
        let target: CGFloat? = switch pin {
        case .free: nil
        case .bottom: room
        case .start: firstNew.flatMap(frame).map { $0.minY - 84 } ?? room
        case .message(let id): frame(id).map(center)
        case .fromBottom(let distance): sizes.width - distance
        }
        guard let target else { return }
        let goal = min(max(0, target), room)
        guard abs(goal - y) > 0.5 else { return }
        scroller.contentView.scroll(to: NSPoint(x: 0, y: goal))
        scroller.reflectScrolledClipView(scroller.contentView)
        moved()
    }

    private func glide(to goal: CGFloat) {
        guard let scroller else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return settle() }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            scroller.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: min(max(0, goal), room)))
        } completionHandler: { MainActor.assumeIsolated { self.settle() } }
    }
    func toBottom() { pin = .bottom; glide(to: room) }
    func show(_ id: String) {
        guard let frame = frame(id) else { return }
        pin = .message(id)
        glide(to: center(frame))
    }
    func start(at aim: String?) { pin = aim.map(Pin.message) ?? .start }
    /// Un e-mail se déplie sous les yeux : la lecture reprend où elle en était. Avant de le replier, on remonte à son début, qui ne bougera pas.
    func unfold(_ id: String, _ open: Bool) {
        pin = .free
        guard !open, let scroller, let top = frame(id)?.minY, top - 60 < y else { return }
        scroller.contentView.scroll(to: NSPoint(x: 0, y: max(0, top - 60)))
        scroller.reflectScrolledClipView(scroller.contentView)
        moved()
    }
    /// Avant d'ajouter des messages au-dessus : ce qu'on lit ne doit pas bouger.
    func holdPlace() { pin = .fromBottom(sizes.width - y) }
}

/// Repère posé derrière un message, ou derrière tout le contenu.
struct ScrollMark: NSViewRepresentable {
    var scroll: ChatScroll
    var id: String?
    final class Mark: NSView {
        var onWindow: (Mark) -> Void = { _ in }
        var onMove: () -> Void = {}
        private var watched: NSObjectProtocol?
        /// SwiftUI ne déplace pas cette vue mais l'enveloppe qu'il pose autour : c'est elle qu'on suit.
        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            if let watched { NotificationCenter.default.removeObserver(watched) }
            watched = nil
            guard let superview else { return }
            superview.postsFrameChangedNotifications = true
            watched = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: superview, queue: nil) { [weak self] _ in MainActor.assumeIsolated { self?.onMove() } }
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { onWindow(self) } }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Mark {
        let mark = Mark()
        if let id { scroll.mark(id, mark) }
        else { mark.onWindow = { [scroll] in if let view = $0.enclosingScrollView { scroll.attach(view) } } }
        return mark
    }
    func updateNSView(_ mark: Mark, context: Context) { if let id { scroll.mark(id, mark) } }
}
