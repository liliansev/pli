import PliKit
import SwiftUI

/// Message en partance : on peut encore l'arrêter, ou le relancer s'il n'est pas passé.
struct PendingBubble: View {
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    var pending: Pending
    var room: CGFloat
    /// Ce que la discussion montre d'un coup.
    var space: CGFloat
    /// La bulle va changer de hauteur ; vrai quand elle se replie.
    var hold: (Bool) -> Void
    var recall: () -> Void
    @Environment(\.dynamicTypeSize) private var size
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            let text = pending.input.text, speaks = !text.isEmpty || pending.files.isEmpty
            if speaks {
                let most = Bubble.share(room), segments = Reader.written(text)
                // Déjà à la taille qu'il aura une fois parti.
                let crop = Crop.roomy(space - min(LeavingCard<EmptyView>.height(pending.files, most), 230) - 40)
                let isCut = crop.isExceeded(by: segments.map(\.text).joined(), "\(pending.id)", width: most - 24)
                BubbleLayout(most: most) {
                    if !text.isEmpty {
                        BubbleText(id: "\(pending.id)", segments: segments, ink: Theme.onMine, link: Theme.onMine, tail: isCut ? 0 : StampSize.width(Dates.timeOf(pending.createdAt), checked: true)).frame(height: isCut && !isOpen ? crop.kept : nil, alignment: .top).clipped()
                            .overlay(alignment: .bottom) { if isCut, !isOpen { Veil(color: Theme.mine).environment(\.colorScheme, scheme).allowsHitTesting(false) } }
                            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, isCut ? 0 : 8)
                    }
                    if isCut {
                        HStack { Button(isOpen ? "Voir moins" : "Voir plus") { hold(isOpen); isOpen.toggle() }.buttonStyle(.word).font(.pli(14, 650)); Spacer(minLength: 14); stamp }.padding(.horizontal, 12).fillsBubble()
                    } else if text.isEmpty { stamp.padding(.horizontal, 12).padding(.top, 3).padding(.bottom, 9).trailingInBubble() }
                }
                .fixedSize(horizontal: false, vertical: true).overlay(alignment: .bottomTrailing) { if !isCut, !text.isEmpty { stamp.fixedSize().padding(.trailing, 12).padding(.bottom, 6) } }.foregroundStyle(Theme.onMine).onPaper()
                .background { BubbleShape(fromMe: true, tail: pending.files.isEmpty).fill(Theme.mine).bubbleShadow() }
            }
            if !pending.files.isEmpty { LeavingCard(files: pending.files, most: Bubble.share(room)) { if !speaks { stamp.padding(.horizontal, 9).padding(.vertical, 2) } } }
            Group {
                // Écrit dans sa feuille, rien d'autre ne dit qu'il est suivi.
                if !isFailed, let day = FollowButton.day(pending.follow, now: box.clock()) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { bell(day); state }
                        VStack(alignment: .leading, spacing: 0) { bell(day).padding(.top, 10); state }
                    }
                } else { state }
            }.buttonStyle(.word).font(.pli(14, 500)).padding(.horizontal, 12).background(Theme.bubble, in: .rect(cornerRadius: 22, style: .continuous)).bubbleShadow()
        }.frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var state: some View {
        // Une erreur en très grand texte ne laissait qu'une syllabe par ligne à côté de ses boutons.
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            switch pending.status {
            case .failed(let message):
                Text(message).foregroundStyle(Theme.destructive).padding(.vertical, 10)
                Button("Réessayer") { box.sendNow(pending.id) }.fontWeight(.bold)
                Button("Modifier", action: recall)
            case .offline:
                Text("Partira au retour du réseau").foregroundStyle(Theme.muted).padding(.vertical, 10)
                Button("Modifier", action: recall).fontWeight(.bold)
            case .waiting: Button("Annuler l’envoi", systemImage: "arrow.uturn.backward", action: recall).fontWeight(.bold)
            case .sending: Text("Envoi…").foregroundStyle(Theme.muted).frame(minHeight: 44)
            }
        }
    }
    private func bell(_ day: Date) -> some View {
        HStack(spacing: 5) { Image(systemName: "bell.fill"); Text(Dates.dueDay(day, now: box.clock())).fontWeight(.semibold) }.foregroundStyle(Theme.primary).fixedSize()
            .accessibilityElement(children: .ignore).accessibilityLabel("Suivi : il revient \(Dates.moment(day, now: box.clock())) si personne ne répond")
    }
    private var stamp: some View {
        HStack(spacing: 5) {
            Text(Dates.timeOf(pending.createdAt)).font(.pli(12)).monospacedDigit()
            Image(systemName: isFailed ? "exclamationmark.triangle" : "clock").font(.system(size: 11)).accessibilityLabel(pending.isDoubtful ? "Peut-être pas parti" : isFailed ? "Pas parti" : "Pas encore parti")
        }.foregroundStyle(pending.input.text.isEmpty && !pending.files.isEmpty ? (pending.files.allSatisfy(\.isPicture) ? .white : Theme.muted) : Theme.mineMuted)
    }
    private var isFailed: Bool { pending.failure != nil }
}
