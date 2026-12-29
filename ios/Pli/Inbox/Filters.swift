import PliKit
import SwiftUI

/// Un choix dans un formulaire : une pastille qu'on prend ou qu'on lâche.
struct Choice: View {
    var title: String
    var isOn: Bool
    var label: MailLabel?
    var run: () -> Void
    var body: some View {
        Button(action: run) {
            HStack(spacing: 7) { if let label { LabelDot(label: label, size: 10) }; Text(title).font(.pli(15, 600)).lineLimit(1) }
                .foregroundStyle(isOn ? Theme.onPrimary : Theme.foreground).padding(.horizontal, 13).padding(.vertical, 4).frame(minHeight: 34).background(isOn ? Theme.primary : Theme.accent, in: .capsule).padding(.vertical, 5).contentShape(.rect)
        }.buttonStyle(.press).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Ce qui filtre la liste, à retirer d'un toucher.
struct FilterChips: View {
    var box: Mailbox
    var body: some View {
        let parts = box.saved == nil || box.isChanged ? box.criteria.parts(box.labels) : []
        if !parts.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(parts) { part in
                        Button { box.filter(part.without) } label: {
                            HStack(spacing: 7) { Text(part.short).font(.pli(14, 600)).lineLimit(1); Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.muted) }
                                .foregroundStyle(Theme.primary).padding(.horizontal, 12).frame(minHeight: 32).glassEffect(.regular.tint(Theme.primary.opacity(0.1)).interactive(), in: .capsule).frame(minHeight: 44).contentShape(.rect)
                        }.buttonStyle(.plain).accessibilityLabel("Retirer le filtre \(part.short)")
                    }
                    if box.isChanged { Button("Rétablir") { box.restoreView() }.buttonStyle(.word).font(.pli(14, 600)).foregroundStyle(Theme.primary).padding(.horizontal, 6) }
                }.padding(.bottom, 4)
            }.scrollIndicators(.hidden).contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }
}

extension Criteria.Part {
    /// Un libellé rangé dans un autre se dit par son nom, sans tout le chemin.
    var short: String { id.hasPrefix("label-") ? text.split(separator: "/").last.map(String.init) ?? text : text }
}

extension SavedView {
    /// L'icône dit ce que la vue cherche d'abord.
    var symbol: String {
        if let turn = criteria.turn { return turn == .answer ? "arrowshape.turn.up.left" : "hourglass" }
        if criteria.files { return "paperclip" }
        if criteria.starred { return "star" }
        if !criteria.who.isEmpty { return "person" }
        if !criteria.labels.isEmpty { return "tag" }
        if !criteria.words.isEmpty { return "text.magnifyingglass" }
        if criteria.unread { return "envelope.badge" }
        return criteria.period == nil ? "line.3.horizontal.decrease" : "calendar"
    }
}
