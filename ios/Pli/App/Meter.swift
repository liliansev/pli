#if DEBUG
import PliKit
import QuartzCore
import UIKit

/// « -mesure p:adresse » : fait défiler la liste, ouvre cette discussion, la fait défiler et y écrit, puis note le temps que chaque image a coûté.
///
/// Compte le travail du fil principal entre deux attentes. Au-delà de 8,3 ms, un iPhone Pro saute une image à 120 Hz ; au-delà de 16,7 ms, tous.
@MainActor final class Meter {
    /// Le défilement de l'essai compte comme celui d'un doigt.
    static var isScrolling = false
    private var costs: [Double] = []
    private var woke = CACurrentMediaTime()
    private var watch: CFRunLoopObserver?
    private var lines: [String] = []

    func run(_ box: Mailbox, _ app: AppModel, _ key: String) async {
        let main = CFRunLoopGetMain()
        watch = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue, true, .max) { [weak self] _, step in
            MainActor.assumeIsolated {
                guard let self else { return }
                if step == .afterWaiting { self.woke = CACurrentMediaTime() } else { self.costs.append((CACurrentMediaTime() - self.woke) * 1000) }
            }
        }
        CFRunLoopAddObserver(main, watch, .commonModes)
        // Une aide technique qui lit l'écran fait refaire à l'app sa description à chaque changement : à savoir avant de comparer.
        lines.append("VoiceOver : \(UIAccessibility.isVoiceOverRunning ? "allumé" : "éteint")")
        for _ in 0..<200 where box.shown.count < 40 { await rest(50) }
        app.place = .inbox
        await rest(2500)
        // « -seulement discussion » : la liste et les onglets sont passés.
        // « -seulement liste » : on s'arrête avant la discussion.
        let only = UserDefaults.standard.string(forKey: "seulement")
        if only != "discussion" {
            stage("liste")
            await scroll("liste, première descente", 2600, 3)
            await scroll("liste, retour en haut", -2600, 3)
            stage("onglets")
            for place in [Place.home, .todos, .people, .inbox, .home, .todos] { await note("onglet \(place)") { app.place = place; await self.rest(600) } }
        }
        if only == "liste" { return finish(main) }
        stage("ouverture")
        await rest(600)
        await note("ouverture de la discussion") { app.open(key); await self.rest(3500) }
        lines.append("  messages montrés : \(box.displayTimeline.count) sur \(box.timeline.count)")
        await scroll("discussion, remontée", -2600, 3)
        await scroll("discussion, descente", 2600, 3)
        await write(box, app, key)
        for _ in 0..<4 where box.hasOlder { await note("échanges plus anciens") { await box.showOlder(); await self.rest(3500) } }
        lines.append("  messages montrés : \(box.displayTimeline.count) sur \(box.timeline.count)")
        await scroll("longue discussion, remontée", -2600, 3)
        await write(box, app, key)
        finish(main)
    }
    private func finish(_ main: CFRunLoop?) {
        try? lines.joined(separator: "\n").write(to: URL.temporaryDirectory.appending(path: "mesure.txt"), atomically: true, encoding: .utf8)
        CFRunLoopRemoveObserver(main, watch, .commonModes)
    }
    private func write(_ box: Mailbox, _ app: AppModel, _ key: String) async {
        app.focusReply += 1
        await rest(1500)
        stage("frappe \(box.displayTimeline.count)")
        // Dans le champ lui-même, comme le clavier : changer le texte du dehors coûterait bien plus cher.
        let field = field
        await note("frappe de 20 lettres, \(box.displayTimeline.count) messages") { for letter in "Bonjour, voici ce qu" { field?.insertText(String(letter)); await self.rest(40) } }
        box.setReplyText("", key)
        field?.resignFirstResponder()
        await rest(900)
    }
    /// Dit au dehors où en est l'essai, pour qu'un profileur parte au bon moment.
    private func stage(_ name: String) { try? name.write(to: URL.temporaryDirectory.appending(path: "etape.txt"), atomically: true, encoding: .utf8) }
    private func rest(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    private func note(_ name: String, _ work: () async -> Void) async {
        costs = []
        await work()
        let all = costs.sorted(), busy = all.reduce(0, +)
        func at(_ share: Double) -> Double { all.isEmpty ? 0 : all[min(all.count - 1, Int(Double(all.count) * share))] }
        let slow = all.count { $0 > 8.3 }, slower = all.count { $0 > 16.7 }
        let tops = all.suffix(6).reversed().map { String(Int($0)) }.joined(separator: " ")
        lines.append(String(format: "%@ : %d tours, médiane %.1f, 95 %% %.1f, pire %.0f ms, > 8,3 ms : %d, > 16,7 ms : %d, travail %.0f ms, les plus longs : %@", name, all.count, at(0.5), at(0.95), all.last ?? 0, slow, slower, busy, tops))
    }
    /// `speed` en points par seconde.
    private func scroll(_ name: String, _ speed: CGFloat, _ seconds: Double) async {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first, let view = front(window) else { return lines.append("\(name) : rien à faire défiler") }
        let from = view.contentOffset.y
        Self.isScrolling = true
        defer { Self.isScrolling = false }
        await note(name) {
            let start = CACurrentMediaTime()
            let link = Ticker { [weak view] in
                guard let view else { return }
                let top = -view.adjustedContentInset.top, bottom = max(top, view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom)
                let y = min(bottom, max(top, view.contentOffset.y + speed * CGFloat($0)))
                if y != view.contentOffset.y { view.contentOffset.y = y }
            }
            while CACurrentMediaTime() - start < seconds { await self.rest(50) }
            link.stop()
        }
        lines.append("  parcouru : \(Int(abs(view.contentOffset.y - from))) points")
    }
    private var field: UITextView? {
        func find(_ view: UIView) -> UITextView? {
            if let text = view as? UITextView, text.isFirstResponder { return text }
            for one in view.subviews { if let found = find(one) { return found } }
            return nil
        }
        return UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first.flatMap(find)
    }
    /// Celle qui est au milieu de l'écran, et pas la plus longue : la liste reste derrière la discussion.
    private func front(_ window: UIWindow) -> UIScrollView? {
        var view = window.hitTest(CGPoint(x: window.bounds.midX, y: window.bounds.midY), with: nil)
        while let one = view, !((one as? UIScrollView).map { $0.contentSize.height > $0.bounds.height } ?? false) { view = one.superview }
        return view as? UIScrollView
    }
}

private final class Ticker: NSObject {
    private var link: CADisplayLink?
    private let tick: (Double) -> Void
    init(_ tick: @escaping (Double) -> Void) {
        self.tick = tick
        super.init()
        link = CADisplayLink(target: self, selector: #selector(turn))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }
    @objc private func turn(_ link: CADisplayLink) { tick(link.targetTimestamp - link.timestamp) }
    func stop() { link?.invalidate() }
}
#endif
