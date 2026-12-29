import PliKit
import SwiftUI

/// Un brouillon ouvert à droite de sa liste, là où s'ouvrent les discussions.
struct DraftPane: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var open: OpenDraft
    /// « Écrire » demandé avant que le texte soit prêt : le clavier attend le texte.
    @State private var asked = false

    var body: some View {
        VStack(spacing: 0) {
            Theme.border.frame(height: 1)
            Group {
                switch open.state {
                case .loading: ProgressView().controlSize(.small).accessibilityLabel("Lecture du brouillon")
                case .saving(let model):
                    ComposeForm(model: model, beside: .init(waits: true, delete: {}, leave: leave)).id(model.id)
                        .overlay { Color.clear.contentShape(.rect).onTapGesture { asked = true } }
                case .failed(let message): LoadError(message: message) { box.readOpenDraft() }
                case .elsewhere(let model):
                    EmptyState(title: "Ouvert dans sa fenêtre", text: "Referme-la pour le retrouver ici.", plain: true) {
                        Button("Afficher la fenêtre") { app.open(model.id) }.buttonStyle(.pli).padding(.top, 12)
                    }
                case .ready(let model): ComposeForm(model: model, beside: .init(writes: asked || app.isSingle, delete: { delete() }, leave: leave)).id(model.id)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .titleBand {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.pli(14, 700))
                if let detail { Text(detail).font(.pli(11.5)).foregroundStyle(Theme.muted) }
            }.lineLimit(1).padding(.leading, app.isSingle ? 128 : 20).padding(.trailing, 64).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
        }
        .afloat(!app.isSingle, on: box.ground, leading: 8, trailing: 8)
        .toolbar {
            if #available(macOS 26, *) { ToolbarSpacer(.flexible, placement: .primaryAction) }
            ToolbarItem(placement: .primaryAction) {
                Button("Ouvrir dans une fenêtre", systemImage: "macwindow") { Task { await app.resume(open.row) } }.tip("Ouvrir dans une fenêtre").disabled(app.isCovered || !isReady).toolCapsule(isAlone: true, isBare: !app.isSingle)
            }
        }
        .onChange(of: app.focusReply) {
            asked = true
            if case .elsewhere(let model) = open.state { app.open(model.id) }
        }
        // Rien ne borde plus le bas : le message bref redescend.
        .onDisappear { app.footing = 0 }
    }

    private var isReady: Bool { if case .ready = open.state { true } else { false } }
    private var title: String { open.model?.title ?? "Brouillon" }
    private var detail: String? {
        if case .ready(let model) = open.state, !model.isSaved { return "Modifié, s’enregistre tout seul" }
        if case .saving = open.state { return "Enregistrement…" }
        return open.row.isKept ? "Gardé sur ce Mac" : "Enregistré \(Dates.moment(open.row.message.date, now: box.now))"
    }
    private func delete() {
        box.delete([open.row])
        app.focusList += 1
    }
    private func leave() { if app.isSingle { box.close() } else { app.focusList += 1 } }
}

extension View {
    /// Ce qui se lit dans la bande du titre, à côté des boutons de la barre d'outils. `sheer` : les messages passent dessous et s'y effacent peu à peu. Sinon elle est pleine.
    func titleBand(sheer: Bool = false, @ViewBuilder _ content: @escaping () -> some View) -> some View {
        overlay(alignment: .top) {
            GeometryReader { area in
                let band = area.safeAreaInsets.top
                content().frame(width: area.size.width, height: band, alignment: .leading).background {
                    if sheer {
                        let color = Theme.chat
                        LinearGradient(stops: [.init(color: color, location: 0), .init(color: color.opacity(0.85), location: 0.55), .init(color: color.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                            .frame(height: band + 26).offset(y: 13).allowsHitTesting(false)
                    } else { Theme.background }
                }.offset(y: -band)
            }
        }
    }
}
