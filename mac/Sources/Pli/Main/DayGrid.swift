import PliKit
import SwiftUI

/// Le mois en grand, d'où l'on choisit un jour à la souris ou aux flèches.
struct DayGrid: View {
    @Binding var day: VacationCalendar
    /// Peu de place : les semaines passées s'effacent, l'œil tombe sur celle-ci.
    var isShort = false
    var isOff: (Date) -> Bool
    var choose: (Date) -> Void
    @FocusState private var focused: Bool
    private var isFirstMonth: Bool { day.calendar.isDate(day.month, equalTo: day.today, toGranularity: .month) }

    var body: some View {
        let month = day.month.formatted(.dateTime.locale(.init(identifier: "fr_FR")).month(.wide).year())
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text(month.prefix(1).uppercased() + month.dropFirst()).font(.pli(15, 700)).accessibilityAddTraits(.isHeader)
                Spacer()
                IconButton(title: "Mois précédent", symbol: "chevron.left") { day.move(months: -1) }.disabled(isFirstMonth).opacity(isFirstMonth ? Theme.off : 1)
                IconButton(title: "Mois suivant", symbol: "chevron.right") { day.move(months: 1) }
            }.padding(.leading, 8).frame(height: 34)
            HStack(spacing: 0) {
                ForEach(["Lun", "Mar", "Mer", "Jeu", "Ven", "Sam", "Dim"], id: \.self) { Text($0).font(.pli(12, 600)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity) }
            }.frame(height: 26).accessibilityHidden(true)
            let weeks = isShort ? day.weeks.filter { $0.last.map { $0 >= day.today } == true } : day.weeks
            VStack(spacing: 0) {
                ForEach(weeks, id: \.first) { week in
                    HStack(spacing: 0) { ForEach(week, id: \.self) { date in VacationDay(date: date, selection: day, keyboard: false, isOff: isOff(date)) { pick(date) } } }
                        .frame(height: isShort ? 36 : 210 / CGFloat(weeks.count))
                }
            }
            .focusable().focused($focused).focusEffectDisabled()
            .onKeyPress(phases: [.down, .repeat], action: navigate)
        }
        .padding(.horizontal, 10).padding(.vertical, 8).background(Theme.fill, in: .rect(cornerRadius: 14, style: .continuous))
        .task { focused = true }
    }

    private func pick(_ date: Date) {
        guard !isOff(date) else { return }
        day.pick(date)
        choose(date)
        focused = true
    }
    private func navigate(_ press: KeyPress) -> KeyPress.Result {
        let step: Int? = switch press.key { case .leftArrow: -1; case .rightArrow: 1; case .upArrow: -7; case .downArrow: 7; default: nil }
        guard let step, press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        // Rien de choisi : la première flèche pose le jour sur le premier possible, aujourd'hui ou demain.
        let first = (0...1).lazy.compactMap { day.calendar.date(byAdding: .day, value: $0, to: day.today) }.first { !isOff($0) }
        if let next = day.start.map({ day.calendar.date(byAdding: .day, value: step, to: $0) }) ?? first {
            pick(next)
            announce(isOff(next) ? "Indisponible" : next.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "fr_FR"))))
        }
        return .handled
    }
}
