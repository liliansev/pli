import PliKit
import SwiftUI

/// « Faire le tri » : une discussion après l'autre, d'une seule main. En haut, combien il en reste ; en bas, ce qu'on en fait.
struct SortView: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox

    var body: some View {
        ZStack {
            Theme.chat.ignoresSafeArea()
            if let sorting = box.sorting {
                if let key = sorting.at { SortStep(box: box, sorting: sorting, key: key).transition(.opacity) }
                else { SortEnd(box: box, sorting: sorting).transition(.opacity) }
            }
        }
        .background {
            if let key = box.sorting?.at {
                GeometryReader { area in
                    NextMail(box: box, width: min(620, area.size.width - 28)).id(key)
                }
            }
        }
        .motion(.easeOut(duration: 0.2), value: box.sorting?.at == nil)
        .onChange(of: box.sorting == nil) { _, isOver in if isOver { app.isSorting = false } }
        // La discussion change sans que rien d'autre ne le dise à qui écoute. Après l'avis de ce qu'on vient de faire, sans le couper.
        .onChange(of: box.sorting?.at) { _, key in
            guard let key else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                guard box.sorting?.at == key, let name = box.identity?.title else { return }
                var text = AttributedString("\(name). \(box.sortingRest.count == 1 ? "La dernière" : "Encore \(box.sortingRest.count)")")
                text.accessibilitySpeechAnnouncementPriority = .low
                AccessibilityNotification.Announcement(text).post()
            }
        }
    }
}

/// Le moteur a déjà lu la carte suivante. La mesurer à la largeur de la bulle
/// puis laisser WebKit la rendre au cache avant le prochain geste.
private struct NextMail: View {
    let box: Mailbox
    let width: CGFloat
    @State private var next: Message?

    var body: some View {
        ZStack {
            if let next {
                MailWeb(box: box, message: next, width: width, isTall: .constant(false), sheet: .constant(nil), preparing: true)
                    .frame(width: width, height: 600)
                    .onPreferenceChange(RenderedMail.self) { ids in
                        if ids.contains(next.id) { self.next = nil }
                    }
            }
        }
        .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        .task(id: Int(width)) {
            next = nil
            guard width > 100 else { return }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            next = await box.nextSortingMail()
        }
    }
}

/// La discussion posée devant soi : où on en est dans sa lecture, et de combien le doigt l'a poussée.
@MainActor @Observable private final class SortPage {
    let key: String
    let scroll = ChatScroll()
    var shift: CGFloat = 0
    /// Relâcher maintenant ferait le geste.
    var isArmed = false
    /// Le geste est fait, la discussion finit de sortir.
    var isLeaving = false
    init(_ key: String) { self.key = key }
}
/// La barre du bas et les messages parlent de la même page, sans attendre un second rendu.
@MainActor private final class SortPages {
    private var last: SortPage?
    func page(_ key: String) -> SortPage {
        if let last, last.key == key { return last }
        let next = SortPage(key)
        last = next
        return next
    }
}

