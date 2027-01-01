import PliKit
import SwiftUI

/// La sélection reste sur la même demande pendant les mises à jour de la boîte.
/// Une relance et une question peuvent concerner deux sujets d'une même personne.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    private enum Page: String { case today = "Aujourd’hui", recap = "À mon retour", stats = "Statistiques" }
    @Environment(\.colorScheme) private var scheme
    @State private var page = Page.today
    @Binding var chosen: String?
    @State private var writes = 0
    @State private var late = false
    @FocusState private var hasKeys: Bool

    private var items: [Home.Item] { box.home.answers + box.home.chases }
    private var current: Home.Item? {
        let list = items
        return list.first { $0.message.id == chosen }
            ?? list.first { box.hasReplyText($0.id) && !box.isBegunElsewhere($0) }
            ?? list.first
    }
    private var days: [TodoDay] {
        let chases = Set(box.home.chases.compactMap { $0.todo?.id })
        return box.todoDays.compactMap { day in
            var group = day
            group.todos.removeAll { chases.contains($0.id) }
            return group.todos.isEmpty ? nil : group
        }
    }

    var body: some View {
        GeometryReader { area in
            let wide = area.size.width >= 750, margin: CGFloat = area.size.width < 500 ? 10 : 24
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.horizontal, 10).padding(.bottom, area.size.height < 550 ? 6 : 16)
                switch page {
                case .today: today(size: area.size)
                case .recap: ScrollView { ReturnSummary(box: box) }
                case .stats:
                    ScrollView {
                        let layout = wide ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
                        layout {
                            FlowCard(box: box).frame(height: wide ? 340 : 276)
                            WeekCard(box: box).frame(height: wide ? 340 : 236)
                        }
                    }
                }
            }
            .padding(.horizontal, margin).padding(.bottom, area.size.height < 550 ? 10 : 22)
            .frame(maxWidth: 1130, maxHeight: .infinity, alignment: .topLeading)
            .frame(maxWidth: .infinity)
        }
        .background {
            Theme.background.overlay(alignment: .topTrailing) {
                if scheme == .dark, Look.shared.motif(for: scheme) == .folds { PaperFolds() }
            }.ignoresSafeArea()
        }
        .navigationTitle(page.rawValue)
        .modifier(ColumnTitle(inColumn: true))
        .holdsKeys($hasKeys)
        .onKeyPress(phases: [.down, .repeat], action: press)
        .onChange(of: app.pointer.answering) { _, key in
            guard let key, page == .today else { return }
            app.pointer.answering = nil
            if let item = items.first(where: { $0.id == key }) { write(to: item) }
        }
        .onChange(of: box.givenBack.count) {
            if let item = items.first(where: { $0.id == box.givenBack.last && !box.isBegunElsewhere($0) }) { write(to: item) }
        }
        .onChange(of: current?.message.id, initial: true) { _, id in
            // Les relances locales sont souvent prêtes avant la première question.
            if box.home.isReady || !box.home.answers.isEmpty { chosen = id }
        }
        .onChange(of: page) { if page == .stats { Task { await box.countFlow() } } }
        .onChange(of: box.preferences.countsWeek) { if !box.preferences.countsWeek && page == .stats { page = .today } }
        .task(id: app.isCovered) {
            for _ in 0..<12 where !Task.isCancelled && !app.isCovered && !hasKeys {
                hasKeys = true
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        .onChange(of: app.focusList) { hasKeys = true }
        .onAppear { box.lookHome(true) }
        .onDisappear { box.lookHome(false) }
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { late = true }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if page != .today {
                IconButton(title: "Revenir à Aujourd’hui", symbol: "chevron.left") { page = .today }
            }
            Text(page == .today ? Dates.today(box.now) : page.rawValue)
                .font(.pli(25, 690)).lineLimit(1).minimumScaleFactor(0.65).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if page == .today, let current, items.count > 1 {
                let queue = items
                if let index = queue.firstIndex(where: { $0.message.id == current.message.id }) {
                    HStack(spacing: 3) {
                        IconButton(title: "Demande précédente (↑)", symbol: "chevron.left", size: 28) {
                            if index > 0 { select(queue[index - 1]) }
                        }.disabled(index == 0)
                        Text("\(index + 1) sur \(queue.count)").font(.pli(13)).monospacedDigit()
                            .foregroundStyle(Theme.muted).fixedSize()
                        IconButton(title: "Demande suivante (↓)", symbol: "chevron.right", size: 28) {
                            if index + 1 < queue.count { select(queue[index + 1]) }
                        }.disabled(index + 1 >= queue.count)
                    }.padding(.trailing, 6)
                }
            }
            if !app.hasSidebar, box.toSort.count > 0 {
                ViewThatFits(in: .horizontal) {
                    SortCall(box: box, isRow: false).fixedSize()
                    Button("Trier") { app.sort() }.buttonStyle(.pliWord)
                }
            }
            IconButton(title: "Rechercher partout (/)", symbol: "magnifyingglass", size: 32) { app.search() }
            Menu {
                Button("Aujourd’hui", systemImage: "sun.max") { page = .today }
                Button("À mon retour", systemImage: "clock.arrow.circlepath") { page = .recap }
                if box.preferences.countsWeek { Button("Statistiques", systemImage: "chart.bar") { page = .stats } }
                Divider()
                Button("Nouvelle tâche", systemImage: "plus", action: app.newTodo)
                Button("Toutes les tâches", systemImage: "checklist") { box.setView(Folder.todos.rawValue) }
                if app.session.isPresentation {
                    Divider()
                    Button("Réinitialiser la démo…", systemImage: "arrow.counterclockwise", action: app.restartDemo)
                }
            } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .medium)).frame(width: 30, height: 30).contentShape(.rect) }
            .menuStyle(.button).buttonStyle(.pliAction(10, ink: Theme.muted)).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Options d’Aujourd’hui").tip("À mon retour, statistiques et tâches")
        }
    }

    @ViewBuilder private func today(size: CGSize) -> some View {
        let height = size.height, wide = size.width >= 620
        let home = box.home, days = days, active = current
        let short = height < 550
        if home.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !home.isReady && !home.isCut && !box.isOffline {
                        ProgressView().controlSize(.small).opacity(late ? 1 : 0).accessibilityLabel("Recherche de ce qui t’attend")
                    } else {
                        Text(home.isReady ? "Aucune réponse en attente." : "Impossible de vérifier les réponses pour le moment.")
                            .foregroundStyle(Theme.muted).font(.pli(14)).padding(.horizontal, 10)
                    }
                    HomeTasks(box: box, days: days)
                }
            }
        } else if let active {
            // Le nom, la question et la réponse gardent la même place d'une demande à l'autre.
            AnswerBox(box: box, item: active, short: short, focus: writes) {
                if chosen == active.message.id { chosen = nil }
                app.focusList += 1
            }
            .id(active.message.id)
            .frame(height: short ? 203 : min(262, height * 0.39))
            .padding(.horizontal, 10)
            Divider().padding(.horizontal, 10).padding(.vertical, short ? 8 : 17)
            if !wide { TaskStrip(box: box, days: days) }
            HStack(alignment: .top, spacing: 0) {
                requests(active)
                if wide {
                    Divider().padding(.horizontal, 16)
                    ScrollView {
                        HomeTasks(box: box, days: days)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: min(320, size.width * 0.34))
                }
            }
        }
    }

    private func requests(_ active: Home.Item) -> some View {
        let queue = items
        return VStack(alignment: .leading, spacing: 4) {
            DayTitle("Demandes", queue.count)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(queue, id: \.message.id) { item in
                            HomeRow(box: box, item: item, selected: item.message.id == active.message.id) {
                                select(item)
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: active.message.id, initial: true) { _, id in reader.scrollTo(id) }
            }
        }.frame(maxWidth: .infinity)
    }

    private func select(_ item: Home.Item) {
        chosen = item.message.id
        hasKeys = true
    }

    private func write(to item: Home.Item) {
        chosen = item.message.id
        page = .today
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            if current?.message.id == item.message.id && !app.isCovered { writes += 1 }
        }
    }

    private func press(_ press: KeyPress) -> KeyPress.Result {
        guard app.isFront, !app.isCovered, !app.showsFilters, app.question == nil,
              press.modifiers.isDisjoint(with: [.command, .control, .option]),
              !(NSApp.keyWindow?.firstResponder is NSText) else { return .ignored }
        let letter = press.characters.lowercased()
        if press.phase == .down {
            switch letter {
            case "n": app.compose(); return .handled
            case "/": app.search(); return .handled
            case "?": app.showsShortcuts = true; return .handled
            default: break
            }
        }
        guard page == .today, let current else { return .ignored }
        if press.phase == .down, letter == "r" || press.key == .return { write(to: current); return .handled }
        let step = press.key == .downArrow || letter == "j" ? 1 : press.key == .upArrow || letter == "k" ? -1 : 0
        guard step != 0, let index = items.firstIndex(where: { $0.message.id == current.message.id }) else { return .ignored }
        if items.indices.contains(index + step) { chosen = items[index + step].message.id }
        return .handled
    }
}

