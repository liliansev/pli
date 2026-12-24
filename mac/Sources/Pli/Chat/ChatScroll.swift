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
    @ObservationIgnored private var marks: [String: Weak] = [:]
    @ObservationIgnored private var settling = false
    /// Défilements animés en cours : leurs étapes ne viennent pas de la personne.
    @ObservationIgnored private var glides = 0
    @ObservationIgnored private var last = CGSize.zero
    private struct Weak { weak var view: NSView? }

    func mark(_ id: String, _ view: NSView) { marks[id] = Weak(view: view) }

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
        settle()
    }

    private var sizes: CGSize { CGSize(width: scroller?.documentView?.frame.height ?? 0, height: scroller?.contentView.bounds.height ?? 0) }
    private var room: CGFloat { max(0, sizes.width - sizes.height) }
    private var y: CGFloat { scroller?.contentView.bounds.minY ?? 0 }

    @objc private func resized() { settle() }
    @objc private func moved() {
        // Rien n'a changé de taille : c'est la personne qui défile, c'est elle qui décide.
        if !settling, glides == 0, sizes == last { pin = room - y < 60 ? .bottom : .free }
        let away = room - y > 400
        if away != isAway { isAway = away }
    }

    private func frame(_ id: String) -> CGRect? {
        guard let view = marks[id]?.view, let document = scroller?.documentView, view.isDescendant(of: document) else { return nil }
        return view.convert(view.bounds, to: document)
    }
    private func center(_ frame: CGRect) -> CGFloat { frame.minY - max(60, (sizes.height - frame.height) / 2) }

    func settle() {
        guard let scroller, sizes.height > 0 else { return }
        last = sizes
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
        settling = true
        scroller.contentView.scroll(to: NSPoint(x: 0, y: goal))
        scroller.reflectScrolledClipView(scroller.contentView)
        settling = false
        moved()
    }

    private func glide(to goal: CGFloat) {
        guard let scroller else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return settle() }
        glides += 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            scroller.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: min(max(0, goal), room)))
        } completionHandler: { MainActor.assumeIsolated { self.glides -= 1; self.settle() } }
    }
    func toBottom() { pin = .bottom; glide(to: room) }
    func show(_ id: String) {
        guard let frame = frame(id) else { return }
        pin = .message(id)
        glide(to: center(frame))
    }
    func start(at aim: String?) { pin = aim.map(Pin.message) ?? .start }
    /// Avant d'ajouter des messages au-dessus : ce qu'on lit ne doit pas bouger.
    func holdPlace() { pin = .fromBottom(sizes.width - y) }
}

/// Repère posé derrière un message, ou derrière tout le contenu.
struct ScrollMark: NSViewRepresentable {
    var scroll: ChatScroll
    var id: String?
    final class Mark: NSView {
        var onWindow: (Mark) -> Void = { _ in }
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