private struct SortStep: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var sorting: Sorting
    var key: String
    @State private var pages = SortPages()
    @State private var focus = 0
    /// La discussion où on écrit : la suivante commence sans clavier.
    @State private var writingIn: String?
    /// Celle qu'on regarde à travers ses deux minutes : le cercle devant, la discussion derrière.
    @State private var timedIn: String?
    private var isWriting: Bool { writingIn == key }
    private var isTimed: Bool { timedIn == key && sorting.sprint?.key == key && !isWriting }
    private static let reach: CGFloat = 88

    /// Une synchro ou « Laisser » peut changer la discussion avant que le doigt se lève.
    private var current: Conversation? {
        guard box.sorting?.id == sorting.id, box.sorting?.at == key, box.openKey == key,
              let conversation = box.current, conversation.key == key else { return nil }
        return conversation
    }

    var body: some View {
        let page = pages.page(key)
        NavigationStack {
            // Le haut et le bas ne bougent pas : seule la discussion s'en va, et la suivante était dessous.
            ZStack {
                Theme.chat.ignoresSafeArea()
                SortHint(page: page, reach: Self.reach, checks: current.map(box.endsTodo) == true, planned: box.sortingTodo != nil)
                    .id(key).transition(.identity)
                ChatMessages(box: box, key: key, isOpen: box.openKey == key, scroll: page.scroll, canWrite: true, write: write)
                    .modifier(Shifted(page: page)).modifier(Arriving())
                    // En dernier : la suivante arrive à sa place, au lieu de revenir de là où l'autre est sortie.
                    .id(key).accessibilityHidden(isTimed)
                if isTimed, let sprint = sorting.sprint { SprintStage(box: box, sprint: sprint) { timedIn = nil }.transition(still ? .opacity : .scale(scale: 0.94).combined(with: .opacity)) }
            }
            .animation(.snappy(duration: 0.3), value: isTimed)
            .gesture(SideDrag(isOn: !isWriting && !page.isLeaving && !isTimed && current != nil) { drag($0, page) })
            .sensoryFeedback(.impact(weight: .medium), trigger: page.isArmed) { _, now in now }
            .safeAreaBar(edge: .bottom, spacing: 0) { bottom(page).chatFloor() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { app.isSorting = false } label: { TopIcon("Arrêter le tri", "xmark") } }
                ToolbarItem(placement: .principal) { heading }
                // En écrivant, la barre du bas laisse sa place à la réponse : le temps se lit ici.
                if let sprint = sorting.sprint, !isTimed {
                    ToolbarItem(placement: .topBarTrailing) { SprintClock(box: box, sprint: sprint) { Text(Sorting.countdown($0)).font(.pli(14, 700)).monospacedDigit().foregroundStyle(Theme.primary).padding(.horizontal, 6).accessibilityLabel("Encore \(Sorting.brief($0))") }.dynamicTypeSize(...DynamicTypeSize.xLarge) }
                }
                ToolbarItem(placement: .topBarTrailing) { Menu { menu } label: { TopIcon("Autres actions", "ellipsis") } }
            }
            .onChange(of: app.focusReply) { write() }
        }
    }
    private func write() {
        writingIn = key
        Task { focus += 1 }
    }

    /// Une réponse lente à partir finit parfois quand on écrit déjà à la suivante.
    private func rest() { if writingIn == key { writingIn = nil } }

    // Le mode Trier garde ses propres gestes, indépendants de ceux de la liste d’Inbox.

    private func drag(_ move: SideDrag.Move, _ page: SortPage) {
        guard !page.isLeaving else { return }
        guard let current else { return reset(page) }
        switch move {
        case .moved(let x):
            page.shift = x
            let armed = abs(x) >= Self.reach
            if armed != page.isArmed { page.isArmed = armed }
        case .ended(let x, let speed):
            let flicked = abs(x) > 44 && abs(speed) > 900 && (speed > 0) == (x > 0)
            guard abs(x) >= Self.reach || flicked else { return reset(page) }
            if x < 0 {
                archive(current, page)
            } else {
                reset(page)
                plan(current)
            }
        }
    }

    private func reset(_ page: SortPage) {
        page.isArmed = false
        withMotion(.snappy(duration: 0.3)) { page.shift = 0 }
    }

    /// Rouvrir la tâche visible, même si d’autres sujets de la personne en ont aussi.
    private func plan(_ conversation: Conversation) {
        if let todo = box.sortingTodo { app.decide(todo) }
        else { app.plan(conversation) }
    }

    /// Comme dans Inbox, une relance revenue se coche avec l’archivage. « Annuler » rétablit les deux.
    private func archive(_ conversation: Conversation, _ page: SortPage) {
        guard !page.isLeaving, current != nil else { return }
        page.isArmed = false
        guard !still else { return box.dismiss([conversation], .archive) }
        page.isLeaving = true
        withAnimation(.easeIn(duration: 0.16)) { page.shift = -520 } completion: {
            if current != nil { box.dismiss([conversation], .archive) }
            if box.sorting?.at == page.key { page.isLeaving = false; reset(page) }
        }
    }

    private var heading: some View {
        let rest = box.sortingRest.count, total = max(1, sorting.queue.count)
        return VStack(spacing: 5) {
            HStack(spacing: 6) {
                Text(box.identity?.title ?? "").font(.pli(15, 700)).lineLimit(1)
                Text(rest == 1 && !box.isFilling ? "la dernière" : "encore \(rest)").font(.pli(13)).monospacedDigit().foregroundStyle(Theme.muted).fixedSize().contentTransition(.numericText(countsDown: true))
            }
            Capsule().fill(Theme.foreground.opacity(0.12)).frame(width: 130, height: 3).overlay(alignment: .leading) { Capsule().fill(Theme.primary).frame(width: 130 * CGFloat(total - rest) / CGFloat(total)) }.accessibilityHidden(true)
        }.animation(.snappy(duration: 0.35), value: rest).dynamicTypeSize(...DynamicTypeSize.xxLarge).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var menu: some View {
        if sorting.queue.first != key { Button("Revenir à la précédente", systemImage: "chevron.left") { box.backSorting() } }
        if let timer = sorting.sprint, !timer.isOver {
            Button("Revoir le compteur", systemImage: "timer") { timedIn = key; writingIn = nil }
            Button("Arrêter le compteur", systemImage: "stop") { box.dropSprint(); timedIn = nil }
        } else {
            Button(sorting.sprint == nil ? "Se donner 2 min" : "Encore 2 min", systemImage: "timer") {
                box.sprint()
                if !isWriting { timedIn = key }
            }
        }
        Button("Garder non lu", systemImage: "envelope.badge") { box.leaveUnread() }
        if let conversation = box.current {
            RuleMenu(people: conversation.people)
            Button("Signaler comme spam", systemImage: "exclamationmark.shield") { box.dismiss([conversation], .spam) }
            Button("Mettre à la corbeille", systemImage: "trash", role: .destructive) { box.dismiss([conversation], .trash) }.tint(.red)
        }
    }

    private func bottom(_ page: SortPage) -> some View {
        VStack(spacing: 0) {
            NoticeBar(box: box).padding(.top, box.notice == nil ? 0 : 8)
            if let conversation = current {
                let todos = box.todos(of: conversation)
                if !todos.isEmpty { TodoStrip(box: box, list: todos) }
                if isWriting { ReplyBar(box: box, key: key, scroll: page.scroll, focus: focus, onSent: { _ in rest() }, onRest: rest).id(key) } else { actions(conversation, page) }
            } else { Color.clear.frame(height: 72) }
        }
    }

    /// Le geste le plus probable est mis en avant : répondre si on me demande quelque chose, archiver sinon.
    private func actions(_ conversation: Conversation, _ page: SortPage) -> some View {
        let todo = box.sortingTodo, asks = box.question(in: conversation) != nil && todo.map(box.isAnswered) != true
        let checks = box.endsTodo(conversation)
        let begun = box.hasReplyText(key) || !box.reply(key).files.isEmpty
        return GlassEffectContainer(spacing: 0) { HStack(spacing: 6) {
            action("Laisser", "arrow.right") { box.passSorting() }
            action(todo == nil ? "À faire" : "Reporter", todo == nil ? "checklist" : "calendar") { plan(conversation) }
            action(begun ? "Continuer" : "Répondre", "arrowshape.turn.up.left", leads: asks || begun) { write() }
            action(checks ? "C’est fait" : "Archiver", checks ? "checkmark.circle" : "archivebox", leads: !asks && !begun) { archive(conversation, page) }
                .accessibilityLabel(checks ? "Cocher et archiver" : "Archiver")
        } }.disabled(page.isLeaving).padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 6).frame(maxWidth: 560)
    }
    private func action(_ title: String, _ symbol: String, leads: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { tile(title) { Image(systemName: symbol).font(.system(size: 18, weight: .medium)) }.foregroundStyle(leads ? Theme.onPrimary : Theme.foreground) }.modifier(Tile(leads: leads))
    }
    private func tile(_ title: String, _ icon: () -> some View) -> some View {
        VStack(spacing: 4) { icon().frame(height: 21); Text(title).font(.pli(12, 600)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) }.padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 56).contentShape(.rect)
    }
    private struct Solid<S: Shape>: ButtonStyle {
        var shape: S
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.background(Theme.primary, in: shape).scaleEffect(configuration.isPressed ? 0.95 : 1).opacity(configuration.isPressed ? 0.8 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
    private struct Tile: ViewModifier {
        var leads: Bool
        private let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        func body(content: Content) -> some View {
            // En couleur pleine : teinté, le verre du bouton d'à côté le reflétait sur son bord.
            Group { if leads { content.buttonStyle(Solid(shape: shape)) } else { content.buttonStyle(.plain).glassEffect(.overChat.interactive(), in: shape) } }.dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityShowsLargeContentViewer()
        }
    }
}

/// La discussion suit le doigt. À part : seul le déplacement se recalcule, pas les messages.
private struct Shifted: ViewModifier {
    var page: SortPage
    func body(content: Content) -> some View { content.offset(x: page.shift).opacity(page.isLeaving ? 0.6 : 1) }
}

/// La discussion gère déjà son apparition. Un second fondu au changement de carte
/// assombrirait aussi les messages qui viennent de se poser.
private struct Arriving: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var isHere = false
    func body(content: Content) -> some View {
        content.scaleEffect(isHere || still ? 1 : 0.96)
            .onAppear { withAnimation(.snappy(duration: 0.24)) { isHere = true } }
    }
}

