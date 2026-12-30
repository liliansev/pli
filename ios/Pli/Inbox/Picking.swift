import PliKit
import SwiftUI

/// Ce qu'on fait de plusieurs lignes à la fois, sous le pouce. La barre prend la place des onglets.
struct PickBar: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    /// À partir de là, un geste de trop se demande avant.
    private static let many = 50

    var body: some View {
        if let drafts = app.pickedDrafts { bar(isEmpty: drafts.isEmpty) { action("Supprimer", "trash", isDanger: true, ends: false) { delete(drafts) } } }
        else { let picked = app.picked ?? [:]; discussions(box.shown.compactMap { picked[$0.key] }) }
    }
    private func discussions(_ chosen: [Conversation]) -> some View {
        let waits = chosen.isEmpty || chosen.contains { $0.unread > 0 }
        return bar(isEmpty: chosen.isEmpty) {
            if box.isElsewhere {
                action(box.rescueTitle, "arrow.uturn.backward") { box.rescue(chosen.flatMap(box.scope)) }
            } else {
                if chosen.isEmpty || chosen.contains(where: \.inInbox) { action("Archiver", "archivebox", ends: false) { archive(chosen) } }
                action(waits ? "Lu" : "Non lu", waits ? "envelope.open" : "envelope.badge") { box.mark(chosen, read: waits) }
                action("Libellé", "tag", ends: false) { app.panel = .labels(chosen) }
                action("Corbeille", "trash", isDanger: true, ends: false) { trash(chosen) }
            }
        }
    }
    private func bar(isEmpty: Bool, @ViewBuilder _ actions: () -> some View) -> some View {
        // Tant que la suite se coche, on ne sait pas encore ce qui partirait.
        let isOff = isEmpty || app.reach == .reading
        return HStack(spacing: 0, content: actions).disabled(isOff).opacity(isOff ? Theme.off : 1).padding(.horizontal, 6).glassEffect(.regular.tint(Theme.background.opacity(0.6)), in: .capsule).padding(.horizontal, 16).frame(maxWidth: 560)
    }
    private func archive(_ chosen: [Conversation]) {
        let run = { @MainActor in box.dismiss(chosen, .archive); app.stopPicking() }
        guard chosen.count >= Self.many else { return run() }
        app.ask("Archiver ces \(chosen.count) discussions ?", "Elles quittent Inbox et se retrouvent dans Archives. Tu pourras annuler juste après.", "Archiver", destructive: false, run)
    }
    private func trash(_ chosen: [Conversation]) {
        let run = { @MainActor in box.dismiss(chosen, .trash); app.stopPicking() }
        guard chosen.count >= Self.many else { return run() }
        app.ask("Mettre ces \(chosen.count) discussions à la corbeille ?", app.session.isPresentation ? "Tu pourras annuler juste après." : "Gmail les efface au bout de 30 jours. Tu pourras annuler juste après.", "Mettre à la corbeille", run)
    }
    /// Gmail n'a pas de corbeille pour les brouillons : à partir de deux, on demande.
    private func delete(_ drafts: Set<String>) {
        let run = { @MainActor in box.deleteDrafts(drafts); app.stopPicking() }
        guard drafts.count > 1 else { return run() }
        app.ask("Supprimer ces \(drafts.count) brouillons ?", app.session.isPresentation ? "Tu auras 8 secondes pour annuler." : "Gmail les efface pour de bon, sans passer par la corbeille. Tu auras 8 secondes pour annuler.", "Supprimer", run)
    }
    private func action(_ title: String, _ symbol: String, isDanger: Bool = false, ends: Bool = true, _ run: @escaping () -> Void) -> some View {
        Button { run(); if ends { app.stopPicking() } } label: {
            VStack(spacing: 3) { Image(systemName: symbol).font(.system(size: 17, weight: .medium)).frame(height: 20); Text(title).font(.pli(12, 600)).lineLimit(1).minimumScaleFactor(0.7) }
                .frame(maxWidth: .infinity, minHeight: 52).foregroundStyle(isDanger ? Theme.destructive : Theme.foreground).contentShape(.rect)
        }.buttonStyle(.press).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Tout ce qu'on voit est coché, et la liste continue : le reste se prend d'un geste, comme dans Gmail.
struct ReachBar: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox

    var body: some View {
        switch app.reach {
        case nil: if app.canReach { Button { app.reachAll() } label: { words(offer).foregroundStyle(Theme.foreground).padding(.horizontal, 20).modifier(Pill()) }.buttonStyle(.press) }
        case .reading: said("Lecture de la suite…", isBusy: true, "Arrêter") { app.stopReaching() }
        case .failed: said("La suite ne vient pas", "Réessayer") { app.reachAll() }
        case .whole: EmptyView()
        }
    }
    private var offer: String {
        if app.pickedDrafts != nil { return "Sélectionner les \(box.draftCount) brouillons" }
        return !box.criteria.isEmpty && box.saved == nil ? "Sélectionner tous les résultats" : "Tout sélectionner dans \(box.title)"
    }
    private func words(_ text: String) -> some View { Text(text).font(.pli(14, 650)).lineLimit(2).multilineTextAlignment(.center) }
    private func said(_ text: String, isBusy: Bool = false, _ action: String, _ run: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            if isBusy { ProgressView().controlSize(.small) }
            words(text).foregroundStyle(Theme.muted)
            Button(action, action: run).buttonStyle(.word).font(.pli(14, 700)).fixedSize()
        }.padding(.leading, 18).padding(.trailing, 8).modifier(Pill())
    }
    /// La même hauteur dans les trois cas : la barre d'actions ne bouge pas.
    private struct Pill: ViewModifier {
        func body(content: Content) -> some View { content.frame(minHeight: 44).glassEffect(.regular.tint(Theme.background.opacity(0.6)).interactive(), in: .capsule).contentShape(.capsule).padding(.horizontal, 16).dynamicTypeSize(...DynamicTypeSize.accessibility1) }
    }
}

/// Le rond coché, à la place de l'avatar.
struct PickMark: View {
    var isOn: Bool
    var size: CGFloat = 42
    var body: some View {
        Circle().fill(isOn ? Theme.primary : .clear).overlay { if isOn { Image(systemName: "checkmark").font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(Theme.onPrimary) } else { Circle().strokeBorder(Theme.muted.opacity(0.8), lineWidth: 2) } }
            .frame(width: size * 0.62, height: size * 0.62).frame(width: size, height: size).accessibilityHidden(true)
    }
}

extension View {
    /// Une ligne qui se coche : teintée une fois choisie. Toucher son avatar commence une sélection, la suite se coche d'un doigt.
    func pickable(_ isPicked: Bool?, isOn: Bool = true, _ pick: @escaping () -> Void) -> some View {
        background { if isPicked == true { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.selection.opacity(0.6)).padding(.horizontal, 6).padding(.vertical, 1.5) } }
            .overlay(alignment: .topLeading) { Button(action: pick) { Color.clear.frame(width: 62, height: 68).contentShape(.rect) }.buttonStyle(.plain).accessibilityHidden(true).allowsHitTesting(isOn) }
            .accessibilityActions { if isOn { Button("Sélectionner", action: pick) } }.accessibilityAddTraits(isPicked == true ? .isSelected : [])
    }
}
