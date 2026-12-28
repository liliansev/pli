import PliKit
import SwiftUI

/// La cloche : j'attends une réponse à ce message. Sans elle, il revient le jour dit.
struct FollowButton: View {
    var box: Mailbox
    @Binding var date: Date?
    /// Un jour qui n'est pas dans le menu se choisit dans un mois, que l'écran d'écriture montre lui-même.
    @Binding var picks: Bool
    var size: CGFloat = 32
    /// Sans la place d'écrire le jour, la cloche pleine et la bulle d'aide le disent.
    var isBare = false

    var body: some View {
        let now = box.clock()
        if let day = Self.day(date, now: now) {
            Menu {
                Section("Sans réponse, il revient") {
                    ForEach(ReminderTime.choices(now: now, waits: true)) { one in
                        Toggle(isOn: Binding { one.date == day } set: { _ in date = one.date }) { Text(one.title == "Lundi" ? "Lundi prochain, \(Self.short.string(from: one.date))" : "\(one.title), \(Self.long.string(from: one.date))") }
                    }
                    Button("Autre jour…") { picks = true }
                }
                Divider()
                Button("Ne pas suivre") { date = nil }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "bell.fill").font(.system(size: size * 0.44, weight: .medium))
                    if !isBare { Text(Dates.dueDay(day, now: now)).font(.pli(12.5, 650)).lineLimit(1) }
                }.fixedSize().foregroundStyle(Theme.primary).padding(.horizontal, 8).frame(height: 28).background(Theme.primary.opacity(0.12), in: .rect(cornerRadius: 9, style: .continuous)).contentShape(.rect)
                    .accessibilityElement(children: .combine)
            }
            .menuStyle(.button).buttonStyle(.pliTouch(9)).menuIndicator(.hidden).fixedSize().padding(.leading, 2)
            .tip("Il revient \(Dates.moment(day, now: now)) si personne ne répond").accessibilityLabel("Message suivi").accessibilityValue("Il revient \(Dates.moment(day, now: now)) si personne ne répond")
        } else {
            IconButton(title: "Suivre : il revient dans 3 jours si personne ne répond", symbol: "bell", size: size) { date = ReminderTime.usual(now: now, waits: true) }
        }
    }
    /// Choisi un autre jour puis laissé là, un moment passé ne veut plus rien dire : on reprend l'habituel, comme à l'envoi.
    static func day(_ date: Date?, now: Date) -> Date? { date.flatMap { $0 > now ? $0 : ReminderTime.usual(now: now, waits: true) } }
    private static let long = format("EEEE d MMMM"), short = format("d MMMM")
    private static func format(_ pattern: String) -> DateFormatter {
        let format = DateFormatter()
        (format.locale, format.dateFormat) = (Locale(identifier: "fr_FR"), pattern)
        return format
    }
}

/// Un autre jour pour suivre ce message, par-dessus ce qu'on écrit.
struct FollowDay: View {
    var now: Date
    var choose: (Date?) -> Void
    @State private var moment: Date?
    @State private var day: VacationCalendar
    @State private var hour: Int

    init(now: Date, date: Date?, choose: @escaping (Date?) -> Void) {
        (self.now, self.choose) = (now, choose)
        let day = FollowButton.day(date, now: now), near = day.map { Calendar.current.component(.hour, from: $0) } ?? 9
        (_moment, _day) = (State(initialValue: day), State(initialValue: VacationCalendar(day: day, now: now)))
        _hour = State(initialValue: ReminderTime.hours.contains(near) ? near : 9)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Suivre ce message").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
            MomentPicker(day: $day, hour: $hour, now: now) { moment = $0 }
            Text(moment.map { "Sans réponse, il revient \(Dates.moment($0, now: now))." } ?? "Choisis un jour.").font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button("Annuler") { choose(nil) }.buttonStyle(.pli).keyboardShortcut(.cancelAction)
                Button("Choisir ce jour") { choose(moment) }.buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).disabled(moment == nil)
            }.padding(.top, 4)
        }.padding(20).frame(width: 380).background(Theme.background).font(.pli(13)).foregroundStyle(Theme.foreground)
    }
}
extension View {
    /// Montre le mois au-dessus, puis rend le clavier à ce qu'on écrivait.
    func picksFollow(_ box: Mailbox?, _ picks: Binding<Bool>, _ date: Binding<Date?>, done: @escaping () -> Void) -> some View {
        sheet(isPresented: picks, onDismiss: done) {
            FollowDay(now: box?.clock() ?? Date(), date: date.wrappedValue) { day in
                if let day { date.wrappedValue = day }
                picks.wrappedValue = false
            }.inFront()
        }
    }
}
