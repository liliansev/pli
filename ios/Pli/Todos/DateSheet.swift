import PliKit
import SwiftUI

/// Choisir quand : un moment tout prêt, ou un jour et son heure.
struct DateSheet: View {
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    /// La tâche qu'on date : elle ne compte pas parmi celles du jour.
    var todo: Todo?
    var waits = false
    /// Les moments tout prêts, quand l'écran d'avant ne les propose pas déjà.
    var isFull = true
    var title = "Quand"
    /// Faux : on choisit forcément un jour.
    var allowsNone = true
    /// De quoi la faire revenir. Absent : cette tâche ne se répète pas, elle vient d'un e-mail.
    var cadence: Binding<Cadence?>?
    var onPick: (Date?) -> Void
    @State private var picked: Date?
    @State private var turns: Cadence?
    /// Ce qu'on nous a donné, et ce qu'on en montre : son heure passée, une tâche n'a plus que son jour, et rouvrirait à minuit.
    private let given: Date?
    private let shown: Date?

    init(box: Mailbox, moment: Date?, todo: Todo? = nil, waits: Bool = false, isFull: Bool = true, title: String = "Quand", allowsNone: Bool = true, cadence: Binding<Cadence?>? = nil, onPick: @escaping (Date?) -> Void) {
        (self.box, self.todo, self.waits, self.isFull, self.title, self.allowsNone, self.cadence, self.onPick) = (box, todo, waits, isFull, title, allowsNone, cadence, onPick)
        let rule = cadence?.wrappedValue
        given = moment
        shown = todo != nil && todo?.reminder == nil && moment == todo?.moment ? moment.map { rule?.moment(on: $0) ?? Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: $0) ?? $0 } : moment
        _picked = State(initialValue: shown)
        _turns = State(initialValue: rule)
    }

    var body: some View {
        let now = box.clock(), isPast = picked.map { $0 <= now } == true, busy = busy
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                    if isFull {
                        let ready = moments(now)
                        SheetCard { ForEach(ready) { one in
                            if one.id != ready.first?.id { SheetRule(inset: 54) }
                            line(one.title, one.symbol, one.ink, detail: one.date.map(Self.short)) { take(one.date) }
                        } }.padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 14)
                    }
                    Section { ForEach(0..<13, id: \.self) { MonthGrid(offset: $0, now: now, picked: picked, busy: busy) { set($0, now) } } } header: { week }
                }.padding(.bottom, 12)
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    hour(isPast, busy)
                    if cadence != nil { again(now) }
                }.glassEffect(.regular, in: .rect(cornerRadius: Theme.card, style: .continuous)).padding(.horizontal, 12).padding(.bottom, 4)
                // Toujours à l'écran, cette barre laisse la place au calendrier.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                CancelItem { dismiss() }
                SaveItem(title: "Choisir", isOff: picked == nil || isPast && !(picked == shown && turns != cadence?.wrappedValue)) { take(picked) }
            }
        }
        .sensoryFeedback(.selection, trigger: picked)
        .presentationDetents([.fraction(0.8), .large]).presentationDragIndicator(.visible)
    }
    private var week: some View {
        HStack(spacing: 0) { ForEach(Array(["L", "M", "M", "J", "V", "S", "D"].enumerated()), id: \.offset) { Text($1).font(.pli(13, 600)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity) } }
            // Les jours passent dessous, comme sous le dock.
            .frame(minHeight: 32).glassEffect(.regular, in: .capsule).padding(.horizontal, 12).accessibilityHidden(true)
    }
    /// Toujours à l'écran : le jour choisi dans la liste, son heure ici.
    private func hour(_ isPast: Bool, _ busy: [String: Int]) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "clock").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.primary).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Heure").font(.pli(15, 600))
                if let picked {
                    let count = busy[MonthGrid.key(picked)] ?? 0
                    // Une tâche en retard s'ouvre sur sa date passée : ce n'est pas une erreur, rien n'est encore choisi.
                    if isPast, picked != shown { Text("Cette heure est passée").font(.pli(13)).foregroundStyle(Theme.destructive) }
                    else if count > 0 { Text(count == 1 ? "Déjà une tâche ce jour-là" : "Déjà \(count) tâches ce jour-là").font(.pli(13)).foregroundStyle(Theme.muted) }
                }
            }
            Spacer(minLength: 8)
            if let picked { DatePicker("Heure", selection: Binding { picked } set: { self.picked = $0; turns = turns?.at($0) }, displayedComponents: .hourAndMinute).labelsHidden().tint(Theme.primary).environment(\.locale, Locale(identifier: "fr_FR")) }
            else { Text("Choisis un jour").font(.pli(15)).foregroundStyle(Theme.muted) }
        }
        .padding(.horizontal, 16).frame(minHeight: 54)
    }
    /// Les cadences qui vont avec le jour choisi : « tous les jeudis », « le 31 de chaque mois ».
    private func again(_ now: Date) -> some View {
        // Reportée une fois à une autre heure, elle garde celle de sa règle.
        let day = picked ?? now, base = turns?.moment(on: day) ?? picked ?? Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        let choices = Cadence.choices(for: base)
        let picking = Binding<Cadence?> { turns } set: { next in
            turns = next
            // Sans jour choisi, c'est la cadence qui le donne.
            if picked == nil { picked = next?.first(now: now) }
        }
        return HStack(spacing: 14) {
            Image(systemName: "repeat").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.primary).frame(width: 28).accessibilityHidden(true)
            Text("Répéter").font(.pli(15, 600)).accessibilityHidden(true)
            Spacer(minLength: 8)
            Menu {
                Picker("Répéter", selection: picking) {
                    Text("Jamais").tag(Cadence?.none)
                    ForEach(choices, id: \.self) { Text(Self.upper($0.name)).tag(Cadence?.some($0)) }
                    // La sienne, quand le jour choisi n'y mène pas.
                    if let turns, !choices.contains(turns) { Text(Self.upper(turns.name)).tag(Cadence?.some(turns)) }
                }.pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 6) { Text(turns.map { Self.upper($0.name) } ?? "Jamais").font(.pli(15, turns == nil ? 400 : 600)).multilineTextAlignment(.trailing); Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold)) }
                    .foregroundStyle(turns == nil ? Theme.muted : Theme.link).frame(minHeight: 44).contentShape(.rect)
            }.menuOrder(.fixed).accessibilityLabel("Répéter").accessibilityValue(turns?.name ?? "jamais")
        }
        .padding(.horizontal, 16).padding(.bottom, 4)
    }
    private static func upper(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    private func take(_ date: Date?) {
        cadence?.wrappedValue = date == nil ? nil : turns
        onPick(date == shown ? given : date)
        dismiss()
    }
    /// Le jour choisi garde l'heure. Aujourd'hui, si elle est passée, c'est la prochaine heure pleine.
    private func set(_ day: Date?, _ now: Date) {
        guard let day else { return }
        let calendar = Calendar.current, old = picked.map { calendar.dateComponents([.hour, .minute], from: $0) }
        guard let same = calendar.date(bySettingHour: old?.hour ?? 9, minute: old?.minute ?? 0, second: 0, of: day) else { return }
        guard same <= now else { return picked = same }
        let next = calendar.nextDate(after: now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime)
        picked = next.flatMap { calendar.isDate($0, inSameDayAs: day) ? $0 : nil } ?? now.addingTimeInterval(300)
    }

    /* --- Ce qui attend déjà ce jour-là --- */

    private var busy: [String: Int] {
        box.openTodos.reduce(into: [:]) { out, one in if one.id != todo?.id, let date = one.moment { out[MonthGrid.key(date), default: 0] += 1 } }
    }

    /* --- Les moments tout prêts --- */

    private struct Moment: Identifiable { var title: String; var symbol: String; var ink: Color; var date: Date?; var id: String { title } }
    private func moments(_ now: Date) -> [Moment] {
        let calendar = Calendar.current
        var list = ReminderTime.choices(now: now, waits: waits).map { one in
            switch one.title {
            case "Ce matin": Moment(title: one.title, symbol: "sunrise", ink: Theme.name(60), date: one.date)
            case "Ce soir": Moment(title: one.title, symbol: "moon", ink: Theme.name(300), date: one.date)
            case "Demain": Moment(title: one.title, symbol: "sun.max", ink: Theme.name(75), date: one.date)
            case "Lundi": Moment(title: "Lundi prochain", symbol: "briefcase", ink: Theme.name(340), date: one.date)
            default: Moment(title: one.title, symbol: "calendar", ink: Theme.name(200), date: one.date)
            }
        }
        // Du lundi au jeudi : le vendredi, « demain » le dit déjà.
        let weekday = calendar.component(.weekday, from: now)
        if (2...5).contains(weekday), let day = calendar.date(byAdding: .day, value: 7 - weekday, to: now), let date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) {
            list.append(Moment(title: "Ce week-end", symbol: "sofa", ink: Theme.name(230), date: date))
        }
        // Remise à un autre jour, celle qui revient garde son heure.
        if let turns { list = list.map { one in var one = one; if let date = one.date, !["Ce matin", "Ce soir"].contains(one.title) { one.date = turns.moment(on: date) }; return one } }
        return list.sorted { ($0.date ?? now) < ($1.date ?? now) } + (allowsNone ? [Moment(title: "Sans date", symbol: "nosign", ink: Theme.muted)] : [])
    }
    private static let format = Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.abbreviated).hour().minute()
    private static func short(_ date: Date) -> String { date.formatted(format) }
    private func line(_ title: String, _ symbol: String, _ ink: Color, detail: String?, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(ink).frame(width: 28).accessibilityHidden(true)
                RowHead(lines: 2) { Text(title).font(.pli(15, 500)).foregroundStyle(Theme.foreground) } detail: { if let detail { Text(detail).font(.pli(14)).monospacedDigit().foregroundStyle(Theme.muted) } }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 44).contentShape(.rect)
        }.buttonStyle(.row)
    }
}

