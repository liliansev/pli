import AppKit
import PliKit
import SwiftUI

/// Les petits sons du tri. Rien ailleurs, et rien du tout si on les coupe.
enum Sounds {
    static let key = "sortingSounds"
    /// Ouvrir la sortie audio prend jusqu'à un tiers de seconde : jamais sur le fil qui répond aux touches.
    private static let line = DispatchQueue(label: "app.pli.mac.sons", qos: .userInitiated)
    static func play(isEnd: Bool) {
        guard UserDefaults.standard.object(forKey: key) == nil || UserDefaults.standard.bool(forKey: key) else { return }
        line.async {
            guard let sound = NSSound(named: isEnd ? "Glass" : "Pop") else { return }
            sound.stop()
            sound.volume = isEnd ? 0.35 : 0.22
            sound.play()
        }
    }
}

/// Sous la discussion : combien il en reste, et ce qu'on peut en faire. Pendant qu'on écrit, les lettres sont du texte : les gestes s'effacent, et l'envoi est le seul bouton qui appelle.
struct SortBar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var sorting: Sorting
    @State private var cheers = false
    /// « Réglé en 1 min 12 », le temps de le lire.
    @State private var verdict: String?
    static let height: CGFloat = 62

    private enum Room { case full, titles, icons, tight }

    var body: some View {
        ViewThatFits(in: .horizontal) { row(.full); row(.titles); row(.icons); row(.tight) }
        .padding(.horizontal, 16).frame(height: Self.height).frame(maxWidth: 1000).frame(maxWidth: .infinity).background { Theme.background.ignoresSafeArea() }
        .overlay(alignment: .top) { Theme.border.frame(height: 1) }
        .onChange(of: sorting.steps.count) { old, now in
            if now > old { cheer(); verdict = sorting.steps.last?.sprinted.map { "Réglé en \(Sorting.brief($0))" } } else { verdict = nil }
        }
        .task(id: verdict.map { _ in sorting.steps.count }) {
            guard let verdict else { return }
            AccessibilityNotification.Announcement(verdict).post()
            try? await Task.sleep(for: .milliseconds(2200))
            if !Task.isCancelled { self.verdict = nil }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Tri")
    }

    private func row(_ room: Room) -> some View {
        // À l'étroit, les mots s'en vont avant les lettres : ce sont elles qui apprennent à aller vite.
        HStack(spacing: room == .tight ? 8 : 12) {
            count(box.sortingRest.count, hasText: room != .tight)
            SprintButton(box: box, sprint: sorting.sprint, verdict: verdict)
            Spacer(minLength: 0)
            if isWriting {
                action("Autres actions", "arrow.uturn.backward", "Échap", room, help: "Revenir aux autres actions, sans perdre ce qui est écrit") { app.focusList += 1 }.fixedSize()
            } else {
                actions(room).fixedSize()
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    IconButton(title: "Revenir à la précédente (K)", symbol: "chevron.left", size: 30) { box.backSorting() }.disabled(isFirst).opacity(isFirst ? 0 : 1).accessibilityHidden(isFirst)
                    action("Laisser", "arrow.right", "J", room, help: box.sortingTodo == nil ? "Laisser dans Inbox et passer à la suivante" : "Laisser dans Inbox, la tâche reste à faire") { box.passSorting() }
                }
            }
        }
    }
    private var isWriting: Bool { app.writingIn != nil && app.writingIn == sorting.at }

    /// Rien derrière : la flèche de retour attend, sa place est gardée.
    private var isFirst: Bool { sorting.queue.first == sorting.at }

    private func count(_ rest: Int, hasText: Bool) -> some View {
        let total = max(1, sorting.queue.count), part = CGFloat(total - rest) / CGFloat(total)
        return HStack(spacing: 9) {
            ZStack {
                Circle().stroke(Theme.accent, lineWidth: 3.5)
                Circle().trim(from: 0, to: part).stroke(Theme.primary, style: StrokeStyle(lineWidth: 3.5, lineCap: .round)).rotationEffect(.degrees(-90))
                Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.primary)
                    .scaleEffect(cheers || still ? 1 : 0.4).opacity(cheers ? 1 : 0)
            }
            .frame(width: 24, height: 24).animation(still ? nil : .snappy(duration: 0.22), value: part)
            if hasText { Text(rest == 1 && !box.isFilling ? "La dernière" : "Encore \(rest)").font(.pli(14, 700)).monospacedDigit()
                .contentTransition(still ? .identity : .numericText(countsDown: true)).animation(still ? nil : .snappy(duration: 0.22), value: rest)
                .fixedSize() }
        }
        .tip("\(plural(sorting.steps.count, "discussion réglée", "discussions réglées")) sur \(sorting.queue.count)")
        .accessibilityElement(children: .ignore).accessibilityLabel(rest == 1 && !box.isFilling ? "La dernière discussion" : "Encore \(plural(rest, "discussion"))")
    }
    private func cheer() {
        withAnimation(still ? nil : .snappy(duration: 0.16)) { cheers = true }
        Task {
            try? await Task.sleep(for: .milliseconds(520))
            withAnimation(.easeOut(duration: 0.2)) { cheers = false }
        }
    }

    /// Le geste le plus probable est mis en avant : répondre si on me demande quelque chose, archiver sinon. Les deux minutes passées, planifier.
    /// Déjà dans mes tâches : rien à noter de plus, et la ranger se fait en cochant, juste au-dessus. Il reste à répondre, ou à laisser.
    private func actions(_ room: Room) -> some View {
        let todo = box.sortingTodo, asks = box.current.map { box.question(in: $0) != nil } == true && todo.map(box.isAnswered) != true
        // Un texte attend juste au-dessus, avec son bouton d'envoi : un seul appel à la fois.
        let begun = sorting.at.map { box.hasReplyText($0) || !box.reply($0).files.isEmpty } == true
        let late = sorting.sprint?.isOver == true && !SprintOver.isWriting(box)
        return HStack(spacing: room == .tight ? 4 : 6) {
            action(begun ? "Continuer" : "Répondre", "arrowshape.turn.up.left", "R", room, leads: asks && !late && !begun, help: begun ? "Continuer ta réponse" : nil) { app.focusReply += 1 }
            if todo == nil {
                action("À faire", "checklist", "T", room, hints: late) { app.plan(box.selected) }
                action("Archiver", "archivebox", "E", room, leads: !asks && !late && !begun) { box.dismiss(box.selected, .archive) }
            }
        }
    }
    private func action(_ title: String, _ symbol: String, _ key: String, _ room: Room, leads: Bool = false, hints: Bool = false, help: String? = nil, _ run: @escaping @MainActor () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 7) {
                if room != .titles { Image(systemName: symbol).font(.system(size: 13, weight: .medium)) }
                if room == .full || room == .titles { Text(title) }
                Text(key).font(.pli(11.5, 650)).opacity(0.75)
            }
        }
        .buttonStyle(PliButton(kind: leads ? .primary : .secondary, isTight: room == .tight))
        .overlay { if hints { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.primary.opacity(0.75), lineWidth: 1.5).allowsHitTesting(false) } }
        .tip("\(help ?? title) (\(key))").accessibilityLabel(help ?? title)
    }
}

