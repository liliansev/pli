import PliKit
import SwiftUI

/// La cloche : j'attends une réponse à ce message. Sans elle, il revient le jour dit.
struct FollowButton: View {
    var box: Mailbox
    @Binding var date: Date?
    /// Le choix du jour est à l'écran : le clavier s'est refermé, mais on écrit toujours.
    var isPicking: Binding<Bool> = .constant(false)
    @State private var picks = false

    var body: some View {
        let now = box.clock()
        Group {
            if let day = Self.day(date, now: now) {
                Menu {
                    Section("Sans réponse, il revient") {
                        ForEach(ReminderTime.choices(now: now, waits: true)) { one in
                            Toggle(isOn: Binding { one.date == day } set: { _ in date = one.date }) { Text(one.title == "Lundi" ? "Lundi prochain" : one.title); Text(Self.detail.format(one.date)) }
                        }
                        Button("Autre jour…", systemImage: "calendar") { isPicking.wrappedValue = true; picks = true }
                    }
                    Button("Ne pas suivre", systemImage: "bell.slash") { date = nil }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "bell.fill").font(.system(size: 16, weight: .medium))
                        Text(Dates.dueDay(day, now: now)).font(.pli(14, 650)).lineLimit(1)
                    }.fixedSize().foregroundStyle(Theme.primary).padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }.menuOrder(.fixed).accessibilityLabel("Message suivi").accessibilityValue("Il revient \(Dates.moment(day, now: now)) si personne ne répond")
            } else {
                Button { date = ReminderTime.usual(now: now, waits: true) } label: { Image(systemName: "bell").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.foreground).frame(width: 44, height: 44).contentShape(.rect) }
                    .buttonStyle(.press).accessibilityLabel("Suivre ce message").accessibilityHint("Il revient dans trois jours si personne ne répond")
            }
        }
        .sensoryFeedback(.selection, trigger: date)
        .sheet(isPresented: $picks) { DateSheet(box: box, moment: date, waits: true, isFull: false) { date = $0 }.modifier(Dress()) }
        .onChange(of: picks) { _, now in isPicking.wrappedValue = now }
    }
    /// Le jour où il revient. Choisi puis laissé là, un moment passé ne veut plus rien dire : c'est le jour habituel.
    static func day(_ date: Date?, now: Date) -> Date? { date.flatMap { $0 > now ? $0 : ReminderTime.usual(now: now, waits: true) } }
    private static let detail = Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide).day().month(.wide)
}
