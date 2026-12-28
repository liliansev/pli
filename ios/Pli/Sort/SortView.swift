import PliKit
import SwiftUI

/// « Faire le tri » : une discussion après l'autre, d'une seule main. En haut, combien il en reste ; en bas, ce qu'on en fait.
struct SortView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox

    var body: some View {
        ZStack {
            Theme.chat.ignoresSafeArea()
            if let sorting = box.sorting {
                if let key = sorting.at { SortStep(box: box, sorting: sorting, key: key).id(key).transition(still ? .opacity : .asymmetric(insertion: .move(edge: .trailing), removal: .opacity)) }
                else { SortEnd(box: box, sorting: sorting).transition(.opacity) }
            }
        }
        .animation(still ? nil : .snappy(duration: 0.26), value: box.sorting?.at)
        .onChange(of: box.sorting == nil) { _, isOver in if isOver { app.isSorting = false } }
    }
}

private struct SortStep: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var sorting: Sorting
    var key: String
    @State private var scroll = ChatScroll()
    @State private var focus = 0
    @State private var isWriting = false

    var body: some View {
        NavigationStack {
            ChatMessages(box: box, key: key, scroll: scroll, canWrite: true, write: write)
                .safeAreaBar(edge: .bottom, spacing: 0) { bottom }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Arrêter le tri", systemImage: "xmark") { app.isSorting = false } }
                    ToolbarItem(placement: .principal) { heading }
                    ToolbarItem(placement: .topBarTrailing) { Menu("Autres actions", systemImage: "ellipsis") { menu } }
                }
                .onChange(of: app.focusReply) { write() }
        }
    }
    private func write() {
        isWriting = true
        Task { focus += 1 }
    }

    private var heading: some View {
        let rest = box.sortingRest.count, total = max(1, sorting.queue.count)
        return VStack(spacing: 5) {
            HStack(spacing: 6) {
                Text(box.identity?.title ?? "").font(.pli(16, 700)).lineLimit(1)
                Text(rest == 1 && !box.isFilling ? "la dernière" : "encore \(rest)").font(.pli(14)).monospacedDigit().foregroundStyle(Theme.muted).fixedSize()
            }
            Capsule().fill(Theme.accent).frame(width: 150, height: 4).overlay(alignment: .leading) { Capsule().fill(Theme.primary).frame(width: 150 * CGFloat(total - rest) / CGFloat(total)) }.accessibilityHidden(true)
        }.dynamicTypeSize(...DynamicTypeSize.xxLarge).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var menu: some View {
        if sorting.queue.first != key { Button("Revenir à la précédente", systemImage: "chevron.left") { box.backSorting() } }
        Button("Garder non lu", systemImage: "envelope.badge") { box.leaveUnread() }
        if let conversation = box.current {
            Button("Signaler comme spam", systemImage: "exclamationmark.shield") { box.dismiss([conversation], .spam) }
            Button("Mettre à la corbeille", systemImage: "trash", role: .destructive) { box.dismiss([conversation], .trash) }
        }
    }

    private var bottom: some View {
        VStack(spacing: 0) {
            NoticeBar(box: box).padding(.top, box.notice == nil ? 0 : 8)
            if let conversation = box.current, box.openKey == key {
                let todos = box.todos(of: conversation)
                if !todos.isEmpty { TodoStrip(box: box, list: todos) }
                if isWriting { ReplyBar(box: box, key: key, scroll: scroll, focus: focus, onSent: { _ in isWriting = false }, onRest: { isWriting = false }) } else { actions(conversation) }
            } else { Color.clear.frame(height: 84) }
        }
    }

    /// Le geste le plus probable est mis en avant : répondre si on me demande quelque chose, archiver sinon.
    /// Déjà dans mes tâches : la ranger se fait en cochant, juste au-dessus. Il reste à répondre, ou à laisser.
    private func actions(_ conversation: Conversation) -> some View {
        let todo = box.sortingTodo, asks = box.question(in: conversation) != nil && todo.map(box.isAnswered) != true
        let begun = !box.replyText(key).isEmpty || !box.reply(key).files.isEmpty
        return HStack(spacing: 8) {
            action("Laisser", "arrow.right") { box.passSorting() }
            if todo == nil { action("À faire", "checklist") { app.plan(conversation) } }
            action(begun ? "Continuer" : "Répondre", "arrowshape.turn.up.left", leads: asks || begun) { write() }
            if todo == nil { action("Archiver", "archivebox", leads: !asks && !begun) { box.dismiss([conversation], .archive) } }
        }.padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 6).frame(maxWidth: 560)
    }
    private func action(_ title: String, _ symbol: String, leads: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 6) { Image(systemName: symbol).font(.system(size: 20, weight: .medium)).frame(height: 24); Text(title).font(.pli(14, 650)).lineLimit(1).minimumScaleFactor(0.7) }
                .frame(maxWidth: .infinity, minHeight: 68).foregroundStyle(leads ? Theme.onPrimary : Theme.foreground).contentShape(.rect)
        }.buttonStyle(.plain).glassEffect(leads ? .regular.tint(Theme.primary).interactive() : .regular.interactive(), in: .rect(cornerRadius: 24, style: .continuous)).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Le bout du tri : une phrase, un bouton. Une question seulement si c'est à la personne de choisir.
private struct SortEnd: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var sorting: Sorting

    private var next: String? { sorting.end == .pause ? "Continuer" : sorting.end == .unsure && !box.isOffline ? "Chercher plus loin" : nil }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Envelope(width: 128).padding(.bottom, 30)
            Text(title).font(.pliDisplay(30)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            if !text.isEmpty { Text(text).font(.pli(17)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.top, 8) }
            Spacer()
            NoticeBar(box: box).padding(.horizontal, -16).padding(.bottom, 12)
            if sorting.end == .looking { ProgressView().frame(height: 50) }
            else {
                VStack(spacing: 10) {
                    if let next { Button(next) { box.continueSorting() }.buttonStyle(.pli(.strong, wide: true)) }
                    Button(next == nil ? "Terminer" : "M’arrêter là") { app.isSorting = false }.buttonStyle(.pli(next == nil ? .strong : .quiet, wide: true))
                }
            }
        }
        .padding(.horizontal, 28).padding(.bottom, 16).frame(maxWidth: 460)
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
