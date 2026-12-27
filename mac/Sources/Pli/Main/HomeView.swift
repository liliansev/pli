import PliKit
import SwiftUI

/// L'accueil : ce qui m'attend, rangé par ce qu'il me demande. Les rappels revenus, les choses à faire, les réponses que je dois et celles qu'on me doit.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    @State private var opened: Set<String> = []
    @State private var late = false
    @FocusState private var hasKeys: Bool
    /// Au-delà, la liste dépasserait ce qu'on lit d'un coup d'œil.
    private static let few = 4
    private static let gap: CGFloat = 16

    var body: some View {
        let home = box.home, todos = box.openTodos
        GeometryReader { area in
            let margin: CGFloat = area.size.width < 460 ? 14 : 32
            let isWide = area.size.width >= 760
            let full = min(area.size.width - 2 * margin, isWide ? 1080 : 620)
            ScrollView {
                VStack(alignment: .leading, spacing: Self.gap) {
                    header(home, todos).padding(.bottom, 8)
                    top(full, isWide)
                    lists(home, todos, full, isWide)
                    if !box.homeFiles.isEmpty, !(isWide && fillsGap(home, todos)) { FilesCard(box: box, width: full).transition(.opacity) }
                }
                .frame(width: full).padding(.top, 28).padding(.bottom, 32).frame(maxWidth: .infinity)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .background { Theme.chat.ignoresSafeArea() }
        .animation(still ? nil : .snappy(duration: 0.22), value: home)
        .animation(still ? nil : .snappy(duration: 0.22), value: todos.map(\.id))
        .animation(still ? nil : .easeOut(duration: 0.18), value: box.homeFiles)
        // Les touches de la liste marchent d'ici aussi : N écrit, / cherche, J ouvre la première.
        .holdsKeys($hasKeys).modifier(DiscussionKeys(box: box, detail: true))
        .task(id: app.isCovered) { for _ in 0..<12 where !Task.isCancelled && !app.isCovered && !hasKeys { hasKeys = true; try? await Task.sleep(for: .milliseconds(30)) } }
        .onChange(of: app.focusList) { hasKeys = true }
        .onAppear { box.lookHome(true) }
        .onDisappear { box.lookHome(false) }
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { late = true }
        }
    }

    private func header(_ home: Home, _ todos: [Todo]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(hello).font(.pli(28, 700)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text(Dates.today(box.clock())).font(.pli(14)).foregroundStyle(Theme.muted).lineLimit(1).layoutPriority(-1)
            }
            Text(summary(home, todos)).font(.pli(14.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Une seule grille pour tout l'écran : la colonne de gauche, un peu plus large, porte ce qu'on attend de moi.
    private static func main(_ full: CGFloat) -> CGFloat { ((full - gap) * 0.56).rounded() }

    /// Inbox et la semaine, côte à côte et de la même hauteur.
    @ViewBuilder private func top(_ full: CGFloat, _ isWide: Bool) -> some View {
        let keeps = box.preferences.keepsRecords
        if isWide, keeps {
            let inbox = Self.main(full)
            HStack(spacing: Self.gap) { InboxCard(box: box, width: inbox).frame(width: inbox); WeekCard(box: box) }.fixedSize(horizontal: false, vertical: true)
        } else {
            InboxCard(box: box, width: full)
            if keeps { WeekCard(box: box) }
        }
    }

    private enum Block: Hashable { case reminders, answers, tasks, chases, planned, clutter, files }
    /// Ce qu'on attend de moi à gauche, ce que je suis à droite. Le reste comble la colonne la plus courte.
    /// `even` : à peu près de la même hauteur, leurs dernières cartes finissent sur la même ligne.
    private func columns(_ home: Home, _ todos: [Todo]) -> (left: [Block], right: [Block], even: Bool) {
        func height(_ rows: Int, _ each: CGFloat = 56) -> CGFloat { 48 + CGFloat(min(rows, Self.few + 1)) * each + Self.gap }
        let sizes: [(Block, CGFloat)] = [
            (.reminders, home.reminders.isEmpty ? 0 : height(home.reminders.count)), (.answers, home.answers.isEmpty ? 0 : height(home.answers.count)),
            (.tasks, todos.isEmpty ? 0 : height(todos.count)), (.chases, home.chases.isEmpty ? 0 : height(home.chases.count)),
            (.planned, home.planned.isEmpty ? 0 : height(home.planned.count)), (.clutter, box.clutter.topics > 0 || box.isBehind ? height(1, 44) : 0),
        ].filter { $0.1 > 0 }
        var (left, right): ([Block], [Block]) = ([], []), (tall, other): (CGFloat, CGFloat) = (0, 0)
        for (block, size) in sizes {
            let goesLeft = switch block {
            case .reminders, .answers: true
            // Rien à gauche : la première des deux y va, plutôt qu'une colonne vide.
            case .tasks, .chases: tall == 0
            case .planned, .clutter, .files: tall < other || tall == 0
            }
            if goesLeft { left.append(block); tall += size } else { right.append(block); other += size }
        }
        if right.isEmpty, left.count > 1 {
            let last = left.removeLast(), size = sizes.first { $0.0 == last }?.1 ?? 0
            right.append(last)
            (tall, other) = (tall - size, size)
        }
        // Une colonne bien plus courte que l'autre : les fichiers y prennent la place vide, au lieu d'une rangée de plus.
        if !right.isEmpty, abs(tall - other) > 150, !box.homeFiles.isEmpty {
            if tall < other { left.append(.files); tall += 236 } else { right.append(.files); other += 236 }
        }
        return (left, right, abs(tall - other) <= 150)
    }
    private func fillsGap(_ home: Home, _ todos: [Todo]) -> Bool { let sides = columns(home, todos); return (sides.left + sides.right).contains(.files) }
    @ViewBuilder private func lists(_ home: Home, _ todos: [Todo], _ full: CGFloat, _ isWide: Bool) -> some View {
        let sides = columns(home, todos), all = (sides.left + sides.right).filter { isWide || $0 != .files }
        if home.isEmpty, !home.isReady, !isCut(home) {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 56).opacity(late ? 1 : 0).accessibilityLabel("Recherche de ce qui t’attend")
        }
        if isWide, all.count > 1 {
            let left = Self.main(full), right = full - Self.gap - left
            HStack(alignment: .top, spacing: Self.gap) {
                VStack(spacing: Self.gap) { ForEach(sides.left, id: \.self) { block($0, home, todos, left).environment(\.endsColumn, sides.even && $0 == sides.left.last) } }.frame(width: left)
                VStack(spacing: Self.gap) { ForEach(sides.right, id: \.self) { block($0, home, todos, right).environment(\.endsColumn, sides.even && $0 == sides.right.last) } }.frame(width: right)
            }.fixedSize(horizontal: false, vertical: true)
        } else if all.isEmpty {
            if home.isReady || isCut(home), box.homeFiles.isEmpty { HomeCard { calm } }
        } else { ForEach(all, id: \.self) { block($0, home, todos, full) } }
    }
    @ViewBuilder private func block(_ one: Block, _ home: Home, _ todos: [Todo], _ width: CGFloat) -> some View {
        switch one {
        // Le bouton des mails rapides ne se montre qu'une fois.
        case .reminders: section("Rappels", home.reminders, quick: home.answers.isEmpty)
        case .answers: section("À répondre", home.answers, quick: true)
        case .tasks: tasks(todos)
        case .chases: section("À relancer", home.chases)
        case .planned: planned(home)
        case .clutter: MessCard(box: box, width: width)
        case .files: FilesCard(box: box, width: width)
        }
    }

    private var hello: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let name = box.me.name.split(separator: " ").first.map { " \($0)" } ?? ""
        return ((5..<18).contains(hour) ? "Bonjour" : "Bonsoir") + name
    }
    private func isCut(_ home: Home) -> Bool { !home.isReady && (home.isCut || box.isOffline) }
    private func summary(_ home: Home, _ todos: [Todo]) -> String {
        if home.isEmpty, todos.isEmpty {
            if isCut(home) { return "Gmail ne répond pas. Je regarderai ce qui t’attend dès son retour." }
            return home.isReady ? "Rien ne t’attend pour l’instant." : "Je regarde ce qui t’attend."
        }
        let (back, answers, chases) = (home.reminders.count, home.answers.count, home.chases.count)
        return [
            todos.isEmpty ? nil : todos.count == 1 ? "Une chose à faire." : "\(todos.count) choses à faire.",
            back == 0 ? nil : back == 1 ? "Un rappel est revenu." : "\(back) rappels sont revenus.",
            answers == 0 ? nil : answers == 1 ? "Une personne attend ta réponse." : "\(answers) personnes attendent ta réponse.",
            chases == 0 ? nil : chases == 1 ? "Une \(answers > 0 ? "autre" : "personne") ne t’a pas répondu." : "\(chases) \(answers > 0 ? "autres" : "personnes") ne t’ont pas répondu.",
        ].compactMap { $0 }.joined(separator: " ")
    }

    @ViewBuilder private func section(_ title: String, _ items: [Home.Item], quick: Bool = false) -> some View {
        if !items.isEmpty {
            let all = opened.contains(title) || items.count <= Self.few + 1
            HomeCard {
                HomeTitle(text: title, count: items.count) { if quick, box.quickKeys.count > 1 { runQuick } }
                ForEach(all ? items : Array(items.prefix(Self.few))) { HomeRow(box: box, item: $0) }
                if !all { Button("Voir les \(items.count - Self.few) autres") { opened.insert(title) }.buttonStyle(.pliQuiet) }
            }
        }
    }

    @ViewBuilder private func tasks(_ todos: [Todo]) -> some View {
        if !todos.isEmpty {
            let all = todos.count <= Self.few + 1
            HomeCard {
                HomeTitle(text: "À faire", count: todos.count)
                ForEach(all ? todos : Array(todos.prefix(Self.few))) { TodoRow(box: box, todo: $0) }
                // La suite a sa propre liste, dans la barre latérale.
                if !all { Button("Voir les \(todos.count - Self.few) autres") { box.setView(Folder.todos.rawValue) }.buttonStyle(.pliQuiet) }
            }
        }
    }

    /// Les questions courtes, enchaînées à deux minutes chacune.
    private var runQuick: some View {
        let count = box.quickKeys.count
        return Button { app.sort(only: box.quickKeys, paced: true) } label: {
            Label("\(count) rapides, environ \(Quick.minutes(count)) min", systemImage: "timer").font(.pli(12.5, 650)).foregroundStyle(Theme.primary)
                .padding(.horizontal, 10).frame(height: 26).background(Theme.primary.opacity(0.12), in: .capsule).contentShape(.capsule)
        }.buttonStyle(.pliTouch(13)).fixedSize().help("Les régler d’affilée, 2 minutes chacune")
            .accessibilityLabel("Régler les \(count) mails rapides, environ \(Quick.minutes(count)) minutes")
    }

    private func planned(_ home: Home) -> some View {
        let count = box.pendingReminders.count
        return HomeCard {
            HomeTitle(text: "Rappels à venir", count: count)
            ForEach(home.planned) { HomeRow(box: box, item: $0) }
            if count > home.planned.count { Button("Tout voir") { box.setView(Folder.reminders.rawValue) }.buttonStyle(.pliQuiet).help("Voir tous tes rappels") }
        }
    }

    private var calm: some View {
        VStack(spacing: 6) {
            OpenEnvelope(seed: "pli", width: 104).padding(.vertical, 14)
            hint("Passer d’une discussion à l’autre", "↑ ↓") { box.step(1) }
            hint("Transformer un e-mail en tâche", "T")
            hint("Me rappeler une discussion plus tard", "B")
            hint("Écrire un message", "N") { app.compose() }
            hint("Voir tous les raccourcis", "?") { app.showsShortcuts = true }
        }.frame(maxWidth: 300).frame(maxWidth: .infinity)
    }
}

private struct HomeRow: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var item: Home.Item
    @State private var over = false

    private var isChase: Bool { item.reminder == nil && box.mine.wrote(item.message) }
    /// Un rappel qui dort encore.
    private var isPlanned: Bool { item.reminder?.landed == false }
    private var text: String {
        if let reminder = item.reminder { return !reminder.unlessAnswered ? item.text : isPlanned ? "Sans réponse d’ici là : \(item.text)" : "Toujours pas de réponse : \(item.text)" }
        return item.conversation.kind == .group && !isChase ? "\(firstName(item.message.from)) : \(item.text)" : item.text
    }
    private var date: String {
        if let reminder = item.reminder { return isPlanned ? "\(Dates.dueDay(reminder.due, now: box.clock())), \(Dates.timeOf(reminder.due))" : Dates.list(reminder.due, now: box.clock()) }
        return isChase ? "il y a \(Dates.span(item.message.date, now: box.clock()))" : Dates.list(item.message.date)
    }
    private var spoken: String { "\(item.conversation.title), \(date)" + (item.isQuick ? ", rapide" : "") }
    private var quickMark: some View {
        HStack(spacing: 3) { Image(systemName: "timer").font(.system(size: 9.5, weight: .semibold)); Text("Rapide") }.font(.pli(11, 650)).foregroundStyle(Theme.primary)
            .padding(.horizontal, 6).frame(height: 17).background(Theme.primary.opacity(0.12), in: .capsule).fixedSize().help("Une question courte : 2 minutes devraient suffire")
    }
    private var done: String { item.reminder == nil ? "C’est bon, retirer d’ici" : isPlanned ? "Annuler ce rappel" : "C’est fait" }
    private var later: String { isPlanned ? "Changer la date" : "Me le rappeler" }

    var body: some View {
        let conversation = item.conversation
        Button(action: open) {
            HStack(alignment: .top, spacing: 11) {
                Avatar(kind: conversation.kind, people: conversation.people, isService: conversation.isService, size: 34, ring: over ? Theme.fill : Theme.background).padding(.top, 1)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(conversation.title).font(.pli(13.5, 650)).lineLimit(1)
                        if item.isQuick { quickMark }
                        Spacer(minLength: 0)
                        Text(date).font(.pli(12)).monospacedDigit().foregroundStyle(Theme.muted).lineLimit(1).fixedSize().opacity(over ? 0 : 1)
                    }
                    Text(text).font(.pli(13)).foregroundStyle(Theme.foreground.opacity(0.86)).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, over ? 94 : 0)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(over ? Theme.fill : .clear, in: .rect(cornerRadius: 12, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 12))
        // Hors du bouton : cliquer dessus n'ouvre pas la discussion.
        .overlay(alignment: .trailing) {
            if over {
                HStack(spacing: 2) {
                    if !isChase { IconButton(title: "À faire", symbol: "checklist", size: 30) { plan() } }
                    IconButton(title: later, symbol: "clock", size: 30) { remind() }
                    IconButton(title: done, symbol: isPlanned ? "xmark" : "checkmark", size: 30) { box.settle(item) }
                }.padding(.trailing, 8)
            }
        }
        .onHover { over = $0 }
        .contextMenu {
            if !isChase { Button("À faire…", systemImage: "checklist") { plan() } }
            Button("\(later)…", systemImage: "clock") { remind() }
            Button(done, systemImage: isPlanned ? "xmark" : "checkmark") { box.settle(item) }
        }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel(spoken).accessibilityValue(text)
        .accessibilityAction(.default, open)
        .accessibilityAction(named: "À faire") { plan() }
        .accessibilityAction(named: Text(later)) { remind() }
        .accessibilityAction(named: Text(done)) { box.settle(item) }
    }

    private func plan() { app.plan(item.conversation, message: item.message, only: item.threads) }
    private func remind() { app.remind([item.conversation], only: item.threads) }
    private func open() {
        box.open(item.conversation.key)
        // Une newsletter se lit, elle n'attend pas de réponse.
        guard item.conversation.kind != .channel, !isPlanned else { return }
        // Le champ de réponse n'existe qu'une fois la discussion en place.
        Task { try? await Task.sleep(for: .milliseconds(120)); app.focusReply += 1 }
    }
}

/// Un geste, et la touche qui le fait.
@MainActor @ViewBuilder func hint(_ text: String, _ key: String, _ run: (() -> Void)? = nil) -> some View {
    let line = HStack { Text(text).font(.pli(13)); Spacer(minLength: 12); KeyHint(key) }.accessibilityElement(children: .combine)
    // Ce qui peut se faire tout de suite se clique aussi.
    if let run { Button(action: run) { line.padding(.vertical, 3).contentShape(.rect) }.buttonStyle(.pliTouch(8, spread: 8)).padding(.vertical, -3) } else { line }
}
