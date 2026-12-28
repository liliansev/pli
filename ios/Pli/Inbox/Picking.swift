import PliKit
import SwiftUI

/// Ce qu'on fait de plusieurs discussions à la fois, sous le pouce. La barre prend la place des onglets.
struct PickBar: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var picked: [String: Conversation]
    private var chosen: [Conversation] { box.shown.compactMap { picked[$0.key] } }

    var body: some View {
        let chosen = chosen, waits = chosen.contains { $0.unread > 0 }
        HStack(spacing: 0) {
            if box.isElsewhere {
                action(box.view == "SPAM" ? "Pas un spam" : "Restaurer", "arrow.uturn.backward") { let threads = chosen.flatMap(box.scope); box.view == "SPAM" ? box.notSpam(threads) : box.untrash(threads) }
            } else {
                if chosen.isEmpty || chosen.contains(where: \.inInbox) { action("Archiver", "archivebox") { box.dismiss(chosen, .archive) } }
                action(waits || chosen.isEmpty ? "Lu" : "Non lu", waits || chosen.isEmpty ? "envelope.open" : "envelope.badge") { box.toggleRead(chosen) }
                action("Libellé", "tag", ends: false) { app.panel = .labels(chosen) }
                action("Corbeille", "trash", isDanger: true) { box.dismiss(chosen, .trash) }
            }
        }.disabled(chosen.isEmpty).opacity(chosen.isEmpty ? Theme.off : 1).padding(.horizontal, 6).glassEffect(.regular.tint(Theme.background.opacity(0.6)), in: .capsule).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6).frame(maxWidth: 560)
    }
    private func action(_ title: String, _ symbol: String, isDanger: Bool = false, ends: Bool = true, _ run: @escaping () -> Void) -> some View {
        Button { run(); if ends { app.picked = nil } } label: {
            VStack(spacing: 5) { Image(systemName: symbol).font(.system(size: 19, weight: .medium)).frame(height: 23); Text(title).font(.pli(14, 650)).lineLimit(1).minimumScaleFactor(0.7) }
                .frame(maxWidth: .infinity, minHeight: 62).foregroundStyle(isDanger ? Theme.destructive : Theme.foreground).contentShape(.rect)
        }.buttonStyle(.press).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Le rond coché, à la place de l'avatar.
struct PickMark: View {
    var isOn: Bool
    var size: CGFloat = 52
    var body: some View {
        Circle().fill(isOn ? Theme.primary : .clear).overlay { if isOn { Image(systemName: "checkmark").font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(Theme.onPrimary) } else { Circle().strokeBorder(Theme.muted.opacity(0.6), lineWidth: 2) } }
            .frame(width: size * 0.62, height: size * 0.62).frame(width: size, height: size).accessibilityHidden(true)
    }
}
