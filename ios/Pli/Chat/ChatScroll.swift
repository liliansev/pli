import Observation
import PliKit
import SwiftUI
import UIKit

/// Tient la discussion calée au bon endroit pendant que les messages se chargent.
///
/// SwiftUI ne sait pas rester sur un message précis quand tout grandit autour : on parle directement au défilement du système, comme sur le Mac.
@MainActor @Observable final class ChatScroll {
    enum Pin: Equatable { case start, message(String), bottom, free, fromBottom(CGFloat), held(String, CGFloat), foot(String, CGFloat) }

    /// Loin du dernier message : le bouton pour y revenir apparaît.
    private(set) var isAway = false
    /// Le sujet qu'on est en train de lire : son étiquette reste en haut quand la sienne a défilé. `push` : la fin de son sujet l'emporte.
    struct Stuck: Equatable { var id: String; var push: CGFloat }
    private(set) var stuck: Stuck?
    private(set) var floating: String?
    /// Le blanc au-dessus de l'étiquette qui flotte.
    static let rest: CGFloat = 8
    @ObservationIgnored private(set) var pin = Pin.start
    @ObservationIgnored var firstNew: String?
    /// La personne a rejoint le dernier message.
    @ObservationIgnored var onEnd: () -> Void = {}
    @ObservationIgnored private weak var scroller: UIScrollView?
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []
    @ObservationIgnored private var waits = false
    @ObservationIgnored private var marks: [String: Weak] = [:]
    @ObservationIgnored private var bands: [String: Weak] = [:]
    @ObservationIgnored private var ends: [String: Weak] = [:]
    /// Le sujet du premier message posé, quand son début ne l'est pas encore.
    @ObservationIgnored private var lead: (id: String, view: Weak)?
    @ObservationIgnored private var before: CGFloat = 0
    @ObservationIgnored private var lends = false
    /// Le message qui vient de se déplier, et la ligne où il était coupé, depuis son début.
    @ObservationIgnored private var unfolded: (id: String, cut: CGFloat)?
    private struct Weak { weak var view: UIView? }

