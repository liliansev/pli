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

    var body: some View {
        let home = box.home, todos = box.openTodos
        let mine = !home.reminders.isEmpty || !home.answers.isEmpty, others = !todos.isEmpty || !home.chases.isEmpty
        GeometryReader { area in
            // Deux colonnes seulement s'il y a de quoi remplir les deux.
            let isWide = area.size.width >= 820 && mine && others
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header(home, todos)
                    if !mine, !others { nothing(home) }
                    else if isWide {
                        HStack(alignment: .top, spacing: 16) {
                            VStack(spacing: 16) { mail(home) }.frame(maxWidth: .infinity)
                            VStack(spacing: 16) { rest(home, todos) }.frame(maxWidth: .infinity)
                        }
                    } else { VStack(spacing: 16) { mail(home); rest(home, todos) } }
                    footer
                }
                .frame(maxWidth: isWide ? 1020 : 620)
                .padding(.horizontal, area.size.width < 460 ? 14 : 32).padding(.top, 28).padding(.bottom, 32).frame(maxWidth: .infinity)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .background { Theme.chat.ignoresSafeArea() }
        .animation(still ? nil : .snappy(duration: 0.22), value: home)
        .animation(still ? nil : .snappy(duration: 0.22), value: todos.map(\.id))
        // Les touches de la liste marchent d'ici aussi : N écrit, / cherche, J ouvre la première.
        .focusable().focusEffectDisabled().focused($hasKeys).modifier(DiscussionKeys(box: box, detail: true))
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
            Text(hello).font(.pli(28, 700)).accessibilityAddTraits(.isHeader)
            Text(summary(home, todos)).font(.pli(14.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            if callsToSort || box.clutter.topics > 0 || box.isBehind {
                // Côte à côte tant que la place le permet.
                ViewThatFits(in: .horizontal) { HStack(spacing: 8) { tidy }; VStack(alignment: .leading, spacing: 8) { tidy } }.padding(.top, 14)
            }
        }
    }

    @ViewBuilder private func mail(_ home: Home) -> some View {
        // Le bouton des mails rapides ne se montre qu'une fois.
        section("Rappels", home.reminders, quick: home.answers.isEmpty)
        section("À répondre", home.answers, quick: true)
    }
    @ViewBuilder private func rest(_ home: Home, _ todos: [Todo]) -> some View {
        tasks(todos)
        section("À relancer", home.chases)
    }
    @ViewBuilder private func nothing(_ home: Home) -> some View {
        if home.isReady || isCut(home) { HomeCard { calm } }
        else { ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 120).opacity(late ? 1 : 0).accessibilityLabel("Recherche de ce qui t’attend") }
    }

    /// Barre latérale à l'écran, le tri y est déjà.
    private var callsToSort: Bool { !app.hasSidebar && box.toSort.count > 0 }
    @ViewBuilder private var tidy: some View {
        let topics = box.clutter.topics
        if callsToSort { SortCall(box: box, isRow: false).fixedSize() }
        if topics > 0 {
            Button { app.clean(.clutter) } label: {
                HStack(spacing: 8) { Text("Newsletters et notifications"); Text("\(topics)\(box.clutter.more ? "+" : "")").monospacedDigit().opacity(0.7) }
            }.buttonStyle(.pli).fixedSize().help("Les archiver d’un coup, ou s’en désabonner")
        }
        if box.isBehind { Button("Repartir à neuf…") { app.clean(.fresh) }.buttonStyle(.pliQuiet).fixedSize().help("Archiver d’un coup ce qui dort dans Inbox") }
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
                HStack(spacing: 6) {
                    Text(title).font(.pli(14, 700)).accessibilityAddTraits(.isHeader)
                    if items.count > 1 { Text("\(items.count)").font(.pli(12, 600)).monospacedDigit().foregroundStyle(Theme.muted) }
                    if quick, box.quickKeys.count > 1 { Spacer(minLength: 8); runQuick }
                }.frame(minHeight: 26).padding(.horizontal, 10).padding(.bottom, 4)
                ForEach(all ? items : Array(items.prefix(Self.few))) { HomeRow(box: box, item: $0) }
                if !all { Button("Voir les \(items.count - Self.few) autres") { opened.insert(title) }.buttonStyle(.pliQuiet) }
            }
        }
    }

    @ViewBuilder private func tasks(_ todos: [Todo]) -> some View {
        if !todos.isEmpty {
            let all = todos.count <= Self.few + 1
            HomeCard {
                HStack(spacing: 6) {
                    Text("À faire").font(.pli(14, 700)).accessibilityAddTraits(.isHeader)
                    if todos.count > 1 { Text("\(todos.count)").font(.pli(12, 600)).monospacedDigit().foregroundStyle(Theme.muted) }
                }.frame(minHeight: 26).padding(.horizontal, 10).padding(.bottom, 4)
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
        }.buttonStyle(.plain).contentShape(.focusEffect, .capsule).fixedSize().help("Les régler d’affilée, 2 minutes chacune")
            .accessibilityLabel("Régler les \(count) mails rapides, environ \(Quick.minutes(count)) minutes")
    }

    @ViewBuilder private var footer: some View {
        let count = box.pendingReminders.count, keeps = box.preferences.keepsRecords && !box.journal.isEmpty
        if count > 0 || keeps {
            HStack(spacing: 4) {
                if count > 0 {
                    Button { box.setView(Folder.reminders.rawValue) } label: { Label(plural(count, "rappel prévu", "rappels prévus"), systemImage: "clock") }.help("Voir les discussions mises de côté")
                }
                if keeps { Button { app.showRecords() } label: { Label(week, systemImage: "trophy") }.help("Tes records") }
            }.buttonStyle(.pliQuiet)
        }
    }
    private var week: String {
        let replies = box.journal.week(box.clock()).replies
        return replies > 1 ? "\(replies) réponses cette semaine" : "Tes records"
    }

    private var calm: some View {
        VStack(spacing: 6) {
            OpenEnvelope(seed: "pli", width: 104).padding(.vertical, 14)
            hint("Passer d’une discussion à l’autre", "↑ ↓")
            hint("Transformer un e-mail en tâche", "T")
            hint("Mettre une discussion de côté", "B")
            hint("Écrire un message", "N")
            hint("Voir tous les raccourcis", "?")
        }.frame(maxWidth: 300).frame(maxWidth: .infinity)
    }
}

