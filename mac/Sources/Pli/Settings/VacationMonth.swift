import PliKit
import SwiftUI

struct VacationDates: View {
    @Binding var draft: VacationDraft
    @Binding var editing: VacationCalendar?
    @State private var hovered: VacationCalendar.Field?

    var body: some View {
        let dates = editing ?? VacationCalendar(draft, field: .start)
        HStack(spacing: 12) {
            field(.start, title: "Premier jour", date: dates.start, fallback: "Dès l’activation")
            field(.end, title: "Dernier jour", date: dates.end, fallback: "Sans date de fin")
        }.padding(.vertical, 10)
    }

    private func field(_ field: VacationCalendar.Field, title: String, date: Date?, fallback: String) -> some View {
        let active = editing?.field == field
        let value = date?.formatted(.dateTime.locale(.init(identifier: "fr_FR")).weekday().day().month().year()) ?? fallback
        return HStack(spacing: 0) {
            Button {
                if editing == nil { editing = VacationCalendar(draft, field: field) }
                else { editing?.focus(field) }
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: "calendar").font(.system(size: 18, weight: .medium))
                        .foregroundStyle(active ? Theme.primary : Theme.muted)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.pli(12, 550)).foregroundStyle(active ? Theme.primary : Theme.muted)
                        Text(value).font(.pli(15, 600)).lineLimit(1)
                    }
                }
                .padding(.leading, 14).frame(maxWidth: .infinity, alignment: .leading).frame(height: 54)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(title).accessibilityValue(value)
            .accessibilityAddTraits(active ? .isSelected : [])
            if date != nil {
                Button {
                    if editing != nil { editing?.clear(field) }
                    else if field == .start { draft.hasStart = false }
                    else { draft.hasEnd = false }
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                        .foregroundStyle(Theme.muted).frame(width: 36, height: 48).contentShape(Rectangle())
                }
                .help(field == .start ? "Retirer la date de début" : "Retirer la date de fin")
                .accessibilityLabel(field == .start ? "Retirer la date de début" : "Retirer la date de fin")
            }
        }
        .buttonStyle(.plain)
        .background(active ? Theme.selection : hovered == field ? Theme.accent : Theme.background, in: .rect(cornerRadius: 10, style: .continuous))
        .onHover { hovered = $0 ? field : nil }
    }
}

struct VacationMonth: View {
    @Binding var selection: VacationCalendar
    let close: (VacationCalendar?) -> Void
    private enum Focus { case grid, input }
    @FocusState private var focus: Focus?
    @State private var input = ""
    @State private var showInput = false
    @State private var keyboardCursor = false

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                header.frame(height: 36)
                HStack(spacing: 0) {
                    ForEach(["Lun", "Mar", "Mer", "Jeu", "Ven", "Sam", "Dim"], id: \.self) { name in
                        Text(name).font(.pli(12.5, 600)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
                    }
                }.frame(height: 26).accessibilityHidden(true)
                grid
            }
            .padding(.horizontal, 15).padding(.vertical, 9)
            .background(Theme.fill, in: .rect(cornerRadius: 14, style: .continuous))
            footer
        }
        .onAppear { focus = .grid }
        .onChange(of: selection.field) { resetFocus() }
    }

    private var header: some View {
        let month = selection.month.formatted(.dateTime.locale(.init(identifier: "fr_FR")).month(.wide).year())
        return HStack(spacing: 8) {
            Text(month.prefix(1).uppercased() + month.dropFirst()).font(.pli(17, 700))
                .accessibilityAddTraits(.isHeader).padding(.leading, 6)
            Spacer()
            if showInput {
                TextField("JJ/MM/AAAA", text: $input)
                    .textFieldStyle(.plain).focused($focus, equals: .input).font(.pli(15, 550))
                    .accessibilityLabel(selection.field == .start ? "Date de début" : "Date de fin")
                    .onSubmit { acceptInput() }
                    .padding(.horizontal, 10).frame(width: 128, height: 32)
                    .background(Theme.background, in: .rect(cornerRadius: 9))
                    .task { await Task.yield(); focus = .input }
                Button("Choisir", action: acceptInput).buttonStyle(.pli).disabled(selection.typedDay(input) == nil)
                tool("xmark", "Fermer la saisie", action: resetFocus)
            } else {
                tool("keyboard", "Saisir une date") { showInput = true }
                Button {
                    selection.goToToday()
                    resetFocus()
                } label: {
                    Text("Aujourd’hui").font(.pli(13, 600)).padding(.horizontal, 10).frame(height: 30)
                        .background(Theme.background, in: .capsule).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Revenir au mois en cours")
                tool("chevron.left", "Mois précédent") { moveMonth(-1) }
                tool("chevron.right", "Mois suivant") { moveMonth(1) }
            }
        }.foregroundStyle(Theme.foreground)
    }

    private func tool(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    private var grid: some View {
        let weeks = selection.weeks
        return VStack(spacing: 0) {
            ForEach(weeks, id: \.first) { week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { date in
                        VacationDay(date: date, selection: selection, keyboard: focus == .grid && keyboardCursor) {
                            selection.select(date)
                            resetFocus()
                        }
                    }
                }.frame(height: 210 / CGFloat(weeks.count))
            }
        }
        .focusable().focused($focus, equals: .grid).focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat], action: navigate)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Group {
                if showInput {
                    if input.count >= 10 && selection.typedDay(input) == nil {
                        Text("Cette date n’existe pas.").foregroundStyle(Theme.destructive)
                    } else {
                        Text("Saisis une date au format JJ/MM/AAAA.")
                    }
                } else if !selection.inOrder {
                    Text("La fin précède le début.").foregroundStyle(Theme.destructive)
                } else if let count = selection.dayCount {
                    Text(count == 1 ? "1 jour d’absence" : "\(count) jours d’absence")
                } else if selection.start != nil && selection.field == .end {
                    Text("Choisis une fin si tu la connais.")
                } else {
                    Text(selection.field == .start ? "Choisis le premier jour" : "Choisis le dernier jour")
                }
            }.font(.pli(13.5, 550)).foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            Button("Annuler") { close(nil) }.buttonStyle(.pli).keyboardShortcut(.cancelAction)
            Button("Choisir ces dates") { close(selection) }.buttonStyle(.pliPrimary)
                .keyboardShortcut(.return, modifiers: .command).disabled(!selection.inOrder || showInput)
        }
    }

    private func acceptInput() {
        guard let date = selection.typedDay(input) else { return }
        selection.select(date)
        resetFocus()
    }

    private func resetFocus() {
        showInput = false
        input = ""
        keyboardCursor = false
        focus = .grid
    }

    private func moveMonth(_ step: Int) {
        selection.move(months: step)
        resetFocus()
    }

    private func navigate(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.intersection([.command, .control, .option]).isEmpty else { return .ignored }
        switch press.key {
        case .leftArrow: selection.move(days: -1)
        case .rightArrow: selection.move(days: 1)
        case .upArrow: selection.move(days: -7)
        case .downArrow: selection.move(days: 7)
        case .pageUp: selection.move(months: -1)
        case .pageDown: selection.move(months: 1)
        case .return, .space:
            if press.phase == .down { selection.select(selection.cursor) }
        default: return .ignored
        }
        keyboardCursor = true
        return .handled
    }
}

