import PliKit
import SwiftUI

/// Une carte de l'accueil. Quand elle change de hauteur, tout ce qu'elle contient la suit d'un bloc.
struct HomeCard<Content: View>: View {
    /// Occupe toute la hauteur de sa rangée.
    var fills = false
    @ViewBuilder var content: Content
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 2) { content }.padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 10)
            .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
            .background(Theme.background, in: shape).clipShape(shape).overlay { shape.strokeBorder(Theme.border) }
            .geometryGroup()
    }
}

/// Le titre d'une carte, et ce qu'on peut faire de tout ce qu'elle contient.
struct HomeTitle<Trailing: View>: View {
    var text: String
    var count = 0
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.pli(14, 700)).lineLimit(1).accessibilityAddTraits(.isHeader)
            if count > 1 { Text("\(count)").font(.pli(12, 600)).monospacedDigit().foregroundStyle(Theme.muted) }
            Spacer(minLength: 8)
            trailing
        }.frame(height: 26).padding(.horizontal, 10).padding(.bottom, 4)
    }
}
extension HomeTitle where Trailing == EmptyView {
    init(text: String, count: Int = 0) { self.init(text: text, count: count) { EmptyView() } }
}

/* --- Le plus pressé --- */

/// Les tâches dont l'échéance est la plus proche, dans un seul bloc. L'échéance se lit avant le reste.
struct DueCard: View {
    var box: Mailbox
    var todos: [Todo]
    /// La place manque : le nom rejoint la date.
    var isTight = false
    /// Descend aussi bas que sa voisine.
    var fills = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        HomeCard(fills: fills) {
            HomeTitle(text: "À faire", count: todos.count) {
                if !box.todos.isEmpty { Button("Toutes les tâches") { box.setView(Folder.todos.rawValue) }.buttonStyle(.pliWord).font(.pli(12.5, 600)).foregroundStyle(Theme.primary) }
            }
            ForEach(todos) { DueRow(box: box, todo: $0, isTight: isTight).transition(.opacity) }
            if todos.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Rien à faire pour le moment.").foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) { KeyHint("T"); Text("Noter un e-mail à faire") }.accessibilityElement(children: .combine)
                }.font(.pli(13)).padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 6)
            }
        }
        .animation(still ? nil : .smooth(duration: 0.21), value: todos.count)
    }
}

/// Toutes les échéances restent accessibles, même si les demandes défilent à gauche.
struct HomeTasks: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var days: [TodoDay]
    var body: some View {
        let count = days.reduce(0) { $0 + $1.todos.count }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                DayTitle("À faire", count)
                Spacer()
                IconButton(title: "Nouvelle tâche", symbol: "plus", size: 32, action: app.newTodo)
            }
            if days.isEmpty {
                Text("Rien à faire pour le moment.").font(.pli(14)).foregroundStyle(Theme.muted).padding(.horizontal, 10)
            }
            ForEach(days) { day in
                ForEach(day.todos) { todo in
                    DueRow(box: box, todo: todo, day: day)
                        .transition(.opacity)
                }
            }
            Button("Toutes les tâches") { box.setView(Folder.todos.rawValue) }
                .buttonStyle(.pliWord).font(.pli(13, 500)).foregroundStyle(Theme.muted).padding(.leading, 39).padding(.vertical, 7)
        }
        .animation(still ? nil : .smooth(duration: 0.21), value: count)
    }
}

/// En largeur réduite, l'échéance la plus proche reste au-dessus de la liste.
struct TaskStrip: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var days: [TodoDay]
    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 10) {
                if let day = days.first, let first = day.todos.first {
                    HStack(spacing: 10) {
                        Text(day.title).font(.pli(12.5, 550)).foregroundStyle(day.when == .late ? Theme.destructive : Theme.vividText).lineLimit(1)
                        TodoCompletion(box: box, todo: first) { checked, toggle in
                            TodoCheck(todo: first, checked: checked, action: toggle)
                        }
                        Button { app.show(first) } label: { Text(first.title).lineLimit(1).font(.pli(13)) }.buttonStyle(.plain).tip(first.title)
                    }
                    .id(first.id).transition(.opacity)
                }
                Spacer(minLength: 0)
                Button("Tâches") { box.setView(Folder.todos.rawValue) }.buttonStyle(.pliWord).fixedSize()
                IconButton(title: "Nouvelle tâche", symbol: "plus", action: app.newTodo)
            }
            .animation(still ? nil : .easeOut(duration: 0.15), value: days.first?.todos.first?.id)
            Divider()
        }.padding(.horizontal, 10).padding(.bottom, 6)
    }
}