    fileprivate func mark(_ id: String, _ view: UIView, _ role: ScrollMark.Role) {
        switch role {
        case .message: marks[id] = Weak(view: view)
        case .band: bands[id] = Weak(view: view)
        case .end: ends[id] = Weak(view: view)
        case .lead: lead = (id, Weak(view: view))
        }
    }
    fileprivate func attach(_ scroller: UIScrollView) {
        guard self.scroller !== scroller else { return }
        self.scroller = scroller
        watches = [
            scroller.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.resized() } },
            scroller.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } },
        ]
        settle()
        settleSoon()
    }

    /// La personne fait défiler, du doigt ou sur son élan.
    private func isLed(_ scroller: UIScrollView) -> Bool {
        #if DEBUG
        if Meter.isScrolling { return true }
        #endif
        return scroller.isTracking || scroller.isDecelerating
    }

    private var inset: UIEdgeInsets { scroller?.adjustedContentInset ?? .zero }
    private var whole: CGFloat { scroller?.contentSize.height ?? 0 }
    private var seen: CGFloat { max(0, (scroller?.bounds.height ?? 0) - inset.top - inset.bottom) }
    private var room: CGFloat { max(0, whole - seen) }
    private var y: CGFloat { (scroller?.contentOffset.y ?? 0) + inset.top }

    /// Laisser SwiftUI installer les repères, puis calculer la position et le sujet
    /// flottant avant de montrer la première image de la discussion.
    func place() async {
        await withCheckedContinuation { done in
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated {
                    self.scroller?.layoutIfNeeded()
                    self.settle()
                    done.resume()
                }
            }
        }
    }

    /// La place disponible a changé : le clavier s'ouvre, le champ grandit, un message arrive.
    func resized() { settleSoon(); settle() }
    /// Les messages ne prennent leur place définitive qu'après l'annonce du changement de taille : on recale une fois tout posé.
    private func settleSoon() {
        guard !waits else { return }
        waits = true
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { self.waits = false; self.settle(); self.release(); self.follow() } }
    }
    /// Le message a sa nouvelle hauteur, et la discussion est tout en bas : les prochains messages la font suivre, comme avant.
    private func release() {
        switch pin { case .held, .foot: break; default: return }
        guard whole != before, room - y < 1 else { return }
        pin = .bottom
        onEnd()
    }
    /// La suite d'un message déplié s'ouvrait sous la barre de réponse : elle monte jusqu'à sa fin, ou jusqu'à laisser la dernière ligne lue en haut de l'écran.
    private func follow() {
        guard let (id, cut) = unfolded, whole != before, let scroller, !scroller.isTracking, let frame = frame(id) else { return }
        unfolded = nil
        let goal = min(frame.maxY + 14 - seen, frame.minY + cut - seen * 0.22)
        guard goal > y + 1 else { return }
        guard goal < room - 1 else { return toBottom() }
        pin = .held(id, frame.minY - goal)
        glide(to: goal)
    }
    private func moved() {
        guard let scroller else { return }
        // La personne défile : c'est elle qui décide.
        if isLed(scroller) {
            pin = room - y < 60 ? .bottom : .free
            unfolded = nil
            if pin == .bottom { onEnd() }
        }
        let away = room - y > 500
        if away != isAway { isAway = away }
        stick()
    }
    private func stick() {
        // La taille a changé, les messages n'ont pas encore pris leur place : l'étiquette clignoterait.
        guard !waits else { return }
        let line = y + Self.rest
        var (above, below): ((id: String, frame: CGRect)?, CGFloat) = (nil, .infinity)
        for (id, band) in bands {
            guard let frame = frame(band.view) else { continue }
            if frame.minY > line - 0.5 { below = min(below, frame.minY) }
            else if frame.minY > above?.frame.minY ?? -.infinity { above = (id, frame) }
        }
        if above == nil, let lead, let frame = frame(lead.view.view), frame.minY <= line { above = (lead.id, frame) }
        let next = above.flatMap { band -> Stuck? in
            let end = min(below, frame(ends[band.id]?.view)?.maxY ?? .infinity)
            return end <= y ? nil : Stuck(id: band.id, push: min(0, (end - line - band.frame.height).rounded()))
        }
        if next != stuck { stuck = next }
        if next?.id != floating { floating = next?.id }
    }

    private func frame(_ id: String) -> CGRect? { frame(marks[id]?.view) }
    private func frame(_ view: UIView?) -> CGRect? {
        guard let view, let scroller, view.window != nil, view.isDescendant(of: scroller) else { return nil }
        return view.convert(view.bounds, to: scroller)
    }
    private func center(_ frame: CGRect) -> CGFloat { frame.minY - max(60, (seen - frame.height) / 2) }

    private func settle() {
        guard let scroller, seen > 0, !isLed(scroller) else { return }
        let target: CGFloat? = switch pin {
        case .free: nil
        case .bottom: room
        // Si tout le nouveau tient à l'écran, on le voit jusqu'au bout. Sinon, on commence par son début, avec un peu de ce qui précède.
        case .start: firstNew.flatMap { frame($0) }.map { Timeline.openingOffset(first: $0.minY, bottom: room, context: 92) } ?? room
        case .message(let id): frame(id).map(center)
        case .fromBottom(let distance): whole - distance
        case .held(let id, let top): frame(id).map { $0.minY - top }
        case .foot(let id, let bottom): frame(id).map { $0.maxY - bottom }
        }
        guard let target else { return stick() }
        let goal = min(max(0, target), room)
        guard abs(goal - y) > 0.5 else { return stick() }
        scroller.contentOffset.y = goal - inset.top
    }
    private func glide(to goal: CGFloat) {
        guard let scroller else { return }
        scroller.setContentOffset(CGPoint(x: 0, y: min(max(0, goal), room) - inset.top), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// Le champ s'ouvre ou grandit : ce à quoi on répond reste juste au-dessus, au lieu de passer dessous.
    func stay() {
        guard pin != .bottom, room - y < 80 else { return }
        pin = .bottom
        onEnd()
    }
    func toBottom() { pin = .bottom; glide(to: room); onEnd() }
    func show(_ id: String) {
        pin = .message(id)
        guard let frame = frame(id) else { return }
        glide(to: center(frame))
    }
    func start(at aim: String?) { pin = aim.map(Pin.message) ?? .start }
    /// Avant d'ajouter des messages au-dessus : ce qu'on lit ne doit pas bouger.
    func holdPlace() { pin = .fromBottom(whole - y) }
    /// Pareil, sans défaire ce qui tient déjà la discussion en place.
    func hold() { if pin == .free { holdPlace(); lends = true } }
    /// Tout est posé : la personne retrouve sa liberté, et un message qui arrive en bas ne déplace pas ce qu'elle lit.
    func letGo() {
        if lends, case .fromBottom = pin { pin = .free }
        lends = false
    }
    /// Du doigt, sur son élan, ou en chemin vers un message : ce n'est pas le moment d'ajouter quoi que ce soit.
    var isMoving: Bool { scroller.map { isLed($0) || $0.isScrollAnimating } ?? true }
    /// Avant qu'un message ne se déplie ou ne se replie : son début reste à sa hauteur, puis la suite vient sous les yeux.
    func hold(_ id: String, folding: Bool) {
        guard let frame = frame(id) else { return }
        before = whole
        unfolded = folding ? nil : (id, frame.height - 44)
        pin = .held(id, folding ? max(frame.minY - y, Self.rest + TopicTag.height + 6) : frame.minY - y)
    }
    /// Avant qu'une signature ne se montre ou ne se cache : le bas du message ne bouge pas, le mot reste sous le doigt.
    func holdFoot(_ id: String) {
        guard let frame = frame(id) else { return }
        before = whole
        pin = .foot(id, frame.maxY - y)
    }
}

/// Repère posé derrière un message, ou derrière tout le contenu.
struct ScrollMark: UIViewRepresentable {
    var scroll: ChatScroll
    var id: String?
    var role = Role.message
    enum Role { case message, band, end, lead }
    final class Mark: UIView {
        var onWindow: (Mark) -> Void = { _ in }
        override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { onWindow(self) } }
    }
    func makeUIView(context: Context) -> Mark {
        let mark = Mark()
        mark.isUserInteractionEnabled = false
        if let id { scroll.mark(id, mark, role) } else {
            mark.onWindow = { [scroll] view in
                var parent = view.superview
                while let next = parent, !(next is UIScrollView) { parent = next.superview }
                if let found = parent as? UIScrollView { scroll.attach(found) }
            }
        }
        return mark
    }
    func updateUIView(_ mark: Mark, context: Context) { if let id { scroll.mark(id, mark, role) } }
}