/// Un mois. Le premier commence à cette semaine : ce qui est passé ne se choisit plus. Un point sous les jours qui ont déjà une tâche.
private struct MonthGrid: View {
    var offset: Int
    var now: Date
    var picked: Date?
    var busy: [String: Int]
    var run: (Date) -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 36

    /// La semaine commence le lundi, quel que soit le réglage de l'iPhone. Relu à chaque fois : on change de fuseau sans quitter Pli.
    private static var calendar: Calendar { var one = Calendar.current; one.firstWeekday = 2; return one }
    static func key(_ date: Date) -> String { let day = calendar.dateComponents([.year, .month, .day], from: date); return "\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)" }

    var body: some View {
        let calendar = Self.calendar, today = calendar.startOfDay(for: now)
        if let month = calendar.date(byAdding: .month, value: offset, to: now).flatMap({ calendar.dateInterval(of: .month, for: $0) }), let count = calendar.range(of: .day, in: .month, for: month.start)?.count {
            let start = offset == 0 ? calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today : month.start
            let first = max(start, month.start), skip = (calendar.component(.weekday, from: first) + 5) % 7
            let days = (calendar.component(.day, from: first)...count).compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month.start) }
            VStack(alignment: .leading, spacing: 0) {
                Text(title(month.start)).font(.pli(15, 700)).padding(.leading, 10).padding(.top, offset == 0 ? 14 : 22).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                    ForEach(0..<skip, id: \.self) { _ in Color.clear.frame(height: 1) }
                    ForEach(days, id: \.self) { cell($0, today) }
                }
            }.padding(.horizontal, 12)
        }
    }
    private func title(_ month: Date) -> String {
        let name = month.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).month(.wide).year())
        return name.prefix(1).uppercased() + name.dropFirst()
    }
    private func cell(_ day: Date, _ today: Date) -> some View {
        let calendar = Self.calendar, isOn = picked.map { calendar.isDate($0, inSameDayAs: day) } == true, isToday = day == today, isPast = day < today, count = busy[Self.key(day)] ?? 0
        return Button { run(day) } label: {
            Text("\(calendar.component(.day, from: day))").font(.pli(15, isOn || isToday ? 700 : 400)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(isOn ? Theme.onPrimary : isToday ? Theme.link : Theme.foreground).frame(width: min(side, 50), height: min(side, 50))
                .overlay(alignment: .bottom) { if count > 0, !isPast { Circle().fill(isOn ? Theme.onPrimary : Theme.muted).frame(width: 4, height: 4).padding(.bottom, 4) } }
                .background { if isOn { Circle().fill(Theme.primary) } }.frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.press).disabled(isPast).opacity(isPast ? 0.35 : 1)
        .accessibilityLabel(day.formatted(Date.FormatStyle(date: .complete, time: .omitted, locale: Locale(identifier: "fr_FR")))).accessibilityValue(count == 0 ? "" : count == 1 ? "une tâche" : "\(count) tâches").accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
