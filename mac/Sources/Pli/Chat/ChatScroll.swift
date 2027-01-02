import AppKit
import Observation
import PliKit
import SwiftUI

/// Tient la discussion calée au bon endroit pendant que les messages se chargent.
///
/// SwiftUI ne sait pas rester sur un message précis quand tout grandit autour : on parle directement au défilement du Mac.
@MainActor @Observable final class ChatScroll {
    enum Pin: Equatable { case start, message(String), bottom, free, fromBottom(CGFloat), held(String, CGFloat), foot(String, CGFloat) }

    /// Loin du dernier message : le bouton pour y revenir apparaît.
    private(set) var isAway = false
    /// Le titre de sujet passé au-dessus de l'écran : une copie reste en haut. `push` : la fin de son sujet l'emporte. `gutter` : la barre de défilement, quand elle prend de la place.
    struct Stuck: Equatable { var id: String; var push, gutter: CGFloat }
    private(set) var stuck: Stuck?
    /// Celle qui flotte, à part : sa vraie place ne se redessine pas à chaque pas du défilement.
    private(set) var floating: String?
    /// Le blanc au-dessus de l'étiquette qui flotte.
    static let rest: CGFloat = 8
    @ObservationIgnored private(set) var pin = Pin.start
    /// Le premier message non lu, s'il y en a un.
    @ObservationIgnored var firstNew: String?
    /// La personne a rejoint le dernier message.
    @ObservationIgnored var onEnd: () -> Void = {}
    @ObservationIgnored private weak var scroller: NSScrollView?
    @ObservationIgnored private var cover: NSKeyValueObservation?
    @ObservationIgnored private var waits = false
    /// Un message déjà là, sa hauteur à l'écran, et jusqu'à quand ses déplacements se font en glissant.
    @ObservationIgnored private var ride: (id: String, top: CGFloat, ends: Date)?
    @ObservationIgnored private var marks: [String: Weak] = [:]
    @ObservationIgnored private var bands: [String: Weak] = [:]
    /// Le dernier message de chaque chapitre, rangé sous le nom de son titre.
    @ObservationIgnored private var ends: [String: Weak] = [:]
    /// Les messages en partance, à part : ils disparaissent dès qu'ils sont partis.
    @ObservationIgnored private var leaving: [String: Weak] = [:]
    /// La hauteur de la discussion juste avant qu'un message ne se déplie.
    @ObservationIgnored private var before: CGFloat = 0
    private struct Weak { weak var view: NSView? }