/// Le bout du tri. L'enveloppe se ferme, une phrase, un bouton. Une question seulement si c'est à la personne de choisir.
struct SortEnd: View {
    var box: Mailbox
    var sorting: Sorting
    @FocusState private var hasKeys: Bool

    private var passed: Int { box.shown.count { sorting.passed.contains($0.key) } }
    /// Il reste quelque chose à faire d'ici : l'autre bouton continue.
    private var next: String? { sorting.end == .pause ? "Continuer" : sorting.end == .unsure && !box.isOffline ? "Chercher plus loin" : nil }

    var body: some View {
        ZStack {
            Backdrop(seed: "pli")
            VStack(spacing: 0) {
                ClosingEnvelope(closes: sorting.end == .clear).padding(.top, sorting.end == .clear ? -16 : 0).padding(.bottom, 22)
                Text(title).font(.pli(22, 700)).accessibilityAddTraits(.isHeader)
                if !text.isEmpty { Text(text).font(.pli(13.5)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 6) }
                HStack(spacing: 8) {
                    if sorting.end == .looking { ProgressView().controlSize(.small).frame(height: 32) }
                    else if let next {
                        Button("M’arrêter là", action: finish).buttonStyle(.pli)
                        Button(next) { box.continueSorting() }.buttonStyle(.pliPrimary)
                    } else { Button("Terminer", action: finish).buttonStyle(.pliPrimary) }
                }.padding(.top, 24)
            }
            .padding(.horizontal, 32).padding(.vertical, 30).frame(width: 380)
            .background(Theme.background, in: .rect(cornerRadius: 22, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.border) }
        }
        .ignoresSafeArea()
        // La discussion vient de partir avec le clavier : cet écran le reprend, sinon Entrée et Échap ne font rien.
        .holdsKeys($hasKeys)
        .onKeyPress(keys: [.return, .escape, .leftArrow], phases: .down) { press in
            switch press.key {
            case .escape: finish()
            // Comme pendant le tri : la précédente encore dans Inbox.
            case .leftArrow: box.backSorting()
            default: if sorting.end == .looking { return .ignored } else if next != nil { box.continueSorting() } else { finish() }
            }
            return .handled
        }
        .task {
            for _ in 0..<12 where !Task.isCancelled && !hasKeys { hasKeys = true; try? await Task.sleep(for: .milliseconds(30)) }
        }
        // La même barre que pendant le tri : les boutons de la fenêtre ne bougent pas.
        .navigationTitle("").toolbar { ToolbarItem(placement: .navigation) { Button(action: finish) { Image(systemName: "xmark") }.tip("Terminer").accessibilityLabel("Terminer").toolCapsule(isAlone: true) } }
        .onChange(of: sorting.end, initial: true) { AccessibilityNotification.Announcement("\(title). \(text)").post() }
    }