/// Une tâche : pour quand, quoi, et de qui. Un clic ouvre son e-mail, ou la tâche elle-même si je l'ai écrite.
private struct DueRow: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var todo: Todo
    var isTight = false
    var day: TodoDay?
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var aimsAtCheck = false
    private var over: Bool { app.pointer.row == .todo(todo.id) && !aimsAtCheck }

    var body: some View {
        TodoCompletion(box: box, todo: todo) { checked, toggle in
            row(checked: checked, toggle: toggle)
        }
    }

    private func row(checked: Bool, toggle: @escaping () -> Void) -> some View {
        let (label, detail, tint) = deadline, who = todo.isFree ? nil : todo.who + (box.isAnswered(todo) ? " · tu as répondu" : ""), isDated = todo.moment != nil || isBack
        return HStack(alignment: .top, spacing: 11) {
            TodoCheck(todo: todo, checked: checked, size: day == nil ? 20 : 18, action: toggle)
                .frame(width: day == nil ? 34 : 18)
                .pointed { aimsAtCheck = $0 }
            Button { app.show(todo) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    if let day {
                        Text(todo.title).font(.pli(14.5)).lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        schedule(day).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1).padding(.trailing, 28)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            // Sans échéance, rien ne presse : le mot reste discret.
                            Text(label).font(isDated ? .pli(15, 750) : .pli(13)).foregroundStyle(tint).fixedSize()
                            if let more = isTight && who != nil ? [detail, who].compactMap({ $0 }).joined(separator: " · ") : detail { Text(more).font(.pli(12.5)).foregroundStyle(Theme.muted).truncationMode(.tail) }
                        }.lineLimit(1).frame(height: 22)
                        Text(todo.title).font(.pli(13.5, 550)).lineLimit(isTight ? 1 : 2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        if !isTight, let who { Text(who).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, day == nil ? 28 : 0).contentShape(.rect)
                    .opacity(checked ? 0.48 : 1)
                    .animation(still ? nil : .easeOut(duration: 0.14).delay(0.1), value: checked)
            }
            .buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 8)).tip(todo.isFree ? "Modifier la tâche" : "Ouvrir l’e-mail")
            .accessibilityLabel("À faire : \(todo.title)").accessibilityValue([label, detail, who].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAction(named: "Replanifier") { app.deciding = todo }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .litGround(over && !checked, radius: 9)
        .overlay(alignment: day == nil ? .trailing : .bottomTrailing) {
            if over && !checked {
                IconButton(title: "Replanifier", symbol: "clock", size: day == nil ? 28 : 24) { app.deciding = todo }
                    .padding(.trailing, 8).padding(.bottom, day == nil ? 0 : 4)
            }
        }
        // La ligne est déjà effacée quand sa voisine vient prendre sa place.
        .opacity(checked ? 0 : 1)
        .animation(still ? nil : .easeIn(duration: 0.1).delay(0.24), value: checked)
        .lights(.todo(todo.id))
        .contextMenu {
            Button("C’est fait", systemImage: "checkmark", action: toggle)
            Button("Replanifier…", systemImage: "clock") { app.deciding = todo }
            Button("Modifier…", systemImage: "pencil") { app.edit(todo) }
            Button(AppModel.briefs, systemImage: "sparkles") { app.copyBrief(todo) }
            Button("Supprimer la tâche", systemImage: "trash", role: .destructive) { box.remove(todo) }
        }
    }

    private func schedule(_ day: TodoDay) -> Text {
        if day.isSingle {
            let date = Text(day.title).foregroundStyle(day.when == .today ? Theme.primary : Theme.muted)
            if let detail = todoDetail(box, todo, in: day) { return date + Text(" · ") + detail }
            return date
        }
        return todoDetail(box, todo) ?? Text(day.title)
    }

    /// La relance est revenue : personne n'a répondu.
    private var isBack: Bool { todo.reminder?.unlessAnswered == true && todo.reminder?.landed == true }
    /// Le jour en grand, puis ce qui le précise.
    private var deadline: (day: String, detail: String?, tint: Color) {
        let now = box.now, waits = todo.reminder?.unlessAnswered == true
        if isBack { return ("À relancer", "toujours pas de réponse", Theme.vividText) }
        guard let moment = todo.moment else { return ("Sans date", nil, Theme.muted) }
        let left = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: Calendar.current.startOfDay(for: moment)).day ?? 0
        if box.isLate(todo) { return ("En retard", left == -1 ? "depuis hier" : "de \(Dates.span(moment, now: now))", Theme.destructive) }
        let name = Dates.dueDay(moment, now: now), day = name.capitalizedFirst
        let when = left > 1 ? "dans \(left) jours" : todo.reminder != nil && moment > now ? "à \(Dates.timeOf(moment))" : nil
        return (day, waits ? "sauf réponse" : when, left == 0 ? Theme.vividText : Theme.foreground)
    }
}

