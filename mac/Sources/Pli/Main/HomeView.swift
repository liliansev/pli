import PliKit
import SwiftUI

/// L'accueil : où j'en suis, puis les gens qui attendent un mot, et à côté ce que j'ai à faire.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    @State private var late = false
    /// Monte pour écrire à la première personne qui attend.
    @State private var writes = 0
    @State private var chases = 0
    @FocusState private var hasKeys: Bool
    private static let gap: CGFloat = 16
    private static let answersID = "answers", chasesID = "chases"

    var body: some View {
        let home = box.home, todos = box.urgentTodos, keeps = box.preferences.countsWeek
        GeometryReader { area in
            let margin: CGFloat = area.size.width < 460 ? 14 : 32
            let isWide = area.size.width >= 760
            let full = min(area.size.width - 2 * margin, isWide ? 1080 : 620)
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: Self.gap) {
                        header(home, isWide).padding(.bottom, 8)
                        if keeps { charts(full, isWide) }
                        waiting(home, todos, full, isWide)
                    }
                    .frame(width: full).padding(.top, 28).padding(.bottom, 32).frame(maxWidth: .infinity)
                }.scrollBounceBehavior(.basedOnSize)
                    // R écrit au premier : on l'amène sous les yeux.
                    .onChange(of: writes) { withAnimation(still ? nil : .snappy(duration: 0.25)) { scroller.scrollTo(Self.answersID) } }
                    .onChange(of: chases) { withAnimation(still ? nil : .snappy(duration: 0.25)) { scroller.scrollTo(Self.chasesID) } }
            }
            // La bande du titre reste pleine : les cartes passent dessous sans la brouiller.
            .overlay(alignment: .top) {
                let band = area.safeAreaInsets.top
                VStack(spacing: 0) { Theme.chat.frame(height: band); LinearGradient(colors: [Theme.chat, Theme.chat.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 10) }.offset(y: -band).allowsHitTesting(false)
            }
        }
        .background { Theme.chat.ignoresSafeArea() }
        .animation(still ? nil : .snappy(duration: 0.22), value: home)
        .animation(still ? nil : .snappy(duration: 0.22), value: todos.map(\.id))
        .onChange(of: keeps) { Task { await box.countFlow() } }
        // Les touches de la liste marchent d'ici aussi : N écrit, / cherche, J ouvre la première.
        .holdsKeys($hasKeys)
        .onKeyPress(characters: ["r", "R"], phases: .down) { press in
            guard press.modifiers.isDisjoint(with: [.command, .control, .option]), !home.answers.isEmpty, app.isFront, !app.isCovered, app.question == nil, !(NSApp.keyWindow?.firstResponder is NSText) else { return .ignored }
            writes += 1
            return .handled
        }
        .modifier(DiscussionKeys(box: box, detail: true))
        // « Annuler » rend le texte, et la main pour le corriger. Le champ n'existe qu'une fois la carte revenue.
        .onChange(of: box.givenBack.count) { Task { try? await Task.sleep(for: .milliseconds(80)); if box.home.chases.contains(where: { $0.id == box.givenBack.last }) { chases += 1 } else { writes += 1 } } }
        .task(id: app.isCovered) { for _ in 0..<12 where !Task.isCancelled && !app.isCovered && !hasKeys { hasKeys = true; try? await Task.sleep(for: .milliseconds(30)) } }
        .onChange(of: app.focusList) { hasKeys = true }
        .onAppear { box.lookHome(true) }
        .onDisappear { box.lookHome(false) }
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { late = true }
        }
    }

    private func header(_ home: Home, _ isWide: Bool) -> some View {
        // Barre latérale à l'écran, le tri y est déjà.
        let sorts = !app.hasSidebar && box.toSort.count > 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(hello).font(.pli(28, 700)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if sorts, isWide { SortCall(box: box, isRow: false).fixedSize() } else {
                    // Une date coupée ne dit plus rien : en étroit, elle s'écrit plus court.
                    ViewThatFits(in: .horizontal) { ForEach([Dates.today(box.now), Dates.tick(box.now, isMonth: false)], id: \.self) { Text($0).fixedSize() } }.font(.pli(14)).foregroundStyle(Theme.muted).layoutPriority(-1)
                }
            }
            Text(summary(home)).font(.pli(14.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            if sorts, !isWide { SortCall(box: box, isRow: false).padding(.top, 10) }
        }
    }

    /// Où j'en suis : l'année ou les semaines d'un côté, les jours de l'autre.
    @ViewBuilder private func charts(_ full: CGFloat, _ isWide: Bool) -> some View {
        if isWide {
            HStack(spacing: Self.gap) { FlowCard(box: box).frame(width: wide(full)); WeekCard(box: box) }.fixedSize(horizontal: false, vertical: true)
        } else {
            FlowCard(box: box).fixedSize(horizontal: false, vertical: true)
            WeekCard(box: box).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Les gens d'un côté, mes tâches de l'autre, sur les colonnes des dessins.
    @ViewBuilder private func waiting(_ home: Home, _ todos: [Todo], _ full: CGFloat, _ isWide: Bool) -> some View {
        let isLooking = home.isEmpty && !home.isReady && !isCut(home)
        if home.isEmpty, !isLooking {
            if !todos.isEmpty { DueCard(box: box, todos: todos) } else if box.preferences.countsWeek { nothing } else { HomeCard { calm } }
        } else if isWide {
            HStack(alignment: .top, spacing: Self.gap) { people(home, fills: true).frame(width: wide(full)); DueCard(box: box, todos: todos, fills: true) }.fixedSize(horizontal: false, vertical: true)
        } else {
            people(home)
            DueCard(box: box, todos: todos)
        }
    }
    /// Ceux à qui je dois une réponse, puis ceux qui m'en doivent une, dans un seul bloc.
    private func people(_ home: Home, fills: Bool = false) -> some View {
        HomeCard(fills: fills) {
            if home.isEmpty { ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 96).opacity(late ? 1 : 0).accessibilityLabel("Recherche de ce qui t’attend") }
            if !home.answers.isEmpty { AnswersList(box: box, title: "À répondre", items: home.answers, focus: writes).id(Self.answersID) }
            if !home.chases.isEmpty { AnswersList(box: box, title: "À relancer", items: home.chases, opensFirst: false, focus: chases).padding(.top, home.answers.isEmpty ? 0 : 12).id(Self.chasesID) }
        }
    }
    private func wide(_ full: CGFloat) -> CGFloat { ((full - Self.gap) * 0.62).rounded() }

    /// Une ligne suffit à dire que rien ne presse, et comment y mettre quelque chose.
    private var nothing: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle").font(.system(size: 16)).foregroundStyle(Theme.vivid)
            Text("Rien ne presse. Tes trois tâches les plus proches s’afficheront ici.").font(.pli(13.5)).lineLimit(2)
            Spacer(minLength: 8)
            Text("Noter un e-mail à faire").font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1).layoutPriority(-1)
            KeyHint("T")
        }
        .padding(.horizontal, 18).frame(minHeight: 50).background(Theme.background, in: .rect(cornerRadius: 18, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.border) }.accessibilityElement(children: .combine)
    }

    private var hello: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let name = box.me.name.split(separator: " ").first.map { " \($0)" } ?? ""
        return ((5..<18).contains(hour) ? "Bonjour" : "Bonsoir") + name
    }
    private func isCut(_ home: Home) -> Bool { !home.isReady && (home.isCut || box.isOffline) }
    private func summary(_ home: Home) -> String {
        let (due, later) = (box.dueTodos.count, box.laterTodos.count)
        if home.isEmpty, due + later == 0 {
            if isCut(home) { return "Gmail ne répond pas. Je regarderai ce qui t’attend dès son retour." }
            return home.isReady ? "Rien ne t’attend pour l’instant." : "Je regarde ce qui t’attend."
        }
        let (answers, chases) = (home.answers.count, home.chases.count)
        let tasks = due == 1 ? "Une chose à faire" : due > 1 ? "\(due) choses à faire" : later == 1 ? "Une chose à faire bientôt" : "\(later) choses à faire bientôt"
        return [
            due + later == 0 ? nil : tasks + (due > 0 && later > 0 ? ", \(later == 1 ? "une autre" : "\(later) autres") bientôt." : "."),
            answers == 0 ? nil : answers == 1 ? "Une personne attend ta réponse." : "\(answers) personnes attendent ta réponse.",
            chases == 0 ? nil : chases == 1 ? "Une \(answers > 0 ? "autre" : "personne") ne t’a pas répondu." : "\(chases) \(answers > 0 ? "autres" : "personnes") ne t’ont pas répondu.",
        ].compactMap { $0 }.joined(separator: " ")
    }

    private var calm: some View {
        VStack(spacing: 6) {
            OpenEnvelope(seed: "pli", width: 104).padding(.vertical, 14)
            hint("Passer d’une discussion à l’autre", "↑ ↓") { box.step(1) }
            hint("Transformer un e-mail en tâche", "T")
            hint("Faire revenir un e-mail plus tard", "B")
            hint("Écrire un message", "N") { app.compose() }
            hint("Voir tous les raccourcis", "?") { app.showsShortcuts = true }
        }.frame(maxWidth: 300).frame(maxWidth: .infinity)
    }
}

