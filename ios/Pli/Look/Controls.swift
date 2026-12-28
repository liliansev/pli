import PliKit
import SwiftUI

/// Les boutons de Pli. `call` : celui qu'on attend, un seul par écran. `strong` : la couleur du thème. `quiet` : les autres. `glass` : ceux qui flottent au-dessus du contenu.
struct PliButton: ButtonStyle {
    enum Kind { case call, strong, quiet, danger, glass, glassDanger }
    var kind = Kind.quiet
    var isWide = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let ink: Color = switch kind { case .call: Theme.onSignal; case .strong: Theme.onPrimary; case .quiet, .glass: Theme.foreground; case .danger, .glassDanger: Theme.destructive }
        let paper: Color = switch kind { case .call: Theme.signal; case .strong: Theme.primary; case .quiet, .danger: Theme.accent; case .glass, .glassDanger: .clear }
        configuration.label.font(.pli(16, 650)).lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 18).frame(maxWidth: isWide ? .infinity : nil, minHeight: 50)
            .foregroundStyle(ink).background(paper, in: .capsule).contentShape(.capsule)
            .glassEffect(kind == .glass || kind == .glassDanger ? .regular.interactive() : .identity, in: .capsule)
            .opacity(enabled ? 1 : Theme.off).scaleEffect(configuration.isPressed ? 0.97 : 1).brightness(configuration.isPressed ? -0.04 : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
extension ButtonStyle where Self == PliButton {
    static func pli(_ kind: PliButton.Kind = .quiet, wide: Bool = false) -> PliButton { PliButton(kind: kind, isWide: wide) }
}

/// Un mot qui se touche, avec sa zone de 44 points.
struct WordButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(minHeight: 44).contentShape(.rect).opacity(configuration.isPressed ? 0.5 : 1)
    }
}
extension ButtonStyle where Self == WordButton { static var word: WordButton { WordButton() } }

/// Une ligne qu'on touche : son fond répond sous le doigt.
struct RowButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).background(configuration.isPressed ? Theme.fill : .clear)
    }
}
extension ButtonStyle where Self == RowButton { static var row: RowButton { RowButton() } }

/// Combien d'e-mails attendent d'être lus. Au-delà de 99, le nombre exact n'apprend plus rien.
struct UnreadBadge: View {
    var count: Int
    var body: some View {
        Text(count > 99 ? "99+" : String(count)).font(.pli(13, 700)).monospacedDigit().foregroundStyle(Theme.onSignal).padding(.horizontal, 7).frame(minWidth: 22, minHeight: 22)
            .background(Theme.signal, in: .capsule).overlay { Capsule().strokeBorder(Theme.signalEdge) }.fixedSize().accessibilityLabel(plural(count, "non lu", "non lus"))
    }
}

/// Rien à montrer : une phrase, et de quoi continuer s'il y a lieu.
struct EmptyState: View {
    var title: String
    var text = ""
    /// Rien à faire ici, et c'est une bonne nouvelle.
    var isDone = false
    var action: String?
    var run: () -> Void = {}
    var body: some View {
        VStack(spacing: 8) {
            if isDone { Envelope(width: 96).padding(.bottom, 18) }
            Text(title).font(.pli(20, 700)).multilineTextAlignment(.center)
            if !text.isEmpty { Text(text).font(.pli(16)).foregroundStyle(Theme.muted).multilineTextAlignment(.center) }
            if let action { Button(action, action: run).buttonStyle(.pli()).padding(.top, 12) }
        }.padding(.horizontal, 36).frame(maxWidth: .infinity)
    }
}

/// Ce qui vient de se passer, et de quoi revenir en arrière.
struct NoticeBar: View {
    var box: Mailbox
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var pull: CGFloat = 0

    var body: some View {
        ZStack {
            if let notice = box.notice {
                HStack(spacing: 14) {
                    if notice.isError { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white.opacity(0.85)).accessibilityLabel("Erreur") }
                    Text(notice.text).font(.pli(15, 500)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    if let action = notice.action { Button(action) { box.runNoticeAction() }.buttonStyle(.word).font(.pli(15, 700)).foregroundStyle(Theme.signal).fixedSize() }
                }
                .foregroundStyle(.white).padding(.leading, 18).padding(.trailing, 18).padding(.vertical, notice.action == nil ? 14 : 3)
                .background(Theme.deep, in: .rect(cornerRadius: 24, style: .continuous)).shadow(color: .black.opacity(0.22), radius: 12, y: 4)
                .offset(y: pull).opacity(1 - pull / 90)
                // Lu, il s’écarte du doigt. Prioritaire : le bouton suit le doigt, et « Annuler » partirait en le relâchant.
                .highPriorityGesture(DragGesture(minimumDistance: 8).onChanged { pull = max(0, $0.translation.height) }.onEnded { move in
                    guard move.translation.height > 24 || move.predictedEndTranslation.height > 70 else { return withAnimation(.snappy(duration: 0.2)) { pull = 0 } }
                    box.hideNotice()
                })
                .transition(still ? .opacity : .move(edge: .bottom).combined(with: .opacity)).id(notice.id)
                .onAppear {
                    pull = 0
                    AccessibilityNotification.Announcement(notice.text).post()
                }
            }
        }
        .padding(.horizontal, 16).animation(.snappy(duration: 0.22), value: box.notice?.id)
    }
}