/// Ce que fera le geste, dans la place que la discussion laisse.
private struct SortHint: View {
    var page: SortPage
    var reach: CGFloat
    var checks: Bool
    var planned: Bool

    var body: some View {
        let shift = page.shift, archives = shift < 0, isReady = page.isArmed || page.isLeaving
        let near = min(1, abs(shift) / reach)
        let icon = archives ? (checks ? "checkmark.circle.fill" : "archivebox.fill") : (planned ? "calendar" : "checklist")
        let title = archives ? (checks ? "Cocher et\narchiver" : "Archiver") : (planned ? "Reporter" : "À faire")
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 21, weight: .semibold)).foregroundStyle(isReady ? Theme.onPrimary : Theme.primary)
                .frame(width: 54, height: 54).background(isReady ? Theme.primary : Theme.bubble, in: .circle)
            Text(title).font(.pli(13, 650)).multilineTextAlignment(.center).foregroundStyle(Theme.foreground)
        }
        .scaleEffect(isReady ? 1.08 : 0.7 + 0.3 * near).opacity(abs(shift) < 12 ? 0 : near)
        .motion(.snappy(duration: 0.18), value: isReady)
        .padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: archives ? .trailing : .leading)
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

/// Un glissement de côté, sans gêner le défilement des messages : dès que le doigt part vers le haut ou le bas, il se retire.
private struct SideDrag: UIGestureRecognizerRepresentable {
    enum Move { case moved(CGFloat), ended(CGFloat, speed: CGFloat) }
    var isOn: Bool
    var run: (Move) -> Void

