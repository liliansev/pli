import SwiftUI

/// L'enveloppe jaune des petites scènes : rien à faire, fin du tri. Le logo, c'est `Seal`.
struct Envelope: View {
    var width: CGFloat = 120
    var body: some View {
        Canvas { context, size in
            let k = size.width / 40
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 12) * k, y: (y - 17) * k) }
            let paper = Path(roundedRect: CGRect(origin: at(12, 17), size: CGSize(width: 40 * k, height: 31 * k)), cornerRadius: 8 * k, style: .continuous)
            var tail = Path()
            tail.move(to: at(17, 44)); tail.addLine(to: at(17, 54.4)); tail.addQuadCurve(to: at(18.2, 54.6), control: at(17.2, 55.6)); tail.addLine(to: at(28, 47)); tail.closeSubpath()
            context.fill(paper.union(tail), with: .color(Theme.signal))
            var fold = Path()
            fold.move(to: at(17.5, 25)); fold.addLine(to: at(29, 35.2)); fold.addQuadCurve(to: at(35, 35.2), control: at(32, 37.8)); fold.addLine(to: at(46.5, 25))
            context.stroke(fold, with: .color(Theme.onSignal), style: StrokeStyle(lineWidth: 3.4 * k, lineCap: .round, lineJoin: .round))
        }
        .frame(width: width, height: width * 38 / 40).accessibilityHidden(true)
    }
}
