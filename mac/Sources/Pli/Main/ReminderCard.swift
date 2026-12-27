import PliKit
import SwiftUI

struct ReminderRequest: Identifiable {
    let id = UUID()
    var list: [Conversation]
    /// Le dernier mot est de moi : c'est leur réponse que j'attends.
    var waits: Bool
    var current: Reminder?
    var only: [ThreadSummary]?
}

/// Quand faire revenir cette discussion. Tout se choisit d'une touche ou d'un clic.
struct ReminderCard: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var request: ReminderRequest
    var close: () -> Void
    @State private var onlySilence: Bool
    @State private var at = 0
    @State private var picking = false
    @State private var isSilent = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    init(box: Mailbox, request: ReminderRequest, close: @escaping () -> Void) {
        (self.box, self.request, self.close) = (box, request, close)
        _onlySilence = State(initialValue: request.waits && request.current?.unlessAnswered != false)
    }

    private var now: Date { box.clock() }
    private var choices: [ReminderTime.Choice] { ReminderTime.choices(now: now, waits: request.waits) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                if picking { IconButton(title: "Revenir aux moments proposés", symbol: "chevron.left") { picking = false } }
                VStack(alignment: .leading, spacing: 2) {
                    Text(picking ? "Choisir une date" : "Me le rappeler").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text(about).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                CloseButton(close: close)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            if picking { ReminderDate(now: now, start: request.current.flatMap { $0.landed ? nil : $0.due }, choose: choose) } else {
                if let nudge { self.nudge(nudge) }
                list
            }
            if request.waits {
                Theme.border.frame(height: 1)
                Toggle(isOn: $onlySilence) { Text("Seulement si personne ne répond").font(.pli(13, 550)).frame(maxWidth: .infinity, alignment: .leading) }
                    .toggleStyle(.switch).tint(Theme.primary).controlSize(.small).padding(.horizontal, 20).frame(height: 48)
            }
            if isSilent {
                Theme.border.frame(height: 1)
                NotificationsRefused().padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .task { isSilent = await AppDelegate.shared?.notificationsAreRefused() == true }
        .frame(width: 380)
        .goesBack(picking) { picking = false }
        .animation(still ? nil : .easeOut(duration: 0.12), value: picking)
    }

    private var about: String {
        guard request.list.count == 1, let one = request.list.first else { return "\(request.list.count) discussions" }
        return "\(one.title) · \(one.subject)"
    }

    /// Revenue, et déjà repoussée : la reporter encore reste possible, mais on propose d'en finir.
    private var nudge: Conversation? {
        guard let current = request.current, current.landed, current.postponed > 1, !request.waits, request.list.count == 1 else { return nil }
        return request.list[0]
    }
    private func nudge(_ one: Conversation) -> some View {
        // Depuis l'accueil, la carte porte sur ces sujets-là, pas sur toute la discussion.
        let threads = (request.only ?? box.scope(one)).filter(\.inInbox)
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Déjà repoussée \(request.current?.postponed ?? 2) fois").font(.pli(13.5, 650))
                Text("Et si tu en finissais maintenant ?").font(.pli(12.5)).foregroundStyle(Theme.muted)
            }.accessibilityElement(children: .combine)
            HStack(spacing: 6) {
                if box.isSortable(one) { Button { close(); app.sprint(one, starts: true) } label: { Label("2 minutes", systemImage: "timer") }.buttonStyle(.pliPrimary) }
                Button("À faire") { close(); app.plan(one, only: request.only) }.buttonStyle(.pli)
                if !threads.isEmpty { Button("Archiver") { close(); if request.only == nil { box.dismiss([one], .archive) } else { box.archive(threads) } }.buttonStyle(.pli) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Theme.fill, in: .rect(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16).padding(.bottom, 10)
    }

    private var list: some View {
        VStack(spacing: 2) {
            ForEach(Array(choices.enumerated()), id: \.element.id) { i, choice in
                line(i, choice.title, Dates.brief(choice.date, now: now)) { choose(choice.date) }.accessibilityLabel("\(choice.title), \(Dates.moment(choice.date, now: now))")
            }
            line(choices.count, "Choisir une date…", nil) { picking = true }
        }
        .padding(.horizontal, 10).padding(.bottom, 10)
        .focusable().focusEffectDisabled().focused($focused)
        .task { focused = true }
        .onKeyPress(phases: [.down, .repeat]) { press in
            switch press.key {
            case .downArrow: at = min(at + 1, choices.count)
            case .upArrow: at = max(at - 1, 0)
            case .return where press.phase == .down: if choices.indices.contains(at) { choose(choices[at].date) } else { picking = true }
            default: return .ignored
            }
            return .handled
        }
    }

    /// La souris et les flèches partagent la même ligne allumée, comme dans un menu.
    private func line(_ i: Int, _ title: String, _ date: String?, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack {
                Text(title).font(.pli(14, 550))
                Spacer(minLength: 12)
                if let date { Text(date).font(.pli(13)).monospacedDigit().foregroundStyle(Theme.muted) }
                else { Image(systemName: "calendar").font(.system(size: 13)).foregroundStyle(Theme.muted) }
            }
            .padding(.horizontal, 10).frame(height: 38)
            .background(at == i ? Theme.selection : .clear, in: .rect(cornerRadius: 10, style: .continuous)).contentShape(.rect)
        }.buttonStyle(.plain).focusable(false).pointed { if $0 { at = i } }
    }

    private func choose(_ date: Date) {
        box.remind(request.list, at: date, unlessAnswered: request.waits && onlySilence, only: request.only)
        close()
    }
}

/// Le mois en grand, d'où l'on choisit un jour à la souris ou aux flèches.
struct DayGrid: View {
    @Binding var day: VacationCalendar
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
            let weeks = day.weeks
            VStack(spacing: 0) {
                ForEach(weeks, id: \.first) { week in
                    HStack(spacing: 0) { ForEach(week, id: \.self) { date in VacationDay(date: date, selection: day, keyboard: false, isOff: isOff(date)) { pick(date) } } }
                        .frame(height: 210 / CGFloat(weeks.count))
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
        // Rien de choisi : la première flèche pose le jour sur aujourd'hui.
        if let next = day.start.map({ day.calendar.date(byAdding: .day, value: step, to: $0) }) ?? day.today { pick(next) }
        return .handled
    }
}

/// Un jour dans la grille du mois, puis une heure.
private struct ReminderDate: View {
    let now: Date
    var choose: (Date) -> Void
    @State private var day: VacationCalendar
    @State private var hour: Int

    init(now: Date, start: Date?, choose: @escaping (Date) -> Void) {
        (self.now, self.choose) = (now, choose)
        let first = start ?? Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
        _day = State(initialValue: VacationCalendar(day: first, now: now))
        let near = start.map { Calendar.current.component(.hour, from: $0) } ?? 9
        _hour = State(initialValue: ReminderTime.hours.contains(near) ? near : 9)
    }

    private func date(_ day: Date, _ hour: Int) -> Date? { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day) }
    private func hours(_ day: Date) -> [Int] { ReminderTime.hours.filter { date(day, $0).map { $0 > now } == true } }
    private var chosen: Date? { day.start.flatMap { date($0, hour) } }

    var body: some View {
        VStack(spacing: 12) {
            DayGrid(day: $day) { hours($0).isEmpty } choose: { date in
                let open = hours(date)
                if !open.contains(hour) { hour = open[0] }
            }
            Segments("Heure", selection: $hour, (day.start.map(hours) ?? ReminderTime.hours).map { ("\($0) h", $0) })
            HStack(spacing: 10) {
                Text(chosen.map { Dates.moment($0, now: now) } ?? "").font(.pli(13, 550)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Button("Me le rappeler") { if let chosen { choose(chosen) } }.buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).disabled(chosen.map { $0 <= now } ?? true)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 16)
    }
}

/// Au-dessus de la réponse : ce que Pli a retenu de cette discussion, et comment en finir.
struct ReminderBar: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var conversation: Conversation
    var reminder: Reminder

    var body: some View {
        HStack(spacing: 14) {
            Label { ViewThatFits(in: .horizontal) { Text(text).fixedSize(); Text(short).lineLimit(1) } } icon: { Image(systemName: reminder.landed ? "clock.badge.exclamationmark" : "clock").foregroundStyle(Theme.primary) }.font(.pli(12.5, 550))
            Spacer(minLength: 0)
            Group {
                Button(reminder.landed ? "Me le rappeler" : "Modifier") { app.remind([conversation]) }
                Button(reminder.landed ? "C’est fait" : "Annuler") { box.finish(reminder) }
            }.buttonStyle(.pliWord).font(.pli(12.5, 700)).fixedSize()
        }
        .padding(.horizontal, 12).frame(height: 32).background(Theme.fill, in: .rect(cornerRadius: 10)).padding(.horizontal, 16).padding(.top, 8).frame(maxWidth: 1000)
        .accessibilityElement(children: .contain)
    }
    /// À l'étroit, l'essentiel plutôt qu'une phrase coupée.
    private var short: String { reminder.landed ? "Rappel" : Dates.brief(reminder.due, now: box.clock()) }
    private var text: String {
        if reminder.landed { return reminder.unlessAnswered ? "Toujours pas de réponse" : reminder.postponed > 1 ? "De retour, après \(reminder.postponed) reports" : "C’est le moment d’y revenir" }
        return "Reviendra \(Dates.moment(reminder.due, now: box.clock()))" + (reminder.unlessAnswered ? ", sauf réponse" : "")
    }
}