/// Une carte de l'accueil. Quand elle change de hauteur, tout ce qu'elle contient la suit d'un bloc.
private struct HomeCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 2) { content }.padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background, in: shape).clipShape(shape).overlay { shape.strokeBorder(Theme.border) }
            .geometryGroup()
    }
}

private struct HomeRow: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var item: Home.Item
    @State private var over = false

    private var isChase: Bool { item.reminder == nil && box.mine.wrote(item.message) }
    private var text: String {
        if let reminder = item.reminder { return reminder.unlessAnswered ? "Toujours pas de réponse : \(item.text)" : item.text }
        return item.conversation.kind == .group && !isChase ? "\(firstName(item.message.from)) : \(item.text)" : item.text
    }
    private var date: String {
        if let reminder = item.reminder { return Dates.list(reminder.due, now: box.clock()) }
        return isChase ? "il y a \(Dates.span(item.message.date, now: box.clock()))" : Dates.list(item.message.date)
    }
    private var spoken: String { "\(item.conversation.title), \(date)" + (item.isQuick ? ", rapide" : "") }
    private var quickMark: some View {
        Text("2 min").font(.pli(11, 650)).foregroundStyle(Theme.primary)
            .padding(.horizontal, 6).frame(height: 16).background(Theme.primary.opacity(0.12), in: .capsule).fixedSize()
    }
    private var done: String { item.reminder == nil ? "C’est bon, retirer d’ici" : "C’est fait" }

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
                    IconButton(title: "Me le rappeler plus tard", symbol: "clock", size: 30) { remind() }
                    IconButton(title: done, symbol: "checkmark", size: 30) { box.settle(item) }
                }.padding(.trailing, 8)
            }
        }
        .onHover { over = $0 }
        .contextMenu {
            if !isChase { Button("À faire…", systemImage: "checklist") { plan() } }
            Button("Me le rappeler plus tard…", systemImage: "clock") { remind() }
            Button(done, systemImage: "checkmark") { box.settle(item) }
        }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel(spoken).accessibilityValue(text)
        .accessibilityAction(.default, open)
        .accessibilityAction(named: "À faire") { plan() }
        .accessibilityAction(named: "Me le rappeler plus tard") { remind() }
        .accessibilityAction(named: Text(done)) { box.settle(item) }
    }

    private func plan() { app.plan(item.conversation, message: item.message, only: item.threads) }
    private func remind() { app.remind([item.conversation], only: item.threads) }
    private func open() {
        box.open(item.conversation.key)
        // Une newsletter se lit, elle n'attend pas de réponse.
        guard item.conversation.kind != .channel else { return }
        // Le champ de réponse n'existe qu'une fois la discussion en place.
        Task { try? await Task.sleep(for: .milliseconds(120)); app.focusReply += 1 }
    }
}

/// Un geste, et la touche qui le fait.
@MainActor func hint(_ text: String, _ key: String) -> some View {
    HStack { Text(text).font(.pli(13)); Spacer(minLength: 12); KeyHint(key) }.accessibilityElement(children: .combine)
}