/// Chaque jour gère son propre survol pour ne pas recalculer la grille au passage de la souris.
struct VacationDay: View {
    let date: Date
    let selection: VacationCalendar
    let keyboard: Bool
    /// Ce jour ne peut pas être choisi.
    var isOff = false
    let choose: () -> Void
    @State private var hovered = false

    var body: some View {
        let first = date == selection.start, last = date == selection.end
        let edge = first || last
        let today = date == selection.today
        let current = selection.calendar.isDate(date, equalTo: selection.month, toGranularity: .month)
        let between = selection.start.map { $0 <= date } == true && selection.end.map { date <= $0 } == true
        let highlighted = hovered || (keyboard && date == selection.cursor)
        let number = selection.calendar.component(.day, from: date)
        return Button(action: choose) {
            ZStack {
                if between && !(first && last) { band(first: first, last: last) }
                Circle().fill(edge ? Theme.primary : highlighted ? Theme.primary.opacity(0.13) : Color.clear)
                    .frame(width: 32, height: 32)
                    .overlay { if highlighted { Circle().strokeBorder(Theme.primary.opacity(0.65)) } }
                Text("\(number)").font(.pli(16, edge || today ? 700 : 500))
                    .foregroundStyle(edge ? Theme.onPrimary : current || between ? Theme.foreground : Theme.muted)
                if today {
                    Capsule().fill(edge ? Theme.onPrimary : Theme.primary).frame(width: 12, height: 2).offset(y: 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).disabled(isOff).opacity(isOff ? 0.4 : 1)
        .onHover { hovered = $0 && !isOff }
        .accessibilityLabel(date.formatted(.dateTime.locale(.init(identifier: "fr_FR")).weekday(.wide).day().month(.wide).year()))
        .accessibilityValue(first && last ? "Jour unique" : first ? "Premier jour" : last ? "Dernier jour" : today ? "Aujourd’hui" : "")
        .accessibilityAddTraits(edge || between ? .isSelected : [])
    }

    private func band(first: Bool, last: Bool) -> some View {
        let weekday = selection.calendar.component(.weekday, from: date)
        let left: CGFloat = weekday == 2 ? 16 : 0
        let right: CGFloat = weekday == 1 ? 16 : 0
        return HStack(spacing: 0) {
            if first { Color.clear }
            Theme.selection
            if last { Color.clear }
        }.frame(height: 32)
        .clipShape(.rect(topLeadingRadius: left, bottomLeadingRadius: left, bottomTrailingRadius: right, topTrailingRadius: right))
    }
}
