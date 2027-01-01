import PliKit
import SwiftUI

/// La même validation dans Aujourd’hui, la liste complète, la discussion et le tri.
/// Le texte garde son action propre, seul le rond coche.
struct TodoLine<Content: View>: View {
    var box: Mailbox
    var todo: Todo
    var inset: CGFloat = 0
    var inThread = false
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var marking = false

    var body: some View {
        let title = todo.done == nil ? "Cocher" : "Remettre à faire"
        HStack(alignment: inThread ? .center : .top, spacing: 0) {
            Button(action: toggle) {
                CheckDisc(on: todo.done != nil || marking)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(CheckPress())
            .sensoryFeedback(.success, trigger: marking) { _, now in now }
            .accessibilityLabel("\(title) : \(todo.title)")
            .accessibilityInputLabels([title, "\(title) \(todo.title)"])
            .padding(.top, inset)
            content
                .opacity(marking ? 0.48 : 1)
                .animation(marking && !still ? .easeOut(duration: 0.14).delay(0.1) : nil, value: marking)
                .allowsHitTesting(!marking)
        }
        // Une tâche récurrente peut rester à l’écran avec la même identité.
        .onChange(of: todo.moment) { marking = false }
        .onChange(of: todo.done) { marking = false }
    }

    private func toggle() {
        guard !marking else { return }
        guard todo.done == nil else { return box.check(todo, false) }
        marking = true
        guard !still else { return finish() }
        Task {
            try? await Task.sleep(for: .milliseconds(330))
            finish()
        }
    }

    private func finish() {
        // Un autre geste ou Rappels a pu traiter cette échéance pendant le tracé.
        guard let current = box.todos.first(where: { $0.id == todo.id }), current.done == nil,
              current.moment == todo.moment else { return }
        if inThread { box.finish(current) } else { box.check(current) }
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

/// Le disque se remplit et le trait suit le même tracé que sur Mac.
private struct CheckDisc: View {
    var on: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let size: CGFloat = 22
        let firm = contrast == .increased
        ZStack {
            Circle().strokeBorder(firm ? Theme.primary : Theme.muted.opacity(0.82), lineWidth: firm ? 2 : 1.6)
                .opacity(on ? 0 : 1)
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
