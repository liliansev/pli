import SwiftUI
import UIKit

private struct Fills: LayoutValueKey { static let defaultValue = false }
private struct Trailing: LayoutValueKey { static let defaultValue = false }
extension View {
    /// Prend toute la largeur de la bulle, sans la forcer à s'élargir.
    func fillsBubble() -> some View { layoutValue(key: Fills.self, value: true) }
    func trailingInBubble() -> some View { layoutValue(key: Trailing.self, value: true) }
}

/// Empile le contenu d'une bulle, aussi étroite que son texte le permet.
struct BubbleLayout: Layout {
    var most: CGFloat
    private func width(_ proposal: ProposedViewSize, _ views: Subviews) -> CGFloat {
        let most = min(proposal.width ?? most, most)
        return min(most, views.map { $0.sizeThatFits($0[Fills.self] ? .init(width: 0, height: nil) : .init(width: most, height: nil)).width }.max() ?? 0).rounded(.up)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = width(proposal, subviews)
        return CGSize(width: width, height: subviews.reduce(0) { $0 + $1.sizeThatFits(.init(width: width, height: nil)).height })
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for view in subviews {
            let inside = ProposedViewSize(width: bounds.width, height: nil)
            let size = view.sizeThatFits(inside)
            view.place(at: CGPoint(x: view[Trailing.self] ? bounds.maxX - size.width : bounds.minX, y: y), proposal: inside)
            y += size.height
        }
    }
}

struct BubbleShape: Shape {
    var fromMe: Bool
    var tail: Bool
    static let radius: CGFloat = 18
    /// La dernière bulle d'une suite a sa pointe, du côté de qui parle.
    func path(in rect: CGRect) -> Path {
        let body = RoundedRectangle(cornerRadius: Self.radius, style: .continuous).path(in: rect)
        guard tail, rect.height > 30 else { return body }
        let (edge, side): (CGFloat, CGFloat) = fromMe ? (rect.maxX, 1) : (rect.minX, -1)
        let point = Path { path in
            path.move(to: CGPoint(x: edge, y: rect.maxY - 17))
            path.addQuadCurve(to: CGPoint(x: edge + side * 6, y: rect.maxY), control: CGPoint(x: edge, y: rect.maxY - 4))
            path.addQuadCurve(to: CGPoint(x: edge - side * 12, y: rect.maxY - 3), control: CGPoint(x: edge - side * 4, y: rect.maxY + 1))
            path.closeSubpath()
        }
        return body.union(point)
    }
}

/// Ce que l'heure prend au bout d'une ligne, avec ce qui l'accompagne. Calculé, pour que la bulle ait sa taille du premier coup.
enum StampSize {
    @MainActor private static var known: [String: CGFloat] = [:]
    @MainActor static func width(_ time: String, checked: Bool, starred: Bool = false) -> CGFloat {
        let size = UIFontMetrics(forTextStyle: .caption1).scaledValue(for: 12), key = "\(time.count)/\(size)"
        let text = known[key] ?? (String(repeating: "0", count: max(0, time.count - 1)) + ":" as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size)]).width
        known[key] = text
        return (text + (checked ? 17 : 0) + (starred ? 18 : 0) + 12).rounded(.up)
    }
}
