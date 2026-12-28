import PliKit
import SwiftUI

/// Le temps qu'il reste, relu chaque seconde. Le reste de la fenêtre n'est pas redessiné.
private struct SprintClock<Content: View>: View {
    var box: Mailbox
    var sprint: Sorting.Sprint
    @ViewBuilder var content: (TimeInterval) -> Content
    @State private var from = Date()
    var body: some View {
        TimelineView(.periodic(from: from, by: 1)) { _ in content(sprint.isOver ? 0 : max(0, sprint.ends.timeIntervalSince(box.clock()))) }
    }
}

/// Un anneau qui se vide. Pas de rouge, pas de clignotement : il accompagne, il ne presse pas.
struct SprintRing: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var sprint: Sorting.Sprint
    var width: CGFloat = 2.5
    var body: some View {
        SprintClock(box: box, sprint: sprint) { left in
            let part = min(1, left / Sorting.sprint)
            ZStack {
                Circle().strokeBorder(Theme.primary.opacity(0.2), lineWidth: width)
                Circle().inset(by: width / 2).trim(from: 0, to: part).stroke(Theme.primary, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
                    .opacity(part > 0 ? 1 : 0).animation(still ? nil : .linear(duration: 1), value: part)
            }
        }.accessibilityHidden(true)
    }
}

/// Dans la barre du tri : se donner deux minutes, puis voir ce qu'il en reste.
struct SprintButton: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var sprint: Sorting.Sprint?
    var verdict: String?
    @State private var over = false

    var body: some View {
        // Ce mail a l'air de tenir dans les deux minutes : le bouton le dit.
        let isQuick = sprint == nil && box.current.map(box.isQuick) == true
        Button { box.sprint() } label: {
            HStack(spacing: 7) {
                if let verdict {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).accessibilityHidden(true)
                    Text(verdict)
                } else if let sprint {
                    // L'anneau qui se vide est autour de l'avatar. Sous la souris, l'icône dit ce que fait le clic.
                    Image(systemName: over && !sprint.isOver ? "xmark" : "timer").font(.system(size: over && !sprint.isOver ? 11 : 13, weight: .semibold)).frame(width: 15).accessibilityHidden(true)
                    // La place de « 2 min » : lancer le compteur ne pousse pas les boutons d'à côté.
                    Text("2 min").hidden().overlay { SprintClock(box: box, sprint: sprint) { Text(Sorting.countdown($0)).monospacedDigit().fixedSize().accessibilityLabel($0 > 0 ? "Encore \(Sorting.brief($0))" : "Temps écoulé") } }
                } else {
                    Image(systemName: "timer").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.primary).frame(width: 15).accessibilityHidden(true)
                    Text("2 min").accessibilityLabel(isQuick ? "Se donner 2 minutes, réponse rapide" : "Se donner 2 minutes")
                }
            }
            .font(.pli(13, 650)).lineLimit(1).fixedSize()
            .foregroundStyle(verdict != nil || sprint != nil || isQuick ? Theme.primary : Theme.foreground)
            .padding(.horizontal, 12).frame(height: 32)
            .background(verdict != nil || sprint != nil || isQuick ? Theme.primary.opacity(over ? 0.24 : 0.16) : Theme.accent, in: .capsule)
            .overlay { Capsule().fill(.primary).opacity(over && verdict == nil && sprint == nil && !isQuick ? 0.07 : 0) }
            .contentShape(.capsule).contentShape(.focusEffect, .capsule)
        }
        .buttonStyle(.plain).pointed { over = $0 }.tip(help(isQuick))
        .animation(still ? nil : .snappy(duration: 0.2), value: verdict).animation(still ? nil : .snappy(duration: 0.2), value: sprint == nil)
    }
    private func help(_ isQuick: Bool) -> String {
        if let sprint { return sprint.isOver ? "Encore 2 minutes (2)" : "Arrêter le compteur (2)" }
        return isQuick ? "Une question courte : 2 minutes devraient suffire (2)" : "Se donner 2 minutes pour celle-ci (2)"
    }
}

/// Les deux minutes sont passées. Rien ne presse : on continue, ou on planifie avec les boutons juste en dessous.
struct SprintOver: View {
    var box: Mailbox
    static let height: CGFloat = 48

    /// Un texte est commencé : proposer de tout remettre à plus tard n'aiderait pas.
    static func isWriting(_ box: Mailbox) -> Bool { box.openKey.map { !box.replyText($0).isEmpty } == true }
    private var isWriting: Bool { Self.isWriting(box) }

    var body: some View {
        HStack(spacing: 14) {
            Label {
                ViewThatFits(in: .horizontal) {
                    Text(isWriting ? "Les 2 minutes sont passées. Prends le temps de finir." : "Les 2 minutes sont passées. Encore un peu, ou tu la planifies ?").fixedSize()
                    Text("Les 2 minutes sont passées").fixedSize()
                    Text("Temps écoulé").lineLimit(1)
                }
            } icon: { Image(systemName: "timer").foregroundStyle(Theme.primary) }.font(.pli(12.5, 550))
            Spacer(minLength: 0)
            Group {
                Button("Encore 2 min") { box.sprint() }
                Button("Sans compteur") { box.dropSprint() }
            }.buttonStyle(.pliWord).font(.pli(12.5, 700)).fixedSize()
        }
        .padding(.horizontal, 12).frame(height: 32).background(Theme.fill, in: .rect(cornerRadius: 10)).padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: 1000).frame(maxWidth: .infinity).background { Theme.background.ignoresSafeArea() }
        .accessibilityElement(children: .contain)
        .onAppear { AccessibilityNotification.Announcement("Les 2 minutes sont passées").post() }
    }
}
