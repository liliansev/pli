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

/// Sous la discussion : combien il en reste, et ce qu'on peut en faire.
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
            actions(room).fixedSize()
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                IconButton(title: "Revenir à la précédente (K)", symbol: "chevron.left", size: 30) { box.backSorting() }.disabled(isFirst).opacity(isFirst ? 0 : 1).accessibilityHidden(isFirst)
                action("Laisser", "arrow.right", "J", room, help: "Laisser dans Inbox et passer à la suivante") { box.passSorting() }
            }
        }
    }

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
            if hasText { Text(rest == 1 ? "La dernière" : "Encore \(rest)").font(.pli(14, 700)).monospacedDigit()
                .contentTransition(still ? .identity : .numericText(countsDown: true)).animation(still ? nil : .snappy(duration: 0.22), value: rest)
                .fixedSize() }
        }
        .help("\(plural(sorting.steps.count, "discussion réglée", "discussions réglées")) sur \(sorting.queue.count)")
        .accessibilityElement(children: .ignore).accessibilityLabel(rest == 1 ? "La dernière discussion" : "Encore \(rest) discussions")
    }
    private func cheer() {
        withAnimation(still ? nil : .snappy(duration: 0.16)) { cheers = true }
        Task {
            try? await Task.sleep(for: .milliseconds(520))
            withAnimation(.easeOut(duration: 0.2)) { cheers = false }
        }
    }

    /// Le geste le plus probable est mis en avant : répondre si on me demande quelque chose, archiver sinon. Les deux minutes passées, planifier.
    private func actions(_ room: Room) -> some View {
        let row = box.current, asks = row.map { box.question(in: $0) != nil } == true
        let late = sorting.sprint?.isOver == true && !SprintOver.isWriting(box)
        return HStack(spacing: room == .tight ? 4 : 6) {
            action("Répondre", "arrowshape.turn.up.left", "R", room, leads: asks && !late) { app.focusReply += 1 }
            action("À faire", "checklist", "T", room, hints: late) { if let row { app.plan(row) } }
            action("Me le rappeler", "clock", "B", room, hints: late) { app.remind(box.selected) }
            action("Archiver", "archivebox", "E", room, leads: !asks && !late) { box.dismiss(box.selected, .archive) }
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
        .help("\(help ?? title) (\(key))").accessibilityLabel(help ?? title)
    }
}

