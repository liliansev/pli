import PliKit
import SwiftUI

/// « Faire le tri », taillé comme une ligne de la barre latérale, mais de la couleur de Pli. Quand il n'y a plus rien, il se repose et le dit.
struct SortCall: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    /// Dans la barre latérale, il a la taille des autres lignes ; ailleurs, celle des boutons.
    var isRow = true

    private var isDone: Bool { box.toSort.count == 0 && box.toSort.isReady && !box.toSort.more }

    var body: some View {
        if isDone {
            HStack(spacing: 9) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 14)).foregroundStyle(isRow ? Theme.signal : Theme.primary).frame(width: SortPile.width)
                Text("Tout est trié").font(.pli(13, 500)).foregroundStyle(isRow ? Theme.Side.of(scheme).text : Theme.foreground).lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 6).frame(height: height).accessibilityElement(children: .combine)
        } else {
            Button { app.sort() } label: { Text("Faire le tri") }
                .buttonStyle(Face(left: left, height: height, radius: isRow ? 8 : 10)).help("Traiter Inbox une discussion à la fois (⇧⌘T)")
                .accessibilityLabel(box.toSort.count > 0 ? "Faire le tri, \(plural(box.toSort.count, "discussion"))\(box.toSort.more ? " ou plus" : "")" : "Faire le tri")
        }
    }

    /// Une ligne de la liste, avec l'air que macOS met autour.
    private var height: CGFloat { isRow ? Look.shared.density.side + 8 : 34 }

    /// Ce qui reste, du plus complet au plus court : la largeur de la barre décide.
    private var left: [String] {
        guard box.toSort.count > 0 else { return [] }
        let count = "\(box.toSort.count)\(box.toSort.more ? "+" : "")"
        return (box.sortingTime.map { ["\(count) en \($0)"] } ?? []) + [count]
    }

    private struct Face: ButtonStyle {
        var left: [String], height: CGFloat, radius: CGFloat
        func makeBody(configuration: Configuration) -> some View { Drawing(configuration: configuration, face: self) }

        private struct Drawing: View {
            let configuration: Configuration
            let face: Face
            @Environment(\.accessibilityReduceMotion) private var still
            @State private var over = false
            var body: some View {
                let shape = RoundedRectangle(cornerRadius: face.radius, style: .continuous)
                HStack(spacing: 9) {
                    SortPile(isOpen: over && !still)
                    configuration.label.font(.pli(13, 700)).fixedSize()
                    if !face.left.isEmpty {
                        ViewThatFits(in: .horizontal) { ForEach(face.left, id: \.self) { Text($0).fixedSize() } }.font(.pli(11.5, 650)).monospacedDigit().opacity(0.8)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    } else { Spacer(minLength: 0) }
                }
                .foregroundStyle(Theme.onSignal).padding(.leading, face.radius - 2).padding(.trailing, face.radius - 1).frame(height: face.height)
                // Sous le texte : le fond s'éclaire, les lettres restent nettes.
                .background { shape.fill(Theme.signal).overlay { shape.fill(configuration.isPressed ? Theme.onSignal.opacity(0.14) : .white.opacity(over ? 0.22 : 0)) } }
                .contentShape(shape).contentShape(.focusEffect, shape)
                .onHover { over = $0 }.animation(still ? nil : .snappy(duration: 0.2), value: over)
            }
        }
    }
}

/// Trois plis empilés. Sous la souris, la pile s'ouvre comme un jeu de cartes.
private struct SortPile: View {
    /// La largeur des icônes de la barre latérale.
    static let width: CGFloat = 18
    var isOpen: Bool
    var body: some View {
        ZStack {
            fold(0.3).rotationEffect(.degrees(isOpen ? -20 : -9), anchor: .bottom)
            fold(0.55).rotationEffect(.degrees(isOpen ? 17 : 6), anchor: .bottom)
            fold(1).overlay { Flap().stroke(Theme.signal, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)).padding(.horizontal, 2.5).padding(.top, 3).frame(height: 9.5).frame(maxHeight: .infinity, alignment: .top) }
        }.scaleEffect(0.7).frame(width: Self.width, height: 18).accessibilityHidden(true)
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
