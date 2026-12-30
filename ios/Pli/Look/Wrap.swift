import SwiftUI

/// Range à la suite, puis à la ligne. Le dernier élément prend la place qui reste s'il est extensible.
struct Wrap: Layout {
    var spacing: CGFloat
    /// Entre deux lignes, quand ce qu'on range a déjà son air au-dessus et au-dessous.
    var lines: CGFloat?
    var stretches = true
    private func rows(_ width: CGFloat, _ views: Subviews) -> (frames: [CGRect], height: CGFloat) {
        var (x, y, tallest): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        var frames: [CGRect] = []
        for (i, view) in views.enumerated() {
            let isLast = stretches && i == views.count - 1
            var size = view.sizeThatFits(isLast ? .zero : .init(width: width, height: nil))
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { (x, y, tallest) = (0, y + tallest + (lines ?? spacing), 0) }
            if isLast { size.width = width - x }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            tallest = max(tallest, size.height)
        }
        return (frames, y + tallest)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 300, height: 0)).width
        return CGSize(width: width, height: rows(width, subviews).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, rows(bounds.width, subviews).frames) { view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size)) }
    }
}
