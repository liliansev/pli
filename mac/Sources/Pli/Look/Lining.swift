import AppKit
import PliKit
import SwiftUI

/// Doublures d'enveloppes de sécurité : chaque correspondant garde la sienne.
@MainActor private enum Linings {
    static let all: [Image] = [
        tile(18, 1.1) { p in // Croisillons
            p.lines([(0, 0), (18, 18)]); p.lines([(18, 0), (0, 18)])
        },
        tile(28, 1.3) { p in // Vagues
            for y in [7.0, 21] {
                p.move(to: CGPoint(x: 0, y: y))
                p.addQuadCurve(to: CGPoint(x: 14, y: y), control: CGPoint(x: 7, y: y - 7))
                p.addQuadCurve(to: CGPoint(x: 28, y: y), control: CGPoint(x: 21, y: y + 7))
            }
        },
        tile(24, 1.2) { p in // Anneaux
            for (x, y) in [(12.0, 12.0), (0, 0), (24, 0), (0, 24), (24, 24)] { p.addEllipse(in: CGRect(x: x - 7, y: y - 7, width: 14, height: 14)) }
        },
        tile(24, 1.3) { p in // Chevrons
            for y in [6.0, 18] { p.lines([(0, y), (6, y + 6), (12, y), (18, y + 6), (24, y)]) }
        },
        tile(20, 1.5) { p in // Tirets tissés
            p.lines([(2, 5), (10, 5)]); p.lines([(15, 11), (15, 19)])
        },
        tile(24, 1.2) { p in // Écailles
            for (x, y) in [(0.0, 0.0), (-12, 12), (12, 12)] {
                p.move(to: CGPoint(x: x, y: y))
                p.addArc(center: CGPoint(x: x + 12, y: y), radius: 12, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
            }
        },
    ]
    private static func tile(_ size: CGFloat, _ width: CGFloat, _ draw: @escaping (inout Path) -> Void) -> Image {
        var path = Path()
        draw(&path)
        let shape = path.cgPath
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(shape)
            context.setLineWidth(width)
            context.setLineCap(.round)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        return Image(nsImage: image)
    }
}

private extension Path {
    mutating func lines(_ points: [(Double, Double)]) { addLines(points.map { CGPoint(x: $0.0, y: $0.1) }) }
}

struct Lining: View {
    var seed: String
    var color = Theme.lining
    var body: some View {
        Linings.all[Int(stableHash(seed) % 6)].resizable(resizingMode: .tile).foregroundStyle(color)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct Polygon: Shape {
    var points: [(Double, Double)]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: rect.minX + $0.0 * rect.width, y: rect.minY + $0.1 * rect.height) })
        path.closeSubpath()
        return path
    }
}

/// Enveloppe ouverte des états vides : la doublure se voit sous le rabat.
struct OpenEnvelope: View {
    var seed = "pli"
    var width: CGFloat = 128
    var body: some View {
        let height = width * 0.8
        ZStack(alignment: .top) {
            ZStack { Theme.primary.opacity(0.16); Lining(seed: seed, color: Theme.primary.opacity(0.45)) }
                .frame(height: height * 0.62)
                .clipShape(Polygon(points: [(0.5, 0), (1, 0.78), (1, 1), (0, 1), (0, 0.78)]))
            RoundedRectangle(cornerRadius: 7).fill(Theme.mine).bubbleShadow()
                .frame(width: width * 0.82, height: height * 0.6).offset(y: height * 0.24)
            Theme.secondary.frame(height: height * 0.52)
                .clipShape(Polygon(points: [(0, 0), (0.5, 0.58), (1, 0), (1, 1), (0, 1)]))
                .clipShape(.rect(bottomLeadingRadius: 14, bottomTrailingRadius: 14))
                .offset(y: height * 0.48)
        }
        .frame(width: width, height: height, alignment: .top).accessibilityHidden(true)
    }
}

struct EmptyState<Extra: View>: View {
    var title: String
    var text: String
    var seed: String?
    var plain = false
    @ViewBuilder var extra: Extra
    var body: some View {
        VStack(spacing: 4) {
            if !plain { OpenEnvelope(seed: seed ?? title, width: 116).padding(.bottom, 18) }
            Text(title).font(.pli(15, 700)).foregroundStyle(Theme.foreground).multilineTextAlignment(.center)
            Text(text).font(.pli(12.5)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: 260)
                .fixedSize(horizontal: false, vertical: true)
            extra
        }
        .padding(28).accessibilityElement(children: .contain)
    }
}
extension EmptyState where Extra == EmptyView {
    init(title: String, text: String, seed: String? = nil, plain: Bool = false) { self.init(title: title, text: text, seed: seed, plain: plain) { EmptyView() } }
}

struct LoadError: View {
    var message: String
    var retry: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            Text(message).font(.pli(13)).multilineTextAlignment(.center).frame(maxWidth: 280)
            Button("Réessayer", action: retry).buttonStyle(.pli)
        }.padding(28)
    }
}