struct HomeRow: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var item: Home.Item
    /// Y répondre d'ici, plutôt que d'ouvrir la discussion.
    var answer: (() -> Void)?
    @State private var over = false

    private var isChase: Bool { box.mine.wrote(item.message) }
    private var text: String {
        item.conversation.kind == .group && !isChase ? "\(firstName(item.message.from)) : \(item.text)" : item.text
    }
    private var date: String {
        isChase ? "il y a \(Dates.span(item.message.date, now: box.now))" : Dates.list(item.message.date, now: box.now)
    }
    private var spoken: String { "\(item.conversation.title), \(date)" + (item.isQuick ? ", rapide" : "") }
    private let done = "C’est bon, retirer d’ici"

    var body: some View {
        let conversation = item.conversation
        Button(action: open) {
            HStack(alignment: .top, spacing: 11) {
                Avatar(kind: conversation.kind, people: conversation.people, isService: conversation.isService, size: 34, ring: over ? Theme.fill : Theme.background).padding(.top, 1)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(conversation.title).font(.pli(13.5, 650)).lineLimit(1)
                        if item.isQuick { QuickMark() }
                        Spacer(minLength: 0)
                        Text(date).font(.pli(12)).monospacedDigit().foregroundStyle(Theme.muted).lineLimit(1).fixedSize().opacity(over ? 0 : 1)
                    }
                    Text(text).font(.pli(13)).foregroundStyle(Theme.foreground.opacity(0.86)).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, over ? 62 : 0)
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
                    IconButton(title: "À faire", symbol: "checklist", size: 30) { plan() }
                    IconButton(title: done, symbol: "checkmark", size: 30) { box.settle(item) }
                }.padding(.trailing, 8)
            }
        }
        .pointed { over = $0 }
        .contextMenu {
            if answer != nil { Button("Ouvrir la discussion", systemImage: "bubble.left.and.bubble.right") { box.open(item.conversation.key) } }
            Button("À faire…", systemImage: "checklist") { plan() }
            Button(done, systemImage: "checkmark") { box.settle(item) }
        }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel(spoken).accessibilityValue(text)
        .accessibilityAction(.default, open)
        .accessibilityAction(named: "À faire") { plan() }
        .accessibilityAction(named: Text(done)) { box.settle(item) }
    }

    private func plan() { app.plan([item.conversation], message: item.message, dated: isChase) }
    private func open() {
        if let answer { return answer() }
        box.open(item.conversation.key)
        // Une newsletter se lit, elle n'attend pas de réponse.
        guard item.conversation.kind != .channel else { return }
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
