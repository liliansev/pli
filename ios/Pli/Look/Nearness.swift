import SwiftUI

extension View {
    /// Vrai en approchant de l'écran, faux une fois bien loin. Entre les deux, rien ne change : on ne charge pas pour décharger aussitôt.
    func onNearness(_ run: @escaping (Bool) -> Void) -> some View {
        onGeometryChange(for: Bool?.self) { area in
            let frame = area.frame(in: .scrollView), seen = area.bounds(of: .scrollView)?.height ?? 800
            let gap = max(-frame.maxY, frame.minY - seen)
            return gap < seen ? true : gap > seen * 3 ? false : nil
        } action: { if let near = $0 { run(near) } }
    }
}