/// Le bout du tri. Une phrase, l'enveloppe se ferme, et c'est tout.
struct SortEnd: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var sorting: Sorting
    /// Combien de fois on est allé voir plus loin s'il restait quelque chose.
    @State private var looks = 0
    @FocusState private var hasKeys: Bool

    private var left: Int { box.sortingLeft }
    private var passed: Int { sorting.passed.count { key in box.shown.contains { $0.key == key } } }
    /// Gmail a peut-être des discussions plus anciennes : on regarde avant de dire que c'est fini.
    private var isLooking: Bool { left == 0 && box.hasMore && !box.moreFailed && !box.isOffline && looks < 6 }
    private var isClear: Bool { box.isSortingClear }
    /// Plus rien ici, mais Gmail n'a pas encore pu le confirmer.
    private var isUnsure: Bool { !isClear && left == 0 && passed == 0 && box.isOffline }
    /// Ce passage dans mes records, une fois la boîte vraiment vide.
    private var sitting: Journal.Sitting? { box.preferences.keepsRecords ? box.journal.sitting(sorting.id) : nil }
    private var feat: String? {
        guard !isLooking, let sitting else { return nil }
        return switch box.journal.feat(sitting.id) {
        case .fastest: "Nouveau record : jamais aussi vite"
        case .biggest: "Nouveau record : jamais autant d’un coup"
        case nil: nil
        }
    }

    var body: some View {
        ZStack {
            Backdrop(seed: "pli")
            VStack(spacing: 0) {
                ClosingEnvelope(closes: isClear).padding(.bottom, 22)
                Text(title).font(.pli(22, 700)).accessibilityAddTraits(.isHeader)
                Text(text).font(.pli(13.5)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 5)
                if let feat {
                    Label(feat, systemImage: "trophy.fill").font(.pli(12.5, 650)).foregroundStyle(Theme.primary)
                        .padding(.horizontal, 12).frame(height: 28).background(Theme.primary.opacity(0.12), in: .capsule).padding(.top, 14)
                }
                if kinds.count > 1 { tally.padding(.top, 20) }
                buttons.padding(.top, 24)
                more
            }
            .padding(.horizontal, 32).padding(.vertical, 30).frame(width: 400)
            .background(Theme.background, in: .rect(cornerRadius: 22, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.border) }
        }
        .ignoresSafeArea()
        // La discussion vient de partir avec le clavier : cet écran le reprend, sinon Entrée et Échap ne font rien.
        .holdsKeys($hasKeys)
        .onKeyPress(keys: [.return, .escape], phases: .down) { press in
            if press.key == .escape { finish() } else if isLooking { return .ignored } else if left > 0 { box.continueSorting() } else { finish() }
            return .handled
        }
        .task {
            for _ in 0..<12 where !Task.isCancelled && !hasKeys { hasKeys = true; try? await Task.sleep(for: .milliseconds(30)) }
        }
        // La même barre que pendant le tri : les boutons de la fenêtre ne bougent pas.
        .navigationTitle("").toolbar { ToolbarItem(placement: .navigation) { Button(action: finish) { Image(systemName: "xmark") }.help("Terminer").accessibilityLabel("Terminer") } }
        .task(id: "\(box.loaded) \(looks)") {
            guard isLooking else { return }
            await box.loadMore()
            if !Task.isCancelled { looks += 1 }
        }
        .onDisappear { box.lookClutter(false) }
        .onAppear { box.lookClutter(true); AccessibilityNotification.Announcement("\(title) \(text)").post() }
    }

    private var title: String { isLooking ? "Je regarde s’il en reste" : isClear ? "Tout est traité" : left == 0 && !box.hasMore ? "C’est fait" : "Bien avancé" }
    private var text: String {
        let count = sorting.steps.count
        let done = count == 0 ? nil : "\(plural(count, "discussion réglée", "discussions réglées")) en \(Sorting.duration(sorting.spent))."
        let rest: String? = if isLooking { nil }
            else if left > 0 { "Il en reste \(left)\(box.hasMore ? " au moins" : "") dans Inbox." }
            else if box.hasMore, !isUnsure { "Les plus anciennes sont encore à lire." }
            else if passed > 0 { "\(passed == 1 ? "Une seule reste" : "\(passed) restent") dans Inbox, comme tu l’as voulu." }
            else if isUnsure { "Hors connexion : la suite d’Inbox se lira au retour du réseau." }
            else { count == 0 ? "Inbox est vide." : nil }
        return [done, rest].compactMap { $0 }.joined(separator: " ")
    }

    private var kinds: [(name: String, count: Int)] {
        func one(_ move: Sorting.Move, _ one: String, _ many: String) -> (String, Int)? { let count = sorting.count(move); return count == 0 ? nil : (count > 1 ? many : one, count) }
        return [one(.reply, "réponse", "réponses"), one(.todo, "à faire", "à faire"), one(.later, "rappel", "rappels"), one(.archive, "archivée", "archivées"), one(.trash, "jetée", "jetées")].compactMap { $0 }
    }
    private var tally: some View {
        HStack(spacing: 0) {
            ForEach(kinds, id: \.name) { kind in
                VStack(spacing: 1) {
                    Text("\(kind.count)").font(.pli(17, 700)).monospacedDigit()
                    Text(kind.name).font(.pli(12)).foregroundStyle(Theme.muted)
                }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
            }
        }.padding(.vertical, 11).background(Theme.fill, in: .rect(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 8) {
            if isLooking { ProgressView().controlSize(.small).frame(height: 32) }
            else if left > 0 {
                Button("Terminer", action: finish).buttonStyle(.pli)
                Button("Continuer") { box.continueSorting() }.buttonStyle(.pliPrimary)
            } else {
                if passed > 0 { Button(passed == 1 ? "Revoir celle qui reste" : "Revoir celles qui restent") { box.continueSorting(again: true) }.buttonStyle(.pli) }
                // Une Inbox vidée se montre, si on en a envie.
                if passed == 0, let sitting, sitting.isShareable { Button("Partager…") { app.showRecords(sitting) }.buttonStyle(.pli) }
                Button("Terminer", action: finish).buttonStyle(.pliPrimary)
            }
        }
    }
    /// Les conversations sont réglées. Reste ce que personne n'a écrit, et ce qui dort depuis longtemps.
    @ViewBuilder private var more: some View {
        let topics = box.clutter.topics
        if !isLooking, topics > 0 || left > 0 {
            // L'un sous l'autre plutôt que coupés.
            ViewThatFits(in: .horizontal) { HStack(spacing: 4) { others(topics) }; VStack(spacing: 0) { others(topics) } }
                .buttonStyle(.pliQuiet).padding(.top, 8).padding(.bottom, -8)
        }
    }
    @ViewBuilder private func others(_ topics: Int) -> some View {
        if topics > 0 { Button("Newsletters et notifications (\(topics)\(box.clutter.more ? "+" : ""))") { app.clean(.clutter) }.fixedSize() }
        if left > 0 { Button("Repartir à neuf…") { app.clean(.fresh) }.fixedSize() }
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

    static var closed: some View { Drawing(letter: 1, flap: 1, seal: 1) }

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
