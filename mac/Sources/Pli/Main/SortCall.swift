import PliKit
import SwiftUI

/// L'appel de la barre latérale : tout ce qui attend dans Inbox, en un clic. Quand il n'y a plus rien, il se repose et le dit.
struct SortCall: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox

    private var isDone: Bool { box.toSort.count == 0 && box.toSort.isReady && !box.toSort.more }
    private var count: String { "\(box.toSort.count)\(box.toSort.more ? "+" : "")" }

    var body: some View {
        if isDone {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 19)).foregroundStyle(Theme.signal).frame(width: SortPile.width)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Tout est trié").font(.pli(13.5, 650)).foregroundStyle(.white)
                    Text("Inbox à zéro").font(.pli(11.5)).foregroundStyle(Theme.Side.of(scheme).text.opacity(0.85))
                }.lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).frame(height: 50).accessibilityElement(children: .combine)
        } else {
            Button { app.sort() } label: { Text("Faire le tri") }
                .buttonStyle(Face(lines: lines)).help("Traiter Inbox une discussion à la fois (⇧⌘T)")
                .accessibilityLabel(box.toSort.count > 0 ? "Faire le tri, \(plural(box.toSort.count, "discussion"))\(box.toSort.more ? " ou plus" : "")" : "Faire le tri")
        }
    }

    /// Du plus complet au plus court : la largeur de la barre décide.
    private var lines: [String] {
        guard box.toSort.count > 0 else { return [] }
        let all = "\(count) \(box.toSort.count > 1 ? "discussions" : "discussion")"
        guard let time = box.sortingTime else { return [all] }
        return ["\(all), \(time)", "\(count) en \(time)"]
    }

    private struct Face: ButtonStyle {
        var lines: [String]
        func makeBody(configuration: Configuration) -> some View { Drawing(configuration: configuration, lines: lines) }

        private struct Drawing: View {
            let configuration: Configuration
            let lines: [String]
            @Environment(\.accessibilityReduceMotion) private var still
            @State private var over = false
            var body: some View {
                let shape = RoundedRectangle(cornerRadius: 12, style: .continuous), moves = over && !still
                HStack(spacing: 10) {
                    SortPile(isOpen: moves)
                    VStack(alignment: .leading, spacing: 0) {
                        configuration.label.font(.pli(14, 750)).fixedSize()
                        if !lines.isEmpty {
                            ViewThatFits(in: .horizontal) { ForEach(lines, id: \.self) { Text($0).fixedSize() } }.font(.pli(11.5, 550)).monospacedDigit().opacity(0.78)
                        }
                    }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold)).offset(x: moves ? 2 : 0).opacity(over ? 1 : 0.7)
                }
                .foregroundStyle(Theme.onSignal).padding(.leading, 11).padding(.trailing, 13).frame(height: 50)
                .background(Theme.signal, in: shape)
                .overlay { shape.fill(configuration.isPressed ? Theme.onSignal.opacity(0.12) : .white.opacity(over ? 0.16 : 0)) }
                .contentShape(shape).contentShape(.focusEffect, shape)
                .onHover { over = $0 }.animation(.snappy(duration: 0.2), value: over)
            }
        }
    }
}

/// Trois plis empilés. Sous la souris, la pile s'ouvre comme un jeu de cartes.
private struct SortPile: View {
    static let width: CGFloat = 28
    var isOpen: Bool
    var body: some View {
        ZStack {
            fold(0.3).rotationEffect(.degrees(isOpen ? -20 : -9), anchor: .bottom)
            fold(0.55).rotationEffect(.degrees(isOpen ? 17 : 6), anchor: .bottom)
            fold(1).overlay { Flap().stroke(Theme.signal, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)).padding(.horizontal, 2.5).padding(.top, 3).frame(height: 9.5).frame(maxHeight: .infinity, alignment: .top) }
        }.frame(width: Self.width, height: 26).accessibilityHidden(true)
    }
    private func fold(_ strength: Double) -> some View {
        RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Theme.signal).overlay { RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Theme.onSignal.opacity(strength)) }.frame(width: 23, height: 16)
    }
    private struct Flap: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.addLines([CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.minY)])
            return path
        }
    }
}