    fileprivate func mark(_ id: String, _ view: ScrollMark.Mark, _ role: ScrollMark.Role) {
        switch role {
        case .message: marks[id] = Weak(view: view)
        case .band: bands[id] = Weak(view: view)
        case .end: ends[id] = Weak(view: view)
        case .leaving: leaving[id] = Weak(view: view)
        }
        view.onMove = { [weak self] in self?.settleSoon() }
        view.onWindow = { [weak self] _ in self?.settleSoon() }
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
        // La zone d'écriture grandit : elle recouvre un peu plus la discussion, sans changer sa taille.
        cover = scroller.contentView.observe(\.contentInsets) { [weak self] _, _ in MainActor.assumeIsolated { self?.settle(); self?.settleSoon() } }
        // Seuls les gestes passent par là, pas les ajustements du système.
        for name in [NSScrollView.willStartLiveScrollNotification, NSScrollView.didLiveScrollNotification] { center.addObserver(self, selector: #selector(scrolled), name: name, object: scroller) }
        settle()
    }

    /// Ce que le nom, en haut, et la zone d'écriture, en bas, recouvrent. Tout le reste se compte entre les deux, là où on lit.
    private var covered: NSEdgeInsets { scroller?.contentView.contentInsets ?? NSEdgeInsets() }
    /// La hauteur de toute la discussion, puis celle qu'on en voit.
    private var sizes: CGSize { CGSize(width: scroller?.documentView?.frame.height ?? 0, height: (scroller?.contentView.bounds.height ?? 0) - covered.top - covered.bottom) }
    private var room: CGFloat { max(0, sizes.width - sizes.height) }
    private var y: CGFloat { (scroller?.contentView.bounds.minY ?? 0) + covered.top }

    @objc private func resized() { settle(); settleSoon() }
    /// Les messages ne prennent leur place définitive qu'après l'annonce du changement de taille : on recale une fois tout posé.
    private func settleSoon() {
        guard !waits else { return }
        waits = true
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { self.waits = false; self.settle(); self.release() } }
    }
    /// Le message a sa nouvelle hauteur, et la discussion est tout en bas : les prochains messages la font suivre, comme avant.
    private func release() {
        switch pin { case .held, .foot: break; default: return }
        guard sizes.width != before, room - y < 1 else { return }
        pin = .bottom
        onEnd()
    }
    @objc private func moved() {
        let away = room - y > 400
        if away != isAway { isAway = away }
        stick()
    }
    private func stick() {
        let line = y + Self.rest
        let gutter = scroller.map { $0.frame.width - $0.contentView.frame.width } ?? 0
        var (above, below): ((id: String, frame: CGRect)?, CGFloat) = (nil, .infinity)
        for (id, band) in bands {
            guard let frame = frame(band.view) else { continue }
            // Un demi-point d'écart, c'est encore à sa place.
            if frame.minY > line - 0.5 { below = min(below, frame.minY) }
            else if frame.minY > above?.frame.minY ?? -.infinity { above = (id, frame) }
        }
        let next = above.flatMap { band -> Stuck? in
            let end = min(below, frame(ends[band.id]?.view)?.maxY ?? .infinity)
            return end <= y ? nil : Stuck(id: band.id, push: min(0, (end - line - band.frame.height).rounded()), gutter: gutter)
        }
        if next != stuck { stuck = next }
        if next?.id != floating { floating = next?.id }
    }

    /// La personne défile : c'est elle qui décide.
    @objc private func scrolled() {
        pin = room - y < 60 ? .bottom : .free
        if pin == .bottom { onEnd() }
    }

    private func frame(_ id: String) -> CGRect? { frame((marks[id] ?? leaving[id])?.view) }
    private func frame(_ view: NSView?) -> CGRect? {
        // L'enveloppe que SwiftUI pose autour du repère prend sa taille avant lui.
        guard let view = view?.superview, let document = scroller?.documentView, view.isDescendant(of: document) else { return nil }
        return view.convert(view.bounds, to: document)
    }
    /// Le message sous la souris, cherché au moment où on le demande : un défilement ou une carte qui se ferme n'annoncent aucun survol.
    func pointed(besides panel: CGFloat = 0) -> String? {
        guard let scroller, let window = scroller.window, let document = scroller.documentView else { return nil }
        var mouse = window.mouseLocationOutsideOfEventStream
        #if DEBUG
        mouse = Pilot.shared.mouse ?? mouse
        #endif
        let spot = document.convert(mouse, from: nil)
        guard mouse.x < window.frame.width - panel, spot.y >= y, spot.y < y + sizes.height, scroller.documentVisibleRect.contains(spot) else { return nil }
        // Le titre d'un sujet a ses propres actions, à sa place comme en haut.
        if let stuck, var band = frame(bands[stuck.id]?.view) { band.origin.y = y + Self.rest + stuck.push; if band.contains(spot) { return nil } }
        return marks.keys.first { frame($0)?.contains(spot) == true && frame(bands[$0]?.view)?.contains(spot) != true }
    }
    private func center(_ frame: CGRect) -> CGFloat { frame.minY - max(60, (sizes.height - frame.height) / 2) }

    func settle() {
        guard let scroller, sizes.height > 0 else { return }
        let target: CGFloat? = switch pin {
        case .free: nil
        case .bottom: room
        // Si tout le nouveau tient à l'écran, on le voit jusqu'au bout. Sinon, on commence par son début, avec un peu de ce qui précède.
        case .start: firstNew.flatMap(frame).map { Timeline.openingOffset(first: $0.minY, bottom: room, context: 84) } ?? room
        case .message(let id): frame(id).map(center)
        case .fromBottom(let distance): sizes.width - distance
        case .held(let id, let top): frame(id).map { $0.minY - top }
        case .foot(let id, let bottom): frame(id).map { $0.maxY - bottom }
        }
        defer { carry() }
        guard let target else { return stick() }
        let goal = min(max(0, target), room)
        guard abs(goal - y) > 0.5 else { return stick() }
        scroller.contentView.scroll(to: NSPoint(x: 0, y: goal - covered.top))
        scroller.reflectScrolledClipView(scroller.contentView)
        moved()
    }

    private func glide(to goal: CGFloat) {
        guard let scroller else { return }
        if Glide.isStill { return settle() }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            scroller.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: min(max(0, goal), room) - covered.top))
        }
        // À l'arrivée, on se cale au point près. Écran en veille, l'animation ne se joue pas : on arrive quand même.
        Task { try? await Task.sleep(for: .milliseconds(320)); settle() }
    }
    /// Un message part, puis change d'état : la discussion glisse à sa nouvelle place au lieu d'y sauter. À appeler avant que l'écran ne change.
    func follow() {
        guard !Glide.isStill, let last = marks.keys.compactMap({ id in frame(id).map { (id: id, frame: $0) } }).max(by: { $0.frame.minY < $1.frame.minY }) else { return }
        ride = (last.id, last.frame.minY - y, Date(timeIntervalSinceNow: 0.6))
    }
    /// Tout est déjà à sa place : seule l'image part de l'ancienne et rejoint la nouvelle. Les écarts successifs s'ajoutent sans à-coup.
    private func carry() {
        guard let ride, let layer = scroller?.documentView?.layer, let frame = frame(ride.id) else { return }
        guard ride.ends > Date() else { return self.ride = nil }
        let top = frame.minY - y, gap = ride.top - top
        guard abs(gap) > 0.5 else { return }
        self.ride?.top = top
        let move = CABasicAnimation(keyPath: "transform.translation.y")
        (move.fromValue, move.toValue, move.isAdditive) = (gap, 0, true)
        (move.duration, move.timingFunction) = (Glide.length, Glide.curve)
        layer.add(move, forKey: nil)
    }

    /// Un message part. De loin, on le rejoint ; déjà en bas, il monte de derrière le champ.
    func leave() {
        guard pin == .bottom || room - y < 60, !Glide.isStill else { return toBottom() }
        follow()
        pin = .bottom
        onEnd()
        settleSoon()
    }
    /// Le champ s'ouvre ou grandit : ce à quoi on répond reste juste au-dessus, au lieu de passer dessous.
    func stay() {
        guard pin != .bottom, room - y < 60 else { return }
        pin = .bottom
        onEnd()
    }
    func toBottom() { pin = .bottom; glide(to: room); onEnd() }
    func show(_ id: String) {
        pin = .message(id)
        // Pas encore à l'écran : on s'y calera dès qu'il aura sa place.
        guard let frame = frame(id) else { return }
        glide(to: center(frame))
    }
    func start(at aim: String?) { pin = aim.map(Pin.message) ?? .start }
    /// Avant d'ajouter des messages au-dessus : ce qu'on lit ne doit pas bouger.
    func holdPlace() { pin = .fromBottom(sizes.width - y) }
    /// Avant qu'un message ne se déplie ou ne se replie : son début reste à sa hauteur, et la lecture continue où elle en était. Replié alors que son début était passé, il revient sous l'étiquette du sujet.
    func hold(_ id: String, folding: Bool) {
        guard let frame = frame(id) else { return }
        before = sizes.width
        pin = .held(id, folding ? max(frame.minY - y, Self.rest + TopicTag.height + 6) : frame.minY - y)
    }
    /// Avant qu'une signature ne se montre ou ne se cache : le bas du message ne bouge pas, le mot reste sous la souris.
    func holdFoot(_ id: String) {
        guard let frame = frame(id) else { return }
        before = sizes.width
        pin = .foot(id, frame.maxY - y)
    }
}

/// Repère posé derrière un message, ou derrière tout le contenu.
struct ScrollMark: NSViewRepresentable {
    var scroll: ChatScroll
    var id: String?
    var role = Role.message
    enum Role { case message, band, end, leaving }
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
        if let id { scroll.mark(id, mark, role) }
        else { mark.onWindow = { [scroll] in if let view = $0.enclosingScrollView { scroll.attach(view) } } }
        return mark
    }
    func updateNSView(_ mark: Mark, context: Context) { if let id { scroll.mark(id, mark, role) } }
}
