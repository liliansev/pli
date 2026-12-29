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
    private static let reach: CGFloat = 104

    var body: some View {
        let page = pages.page(key)
        NavigationStack {
            // Le haut et le bas ne bougent pas : seule la discussion s'en va, et la suivante était dessous.
            ZStack {
                Theme.chat.ignoresSafeArea()
                SortHint(page: page, reach: Self.reach).id(key).transition(.identity)
                ChatMessages(box: box, key: key, isOpen: box.openKey == key, scroll: page.scroll, canWrite: true, write: write)
                    .modifier(Shifted(page: page)).modifier(Arriving())
                    // En dernier : la suivante arrive à sa place, au lieu de revenir de là où l'autre est sortie.
                    .id(key).accessibilityHidden(isTimed)
                if isTimed, let sprint = sorting.sprint { SprintStage(box: box, sprint: sprint) { timedIn = nil }.transition(still ? .opacity : .scale(scale: 0.94).combined(with: .opacity)) }
            }
            .animation(.snappy(duration: 0.3), value: isTimed)
            .gesture(SideDrag(isOn: !isWriting && !page.isLeaving && !isTimed) { drag($0, page) })
            .sensoryFeedback(.impact(weight: .medium), trigger: page.isArmed) { _, now in now }
            .safeAreaBar(edge: .bottom, spacing: 0) { bottom(page).chatFloor() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { app.isSorting = false } label: { TopIcon("Arrêter le tri", "xmark") } }
                ToolbarItem(placement: .principal) { heading }
                // En écrivant, la barre du bas laisse sa place à la réponse : le temps se lit ici.
                if isWriting, let sprint = sorting.sprint {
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

    /* --- Au doigt : vers la gauche, archiver ; vers la droite, à faire. Comme dans la liste. --- */

    private func drag(_ move: SideDrag.Move, _ page: SortPage) {
        // Déjà dans mes tâches : la ranger se fait en cochant, et elle n'est pas à noter deux fois.
        let isFree = box.sortingTodo == nil && box.openKey == key && box.current != nil
        switch move {
        case .moved(let x):
            page.shift = isFree ? x : x * 0.2
            let armed = isFree && abs(x) > Self.reach
            if armed != page.isArmed { page.isArmed = armed }
        case .ended(let x, let speed):
            let flicked = abs(x) > 44 && abs(speed) > 900 && (speed > 0) == (x > 0)
            let isDone = isFree && (abs(x) > Self.reach && (speed == 0 || (speed > 0) == (x > 0) || abs(speed) < 200) || flicked)
            page.isArmed = false
            guard isDone, let conversation = box.current else { return withAnimation(.snappy(duration: 0.3)) { page.shift = 0 } }
            if x < 0 { archive(conversation, page) } else {
                withAnimation(.snappy(duration: 0.3)) { page.shift = 0 }
                app.plan(conversation)
            }
        }
    }
    /// La discussion sort par la gauche, la suivante prend sa place.
    private func archive(_ conversation: Conversation, _ page: SortPage) {
        guard !page.isLeaving else { return }
        guard !still else { return box.dismiss([conversation], .archive) }
        page.isLeaving = true
        withAnimation(.easeIn(duration: 0.16)) { page.shift = -520 } completion: {
            box.dismiss([conversation], .archive)
            // Elle est restée : un refus de Gmail, ou la seule de la file.
            if box.sorting?.at == page.key { page.isLeaving = false; withAnimation(.snappy(duration: 0.3)) { page.shift = 0 } }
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
        Button("Garder non lu", systemImage: "envelope.badge") { box.leaveUnread() }
        if let conversation = box.current {
            Button("Signaler comme spam", systemImage: "exclamationmark.shield") { box.dismiss([conversation], .spam) }
            Button("Mettre à la corbeille", systemImage: "trash", role: .destructive) { box.dismiss([conversation], .trash) }.tint(.red)
        }
    }

    private func bottom(_ page: SortPage) -> some View {
        VStack(spacing: 0) {
            NoticeBar(box: box).padding(.top, box.notice == nil ? 0 : 8)
            if let conversation = box.current, box.openKey == key {
                let todos = box.todos(of: conversation)
                if !todos.isEmpty { TodoStrip(box: box, list: todos) }
                if isWriting { ReplyBar(box: box, key: key, scroll: page.scroll, focus: focus, onSent: { _ in rest() }, onRest: rest).id(key) } else { actions(conversation, page) }
            } else { Color.clear.frame(height: 72) }
        }
    }

    /// Le geste le plus probable est mis en avant : répondre si on me demande quelque chose, archiver sinon.
    /// Déjà dans mes tâches : la ranger se fait en cochant, juste au-dessus. Il reste à répondre, ou à laisser.
    private func actions(_ conversation: Conversation, _ page: SortPage) -> some View {
        let todo = box.sortingTodo, asks = box.question(in: conversation) != nil && todo.map(box.isAnswered) != true
        let begun = box.hasReplyText(key) || !box.reply(key).files.isEmpty
        return GlassEffectContainer(spacing: 0) { HStack(spacing: 6) {
            action("Laisser", "arrow.right") { box.passSorting() }
            if todo == nil { action("À faire", "checklist") { app.plan(conversation) } }
            sprint
            action(begun ? "Continuer" : "Répondre", "arrowshape.turn.up.left", leads: asks || begun) { write() }
            if todo == nil { action("Archiver", "archivebox", leads: !asks && !begun) { archive(conversation, page) } }
        } }.padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 6).frame(maxWidth: 560)
    }
    /// Se donner deux minutes. Lancées, le bouton dit ce qu'il reste ; devant le cercle, il les arrête.
    private var sprint: some View {
        Button {
            guard let now = sorting.sprint, !now.isOver else { box.sprint(); timedIn = key; return }
            if isTimed { box.dropSprint(); timedIn = nil } else { timedIn = key }
        } label: {
            if let now = sorting.sprint, !now.isOver, !isTimed {
                SprintClock(box: box, sprint: now) { left in tile(Sorting.countdown(left)) { SprintRing(part: left / Sorting.sprint, width: 3).frame(width: 20, height: 20) }.accessibilityLabel("Encore \(Sorting.brief(left)). Revenir au compteur") }
            } else {
                let stops = sorting.sprint?.isOver == false
                tile(stops ? "Arrêter" : sorting.sprint == nil ? "2 min" : "+ 2 min") { Image(systemName: stops ? "stop.fill" : "timer").font(.system(size: 18, weight: .semibold)).foregroundStyle(stops ? Theme.foreground : Theme.vivid) }
                    .accessibilityElement(children: .ignore).accessibilityLabel(stops ? "Arrêter le compteur" : sorting.sprint == nil ? "Se donner 2 minutes" : "Encore 2 minutes")
            }
        }.modifier(Tile(leads: false))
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

/// La suivante se pose. Fait à la main : une transition de SwiftUI, interrompue, laissait parfois la discussion invisible.
private struct Arriving: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var isHere = false
    func body(content: Content) -> some View {
        content.scaleEffect(isHere || still ? 1 : 0.96).opacity(isHere ? 1 : 0.2)
            .onAppear { withAnimation(.snappy(duration: 0.24)) { isHere = true } }
    }
}

/// Ce que fera le geste, dans la place que la discussion laisse.
private struct SortHint: View {
    var page: SortPage
    var reach: CGFloat

    var body: some View {
        let shift = page.shift, archives = shift < 0, isReady = page.isArmed || page.isLeaving
        let near = min(1, abs(shift) / reach)
        VStack(spacing: 8) {
            Image(systemName: archives ? "archivebox.fill" : "checklist").font(.system(size: 21, weight: .semibold)).foregroundStyle(isReady ? Theme.onPrimary : Theme.primary)
                .frame(width: 54, height: 54).background(isReady ? Theme.primary : Theme.bubble, in: .circle)
            Text(archives ? "Archiver" : "À faire").font(.pli(13, 650)).foregroundStyle(Theme.foreground)
        }
        .scaleEffect(isReady ? 1.08 : 0.7 + 0.3 * near).opacity(abs(shift) < 12 ? 0 : near)
        .animation(.snappy(duration: 0.18), value: isReady)
        .padding(.horizontal, 20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: archives ? .trailing : .leading)
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

/// Un glissement de côté, sans gêner le défilement des messages : dès que le doigt part vers le haut ou le bas, il se retire.
private struct SideDrag: UIGestureRecognizerRepresentable {
    enum Move { case moved(CGFloat), ended(CGFloat, speed: CGFloat) }
    var isOn: Bool
    var run: (Move) -> Void

    final class Judge: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) * 1.5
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
        let x = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: run(.moved(x))
        case .ended: run(.ended(x, speed: pan.velocity(in: pan.view).x))
        case .cancelled, .failed: run(.ended(0, speed: 0))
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
            if sorting.end == .looking { ProgressView().frame(height: 44) }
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