/* --- Ma semaine --- */

/// Mes réponses et mes tris, jour par jour. Comparés à moi seul, et seulement quand c'est mieux.
struct WeekCard: View {
    var box: Mailbox
    /// Le jour sous la souris : ses nombres remplacent ceux de la semaine.
    @State private var pointed: Date?
    @Environment(\.accessibilityDifferentiateWithoutColor) private var needsShape

    var body: some View {
        let now = box.now, week = box.journal.week(now), days = box.journal.days(now), day = days.first { $0.date == pointed && $0.date <= now }
        HomeCard(fills: true) {
            HomeTitle(text: day.map { Calendar.current.isDate($0.date, inSameDayAs: now) ? "Aujourd’hui" : Dates.weekdayName($0.date).capitalized } ?? "Ta semaine")
            if week.isEmpty {
                Text(box.journal.isEmpty ? "Tes réponses et tes tris se compteront ici." : "Une nouvelle semaine commence.").font(.pli(13)).foregroundStyle(Theme.muted).padding(.horizontal, 10).frame(height: 32)
            } else {
                HStack(spacing: 20) {
                    let (replies, treated) = (day?.replies ?? week.replies, day?.treated ?? week.treated)
                    Figure(value: replies, name: replies > 1 ? "réponses" : "réponse", color: Self.answered, isHollow: true)
                    Figure(value: treated, name: treated > 1 ? "réglées" : "réglée", color: Self.sorted)
                }.padding(.horizontal, 10).frame(height: 32)
            }
            bars(days, now).padding(.top, 10)
            progress(now)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ta semaine : \(plural(week.replies, "réponse")), \(plural(week.treated, "discussion réglée", "discussions réglées"))")
        .accessibilityValue(days.filter { $0.replies + $0.treated > 0 }.map(Self.spoken).joined(separator: ". ") + (box.journal.gain(now).map { ". \($0.text)" } ?? ""))
    }

    private static var answered: Color { Theme.primary }
    private static var sorted: Color { Theme.vivid }
    private static func spoken(_ day: Journal.Day) -> String {
        "\(Dates.weekdayName(day.date).capitalized) : \(plural(day.replies, "réponse")), \(plural(day.treated, "discussion réglée", "discussions réglées"))"
    }

    @ViewBuilder private func progress(_ now: Date) -> some View {
        if let gain = box.journal.gain(now) {
            Text(gain.text).font(.pli(12.5, 600)).foregroundStyle(Theme.primary).lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal, 10).padding(.top, 9).padding(.bottom, 3)
        }
    }

    /// Les barres prennent la hauteur que la carte leur laisse.
    private func bars(_ days: [Journal.Day], _ now: Date) -> some View {
        // Une petite semaine ne touche pas le plafond.
        let most = max(8, days.map { max($0.replies, $0.treated) }.max() ?? 0)
        return GeometryReader { area in
            let tall = max(20, area.size.height - 34)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(days) { day in
                    let isToday = Calendar.current.isDate(day.date, inSameDayAs: now), isPointed = pointed == day.date && day.date <= now
                    VStack(spacing: 5) {
                        HStack(alignment: .bottom, spacing: 3) { bar(day.replies, most, tall, Self.answered, isHollow: needsShape); bar(day.treated, most, tall, Self.sorted) }.frame(height: tall, alignment: .bottom)
                        Text(Dates.weekdayName(day.date).prefix(1).uppercased()).font(.pli(11.5, isToday ? 750 : 500)).foregroundStyle(isToday || isPointed ? Theme.foreground : Theme.muted).frame(height: 15)
                    }
                    .padding(.top, 8).padding(.bottom, 6).frame(maxWidth: .infinity)
                    .background { if isPointed { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.fill).padding(.horizontal, 2) } }
                    .contentShape(.rect).pointed { pointed = $0 ? day.date : pointed == day.date ? nil : pointed }
                }
            }
        }.frame(minHeight: 56, maxHeight: .infinity).padding(.horizontal, 4)
    }
    private func bar(_ value: Int, _ most: Int, _ tall: CGFloat, _ color: Color, isHollow: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(value == 0 ? Theme.accent : isHollow ? .clear : color).strokeBorder(value > 0 ? color : .clear, lineWidth: 2.5)
            .frame(width: 12, height: value > 0 ? max(6, tall * CGFloat(value) / CGFloat(most)) : 4)
    }
}