struct DayTitle: View {
    var text: String
    var count: Int
    init(_ text: String, _ count: Int) { self.text = text; self.count = count }
    var body: some View {
        HStack(spacing: 8) {
            Text(text).font(.pli(16, 640)).accessibilityAddTraits(.isHeader)
            if count > 0 { Text("\(count)").font(.pli(14)).monospacedDigit().foregroundStyle(Theme.muted) }
        }.frame(minHeight: 34).padding(.horizontal, 10)
    }
}

struct HomeRow: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var item: Home.Item
    var lines = 2
    var selected: Bool? = nil
    /// Y répondre d'ici, plutôt que d'ouvrir la discussion.
    var answer: (() -> Void)?
    private var over: Bool { app.pointer.row == .waiting(item.id) }

    private var isChase: Bool { box.mine.wrote(item.message) }
    private var text: String {
        item.conversation.kind == .group && !isChase ? "\(firstName(item.message.from)) : \(item.text)" : item.text
    }
    private var date: String {
        isChase ? "il y a \(Dates.span(item.message.date, now: box.now))" : Dates.list(item.message.date, now: box.now)
    }
    private var spoken: String { "\(item.conversation.title), \(date)" + (item.isQuick ? ", rapide" : "") }

    var body: some View {
        let conversation = item.conversation
        Button(action: open) {
            HStack(alignment: selected == nil ? .top : .center, spacing: 11) {
                Avatar(kind: conversation.kind, people: conversation.people, isService: conversation.isService,
                       size: selected == nil ? 34 : 29, ring: selected == true ? Theme.selection : Theme.background)
                if let selected {
                    summary(selected: selected)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(conversation.title).font(.pli(15, 600)).hoverInk(over).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(date).font(.pli(12.5)).monospacedDigit().foregroundStyle(Theme.muted).fixedSize().opacity(over ? 0 : 1)
                        }
                        Text(text).font(.pli(14)).foregroundStyle(Theme.foreground.opacity(0.84)).lineLimit(lines)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(selected == true ? Theme.selection : .clear, in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 7))
        // Hors du bouton : cliquer dessus n'ouvre pas la discussion.
        .overlay(alignment: .topTrailing) {
            if over {
                HStack(spacing: 2) {
                    IconButton(title: "\(item.plan) (T)", symbol: item.todo == nil ? "checklist" : "clock", size: 30) { plan() }
                    IconButton(title: item.done, symbol: "checkmark", size: 30) { box.settle(item) }
                }.padding(.top, selected == nil ? 5 : 7).padding(.trailing, 6)
                    .background(selected == true ? Theme.selection : Theme.background, in: .rect(cornerRadius: 7))
            }
        }
        .lights(.waiting(item.id))
        .contextMenu { EntryList(groups: app.entries(item)) }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel(spoken).accessibilityValue(text)
        .accessibilityAddTraits(selected == true ? .isSelected : [])
        .tip(item.isQuick ? "Réponse rapide · \(item.text)" : item.text)
        .accessibilityAction(.default, open)
        .accessibilityAction(named: Text(item.plan)) { plan() }
        .accessibilityAction(named: Text(item.done)) { box.settle(item) }
    }

    private func summary(selected: Bool) -> some View {
        let draft = !selected && box.hasReplyText(item.id)
        let subject = stripSubjectPrefix(item.message.subject)
        let status = draft ? "Brouillon" : isChase ? "À relancer" : date
        return HStack(spacing: 10) {
            let name = Text(item.conversation.title).font(.pli(14, selected ? 620 : 510)).hoverInk(over)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    name.frame(width: 120, alignment: .leading)
                    Text(subject.isEmpty ? text : subject).font(.pli(13.5)).foregroundStyle(selected ? Theme.foreground : Theme.muted)
                        .frame(minWidth: 100, idealWidth: 100, maxWidth: .infinity, alignment: .leading)
                }.fixedSize(horizontal: false, vertical: true)
                name.frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(status).font(.pli(12.5)).monospacedDigit().fixedSize()
                .foregroundStyle(draft || isChase ? Theme.primary : Theme.muted).opacity(over ? 0 : 1)
        }.lineLimit(1)
    }

    private func plan() { app.plan(item) }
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
    if let run { Button(action: run) { line.padding(.vertical, 3).contentShape(.rect) }.buttonStyle(.pliAction(8)).padding(.vertical, -3) } else { line }
}
