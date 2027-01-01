import PliKit
import SwiftUI

/// La coche appartient à la tâche, même si sa place est reprise par une autre.
struct TodoCompletion<Content: View>: View {
    var box: Mailbox
    var todo: Todo
    var inThread = false
    @ViewBuilder var content: (Bool, @escaping () -> Void) -> Content
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var marking = false

    var body: some View {
        content(marking || todo.done != nil, toggle)
            .onChange(of: todo.done) { marking = false }
            .onChange(of: todo.moment) { marking = false }
    }

    private func toggle() {
        guard !marking else { return }
        guard todo.done == nil else { return box.check(todo, false) }
        guard !still else { return finish() }
        marking = true
        // Une fois le trait dessiné, laisser le temps de le lire avant de retirer la ligne.
        Task {
            try? await Task.sleep(for: .milliseconds(330))
            finish()
        }
    }

    private func finish() {
        // Le clavier ou Rappels a pu cocher la même échéance entre-temps.
        guard let current = box.todos.first(where: { $0.id == todo.id }), current.done == nil,
              current.moment == todo.moment else { return }
        if inThread { box.finish(current) } else { box.check(current) }
    }
}

/// Le texte voisin ouvre l'e-mail. Seul le cercle, avec une marge de visée, coche la tâche.
struct TodoCheck: View {
    var todo: Todo
    var checked: Bool
    var size: CGFloat = 18
    var inList = false
    var action: () -> Void
    @State private var over = false

    var body: some View {
        let title = todo.done == nil ? "C’est fait" : "Remettre à faire"
        Button(action: action) {
            CheckDisc(on: checked, over: over, size: size)
                .padding(6).contentShape(.rect)
        }
        .buttonStyle(CheckPress()).contentShape(.focusEffect, .circle)
        .focusable(!inList, interactions: .activate).pointed { over = $0 }.padding(-6)
        .tip(title).accessibilityLabel("\(title) : \(todo.title)")
    }
}

private struct CheckPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.88 : 1)
            .animation(still ? nil : .smooth(duration: configuration.isPressed ? 0.07 : 0.14), value: configuration.isPressed)
    }
}

/// Le survol souligne le contour. Le disque et la coche sont réservés au clic.
struct CheckDisc: View {
    var on: Bool
    var over: Bool
    var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let firm = Look.shared.isFirm
        ZStack {
            Circle().fill(Theme.primary.opacity(over ? 0.09 : 0))
                .overlay {
                    Circle().strokeBorder(over || firm ? Theme.primary : Theme.muted.opacity(0.82), lineWidth: firm ? 2 : 1.5)
                }
                .opacity(on ? 0 : 1)
                .animation(still ? nil : .easeOut(duration: 0.1), value: over)
                .animation(still ? nil : .easeIn(duration: 0.11), value: on)
            Circle().fill(Theme.signal)
                .overlay { Circle().strokeBorder(firm ? Theme.onSignal : Theme.signalEdge, lineWidth: firm ? 1.5 : 0.8) }
                .scaleEffect(on ? 1 : 0.5).opacity(on ? 1 : 0)
                .animation(still ? nil : .easeOut(duration: 0.12), value: on)
            Path { p in
                p.move(to: CGPoint(x: size * 0.26, y: size * 0.51))
                p.addLine(to: CGPoint(x: size * 0.43, y: size * 0.68))
                p.addLine(to: CGPoint(x: size * 0.75, y: size * 0.33))
            }
            .trim(from: 0, to: on ? 1 : 0)
            .stroke(Theme.onSignal, style: StrokeStyle(lineWidth: size * 0.115, lineCap: .round, lineJoin: .round))
            .animation(still ? nil : .easeOut(duration: 0.14).delay(on ? 0.065 : 0), value: on)
        }.frame(width: size, height: size)
    }
}