    final class Judge: NSObject, UIGestureRecognizerDelegate {
        // Si la discussion change sous le doigt, la suivante ne reçoit pas la fin de ce geste.
        var active: ((Move) -> Void)?
        // UIKit remet la translation à zéro quand il reconnaît le geste, parfois
        // bien après le premier contact. Garder la distance réelle dans la fenêtre.
        private var origin = CGPoint.zero

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gesture.numberOfTouches == 0 else { return false }
            origin = touch.location(in: nil)
            return true
        }

        func distance(_ pan: UIPanGestureRecognizer) -> CGPoint {
            let at = pan.location(in: nil)
            return CGPoint(x: at.x - origin.x, y: at.y - origin.y)
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return false }
            let delta = distance(pan)
            return abs(delta.x) > abs(delta.y) * 1.5
        }
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer && other.view is UIScrollView }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }
    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { pan.isEnabled = isOn }
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let judge = context.coordinator
        let x = judge.distance(pan).x
        switch pan.state {
        case .began:
            judge.active = run
            run(.moved(x))
        case .changed:
            judge.active?(.moved(x))
        case .ended, .cancelled, .failed:
            let finish = judge.active
            judge.active = nil
            finish?(pan.state == .ended ? .ended(x, speed: pan.velocity(in: nil).x) : .ended(0, speed: 0))
        default: break
        }
    }
}

/// Le bout du tri : une phrase, un bouton. Une question seulement si c'est à la personne de choisir.
private struct SortEnd: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var sorting: Sorting

    private var next: String? { sorting.end == .pause ? "Continuer" : sorting.end == .unsure && !box.isOffline ? "Chercher plus loin" : nil }

    var body: some View {
        Roomy { VStack(spacing: 0) {
            Spacer(minLength: 24)
            Envelope(width: 104).padding(.bottom, 24)
            Text(title).font(.pliDisplay(22)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            if !text.isEmpty { Text(text).font(.pli(15)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.top, 8) }
            Spacer(minLength: 24)
            NoticeBar(box: box).padding(.horizontal, -16).padding(.bottom, 12)
            if sorting.end == .looking { ReadingProgress().frame(height: 44) }
            else {
                VStack(spacing: 10) {
                    if let next { Button(next) { box.continueSorting() }.buttonStyle(.pli(.strong, wide: true)) }
                    Button(next == nil ? "Terminer" : "M’arrêter là") { app.isSorting = false }.buttonStyle(.pli(next == nil ? .strong : .quiet, wide: true))
                }
            }
        }
        .padding(.horizontal, 28).padding(.bottom, 16).frame(maxWidth: 460) }
        .sensoryFeedback(.success, trigger: sorting.end, condition: { _, now in now == .clear })
        .onChange(of: sorting.end, initial: true) { AccessibilityNotification.Announcement("\(title). \(text)").post() }
    }
    private var title: String {
        switch sorting.end { case .looking: "Je regarde s’il en reste"; case .pause: "On continue ?"; case .clear: "Tout est trié"; case .unsure: "C’est tout pour l’instant" }
    }
    private var text: String {
        let count = sorting.steps.count, passed = box.shown.count { sorting.passed.contains($0.key) }
        let done = count == 0 ? nil : "\(plural(count, "discussion réglée", "discussions réglées")) en \(Sorting.duration(sorting.spent))."
        let rest: String? = switch sorting.end {
        case .looking: nil
        case .pause: "Il en reste \(box.sortingLeft)\(box.hasMore ? " au moins" : "") dans Inbox."
        case .clear: passed == 0 ? nil : "Tu en as gardé \(passed == 1 ? "une" : "\(passed)") dans Inbox."
        case .unsure: box.isOffline ? "La suite se lira au retour du réseau." : "Je n’ai pas encore lu les e-mails plus anciens."
        }
        return [done, rest].compactMap { $0 }.joined(separator: "\n")
    }
}
