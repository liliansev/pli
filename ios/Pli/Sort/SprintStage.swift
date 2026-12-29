import PliKit
import SwiftUI

/// L'heure tourne : ce qu'il reste, chaque seconde.
struct SprintClock<Content: View>: View {
    var box: Mailbox
    var sprint: Sorting.Sprint
    @ViewBuilder var content: (TimeInterval) -> Content
    var body: some View {
        // Calé sur la fin : la seconde change en même temps partout.
        TimelineView(.periodic(from: sprint.ends.addingTimeInterval(-Sorting.sprint), by: 1)) { _ in content(sprint.isOver ? 0 : max(0, sprint.ends.timeIntervalSince(box.clock()))) }
    }
}

/// Le temps qui reste, en cercle. Il se vide dans le sens des aiguilles.
struct SprintRing: View {
    var part: Double
    var width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            Circle().stroke(Theme.foreground.opacity(0.1), lineWidth: width)
            Circle().trim(from: 1 - min(1, max(0, part)), to: 1).stroke(Theme.signal, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90)).opacity(part > 0 ? 1 : 0)
        }.padding(width / 2).animation(still ? nil : .linear(duration: 1), value: part).accessibilityHidden(true)
    }
}

/// Deux minutes pour une seule chose : le cercle, et ce qu'on me demande. Les gestes restent en bas. Rien ne sonne et rien ne s'arrête.
struct SprintStage: View {
    var box: Mailbox
    var sprint: Sorting.Sprint
    var read: () -> Void
    @ScaledMetric(relativeTo: .title) private var digits: CGFloat = 62

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 20)
                    SprintClock(box: box, sprint: sprint) { left in
                        ZStack {
                            SprintRing(part: left / Sorting.sprint, width: 16).shadow(color: Theme.signal.opacity(0.35), radius: 22)
                            VStack(spacing: 2) {
                                Text(Sorting.countdown(left)).font(.custom("WixMadeforDisplay-Regular", fixedSize: min(digits, 76)).weight(.heavy)).monospacedDigit().contentTransition(.numericText(countsDown: true)).animation(.snappy(duration: 0.3), value: Int(left))
                                if left == 0 { Text("Deux minutes passées").font(.pli(14, 600)).foregroundStyle(Theme.muted).dynamicTypeSize(...DynamicTypeSize.xLarge) }
                            }
                        }
                        .frame(width: side(space.size), height: side(space.size))
                        .accessibilityElement(children: .ignore).accessibilityLabel(left == 0 ? "Deux minutes passées" : "Encore \(Sorting.brief(left))").accessibilityAddTraits(.updatesFrequently)
                    }
                    if let conversation = box.current {
                        let said = task(conversation)
                        VStack(spacing: 8) {
                            Text(said.text).font(.pli(18, 650)).lineLimit(5).multilineTextAlignment(.center)
                            if !said.subject.isEmpty { Text(said.subject).font(.pli(15)).foregroundStyle(Theme.muted).lineLimit(1) }
                        }.padding(.top, 34).padding(.horizontal, 32).accessibilityElement(children: .combine)
                    }
                    Button("Lire la discussion", action: read).buttonStyle(.word).font(.pli(15, 650)).foregroundStyle(Theme.primary).padding(.top, 12)
                    Spacer(minLength: 20)
                }.frame(maxWidth: .infinity, minHeight: space.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .background { Theme.chat.ignoresSafeArea() }
        .sensoryFeedback(.success, trigger: sprint.isOver) { _, now in now }
        // Deux minutes sans toucher l'écran, c'est plus que la mise en veille.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }.onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
    private func side(_ size: CGSize) -> CGFloat { min(270, size.width * 0.68, size.height * 0.5) }
    /// Ma tâche si elle est notée, sinon la demande dans ses mots, sinon le début du message.
    private func task(_ conversation: Conversation) -> (text: String, subject: String) {
        let subject = stripSubjectPrefix(conversation.last.subject)
        if let todo = box.sortingTodo { return (todo.title, subject) }
        let said = box.question(in: conversation) ?? conversation.last.snippet
        return said.isEmpty ? (subject, "") : (said, subject)
    }
}