    private var title: String {
        switch sorting.end {
        case .looking: "Je regarde s’il en reste"
        case .pause: "On continue ?"
        case .clear: "Tout est trié"
        case .unsure: "C’est tout pour l’instant"
        }
    }
    private var text: String {
        let count = sorting.steps.count, left = box.sortingLeft
        let done = count == 0 ? nil : "\(plural(count, "discussion réglée", "discussions réglées")) en \(Sorting.duration(sorting.spent))."
        let rest: String? = switch sorting.end {
        case .looking: nil
        case .pause: "Il en reste \(left)\(box.hasMore ? " au moins" : "") dans Inbox."
        case .clear: passed == 0 ? nil : "Tu en as gardé \(passed == 1 ? "une" : "\(passed)") dans Inbox."
        case .unsure: box.isOffline ? "La suite se lira au retour du réseau." : "Je n’ai pas encore lu les e-mails plus anciens."
        }
        return [done, rest].compactMap { $0 }.joined(separator: "\n")
    }
    private func finish() { box.stopSorting() }
}

/// L'enveloppe de Pli. La lettre rentre, le rabat se ferme, le cachet se pose.
struct ClosingEnvelope: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var closes: Bool
    @State private var letter: CGFloat = 0
    @State private var flap: CGFloat = 0
    @State private var seal: CGFloat = 0

    var body: some View {
        Drawing(letter: letter, flap: flap, seal: seal).frame(width: 128, height: 103).accessibilityHidden(true)
            .task(id: closes) {
                // Gmail en a trouvé d'autres : elle se rouvre.
                guard closes else { return (letter, flap, seal) = (0, 0, 0) }
                if still { return (letter, flap, seal) = (1, 1, 1) }
                try? await Task.sleep(for: .milliseconds(180))
                withAnimation(.easeInOut(duration: 0.24)) { letter = 1 }
                try? await Task.sleep(for: .milliseconds(170))
                withAnimation(.easeInOut(duration: 0.26)) { flap = 1 }
                try? await Task.sleep(for: .milliseconds(240))
                withAnimation(.spring(duration: 0.26, bounce: 0.35)) { seal = 1 }
            }
    }


    /// Redessinée à chaque image : le rabat passe devant la lettre au milieu de sa course.
    private struct Drawing: View, @MainActor Animatable {
        var letter: CGFloat
        var flap: CGFloat
        var seal: CGFloat
        var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
            get { .init(letter, .init(flap, seal)) }
            set { (letter, flap, seal) = (newValue.first, newValue.second.first, newValue.second.second) }
        }

        var body: some View {
            GeometryReader { area in
                let (w, h) = (area.size.width, area.size.height)
                let fold = h * 0.484
                ZStack(alignment: .top) {
                    // Le fond de l'enveloppe.
                    ZStack { Theme.primary.opacity(0.16); Lining(motif: .of("pli"), color: Theme.primary.opacity(0.45)) }
                        .frame(height: h * 0.62).mask(alignment: .top) { Rectangle().padding(.top, fold) }
                    if flap < 0.5 { cover(w, fold, peak: fold * (1 - flap * 2), isInside: true) }
                    RoundedRectangle(cornerRadius: 7).fill(Theme.mine).bubbleShadow()
                        .frame(width: w * 0.82, height: h * 0.6).offset(y: h * (0.24 + 0.27 * letter))
                        .mask(alignment: .top) { Rectangle().frame(height: h * 0.94) }
                    Theme.secondary.frame(height: h * 0.52)
                        .clipShape(Triangles(points: [(0, 0), (0.5, 0.58), (1, 0), (1, 1), (0, 1)]))
                        .clipShape(.rect(bottomLeadingRadius: 14, bottomTrailingRadius: 14)).offset(y: h * 0.48)
                    if flap >= 0.5 { cover(w, fold, peak: h * 0.34 * (flap * 2 - 1), isInside: false) }
                    ZStack {
                        Circle().fill(Theme.signal).bubbleShadow()
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.onSignal)
                    }.frame(width: 30, height: 30).scaleEffect(max(0.01, seal)).opacity(min(1, seal * 2)).offset(y: fold + h * 0.34 - 19)
                }.frame(width: w, height: h, alignment: .top).offset(y: -h * 0.12 * flap)
            }
        }

        /// Le rabat : sa doublure tant qu'il est levé, son dos une fois replié. `peak` : la hauteur de sa pointe.
        private func cover(_ w: CGFloat, _ fold: CGFloat, peak: CGFloat, isInside: Bool) -> some View {
            ZStack {
                if isInside { Theme.primary.opacity(0.16); Lining(motif: .of("pli"), color: Theme.primary.opacity(0.45)) }
                else { Theme.secondary; Theme.primary.opacity(0.14) }
            }
            .frame(height: max(0.5, peak))
            .clipShape(Triangles(points: isInside ? [(0, 1), (0.5, 0), (1, 1)] : [(0, 0), (1, 0), (0.5, 1)]))
            .offset(y: isInside ? fold - peak : fold)
        }
    }
    private struct Triangles: Shape {
        var points: [(Double, Double)]
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.addLines(points.map { CGPoint(x: rect.minX + $0.0 * rect.width, y: rect.minY + $0.1 * rect.height) })
            path.closeSubpath()
            return path
        }
    }
}
