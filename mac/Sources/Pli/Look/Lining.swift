import AppKit
import PliKit
import SwiftUI

/// Doublures d'enveloppes de sécurité, dessinées au trait sur un carreau qui se répète.
@MainActor private enum Linings {
    static let all: [Motif: Image] = [
        .cross: tile(18, 1.1) { p in
            p.lines([(0, 0), (18, 18)]); p.lines([(18, 0), (0, 18)])
        },
        .waves: tile(28, 1.3) { p in
            for y in [7.0, 21] {
                p.move(to: CGPoint(x: 0, y: y))
                p.addQuadCurve(to: CGPoint(x: 14, y: y), control: CGPoint(x: 7, y: y - 7))
                p.addQuadCurve(to: CGPoint(x: 28, y: y), control: CGPoint(x: 21, y: y + 7))
            }
        },
        .rings: tile(24, 1.2) { p in
            for (x, y) in [(12.0, 12.0), (0, 0), (24, 0), (0, 24), (24, 24)] { p.addEllipse(in: CGRect(x: x - 7, y: y - 7, width: 14, height: 14)) }
        },
        .chevrons: tile(24, 1.3) { p in
            for y in [6.0, 18] { p.lines([(0, y), (6, y + 6), (12, y), (18, y + 6), (24, y)]) }
        },
        .dashes: tile(20, 1.5) { p in
            p.lines([(2, 5), (10, 5)]); p.lines([(15, 11), (15, 19)])
        },
        .scales: tile(24, 1.2) { p in
            for (x, y) in [(0.0, 0.0), (-12, 12), (12, 12)] {
                p.move(to: CGPoint(x: x, y: y))
                p.addArc(center: CGPoint(x: x + 12, y: y), radius: 12, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
            }
        },
        .dots: tile(22, 1.7) { p in
            for (x, y) in [(5.5, 5.5), (16.5, 16.5)] { p.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)) }
        },
        .mail: tile(120, 1.5) { p in
            p.place(30, 28, -12) { p in // Enveloppe
                p.addRoundedRect(in: CGRect(x: -17, y: -11.5, width: 34, height: 23), cornerSize: CGSize(width: 4, height: 4))
                p.lines([(-15.5, -9.5), (0, 3), (15.5, -9.5)])
            }
            p.place(90, 30, 6) { p in // Avion en papier
                p.lines([(-16, 1), (16, -13), (5, 14), (-2.5, 5), (-16, 1)]); p.lines([(-2.5, 5), (16, -13)])
            }
            p.place(92, 90, -8) { p in // Timbre
                p.addRoundedRect(in: CGRect(x: -12, y: -15, width: 24, height: 30), cornerSize: CGSize(width: 3, height: 3))
                p.addRoundedRect(in: CGRect(x: -8, y: -11, width: 16, height: 22), cornerSize: CGSize(width: 1.5, height: 1.5))
                p.addEllipse(in: CGRect(x: -3.5, y: -5.5, width: 7, height: 7)); p.lines([(-4.5, 6), (4.5, 6)])
            }
            p.place(28, 90, 8) { p in // Cachet de la poste
                p.addEllipse(in: CGRect(x: -17, y: -11, width: 22, height: 22)); p.addEllipse(in: CGRect(x: -12, y: -6, width: 12, height: 12))
                for y in [-6.0, 0, 6] {
                    p.move(to: CGPoint(x: 8, y: y))
                    p.addQuadCurve(to: CGPoint(x: 14, y: y), control: CGPoint(x: 11, y: y - 3.5)); p.addQuadCurve(to: CGPoint(x: 20, y: y), control: CGPoint(x: 17, y: y + 3.5))
                }
            }
            for (x, y) in [(60.0, 8.0), (60, 62), (4, 60), (116, 60)] { p.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)) }
        },
        .leaves: tile(76, 1.4) { p in
            for (x, y, angle) in [(20.0, 20.0, 35.0), (57, 57, -145), (57, 18, -40), (19, 58, 140)] {
                p.place(x, y, angle) { p in
                    p.move(to: CGPoint(x: 0, y: -14))
                    p.addQuadCurve(to: CGPoint(x: 0, y: 9), control: CGPoint(x: 12, y: -4)); p.addQuadCurve(to: CGPoint(x: 0, y: -14), control: CGPoint(x: -12, y: -4))
                    p.lines([(0, -7), (0, 15)])
                }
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
    /// Un dessin tracé autour de zéro, posé et tourné à sa place sur le carreau.
    mutating func place(_ x: Double, _ y: Double, _ angle: Double, _ draw: (inout Path) -> Void) {
        var part = Path()
        draw(&part)
        addPath(part, transform: CGAffineTransform(translationX: x, y: y).rotated(by: angle * .pi / 180))
    }
}

struct Lining: View {
    var motif: Motif
    var color = Theme.lining
    var body: some View {
        Linings.all[motif]?.resizable(resizingMode: .tile).foregroundStyle(color)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Les rabats d'une enveloppe affleurent dans le coin supérieur droit.
struct PaperFolds: View {
    var preview = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { area in
            let height = preview ? area.size.height : min(215, area.size.height * 0.28)
            ZStack {
                Polygon(points: [(0, 0.66), (0.56, 0.02), (1, 0.64), (1, 1), (0, 1)]).opacity(0.14)
                Polygon(points: [(0, 0.66), (0.56, 0.02), (0.33, 0.71)]).opacity(0.32)
                Polygon(points: [(0.33, 0.71), (0.56, 0.02), (0.7, 0.17)]).opacity(0.21)
                Polygon(points: [(0.33, 0.71), (1, -0.3), (1, 0.36), (0.57, 0.98)]).opacity(0.52)
                Polygon(points: [(0.33, 0.71), (1, -0.3), (0.82, 0.33)]).opacity(0.22)
                Polygon(points: [(0.59, 0.56), (1, 0.03), (1, 1), (0.36, 1)]).opacity(0.44)
                Polygon(points: [(0.59, 0.56), (1, 0.03), (1, 0.38)]).opacity(0.28)
                Polygon(points: [(0.57, 0.98), (1, 0.38), (1, 1)]).opacity(0.32)
            }
            .foregroundStyle(Color(red: 119/255, green: 140/255, blue: 169/255))
            .frame(width: area.size.width * (preview ? 1 : 0.72), height: height)
            .mask(LinearGradient(colors: [.white, .white.opacity(0.63), .clear], startPoint: .init(x: 0.5, y: 0.23), endPoint: .init(x: 0.5, y: 0.94)))
            .mask(LinearGradient(colors: [.clear, .white], startPoint: .leading, endPoint: .init(x: 0.62, y: 0.5)))
            .opacity(preview ? 0.9 : scheme == .dark ? 0.36 : 0.24)
            .offset(y: preview ? 0 : -height * 0.23)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Une forme donnée par ses coins, en proportion du cadre.
struct Polygon: Shape {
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
            ZStack { Theme.primary.opacity(0.16); Lining(motif: .of(seed), color: Theme.primary.opacity(0.45)) }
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

/// Seul l’indicateur attend. Les données disponibles s’affichent dès la première image.
struct ReadingProgress: View {
    var delay: Duration = .milliseconds(260)
    @State private var visible = false

    var body: some View {
        ProgressView().controlSize(.small)
            .opacity(visible ? 1 : 0).accessibilityHidden(!visible)
            .task {
                do { try await Task.sleep(for: delay) } catch { return }
                if !Task.isCancelled { visible = true }
            }
            .onDisappear { visible = false }
    }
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
