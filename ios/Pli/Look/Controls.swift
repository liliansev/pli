import PliKit
import SwiftUI

/// Les lectures sur l’iPhone finissent souvent avant que l’écran soit en place.
/// L’indicateur garde sa place, mais n’apparaît que si la lecture se prolonge.
struct ReadingProgress: View {
    var delay: Duration = .milliseconds(260)
    var label: String?
    @State private var visible = false

    var body: some View {
        Group {
            if let label { ProgressView(label).font(.pli(14)).foregroundStyle(Theme.muted) }
            else { ProgressView() }
        }
        .opacity(visible ? 1 : 0).accessibilityHidden(!visible)
        .task {
            do { try await Task.sleep(for: delay) } catch { return }
            withMotion(.easeOut(duration: 0.12)) { visible = true }
        }
        .onDisappear { visible = false }
    }
}

/// Les boutons de Pli. `call` : celui qu'on attend, un seul par écran. `strong` : la couleur du thème. `quiet` : les autres, posés sur le fond des pages. `soft` : les mêmes, sur une feuille blanche. `glass` : ceux qui flottent au-dessus du contenu, `chat` : au-dessus d'une discussion, et `chatDanger` pour ce qui ne se rattrape pas.
struct PliButton: ButtonStyle {
    enum Kind { case call, strong, quiet, soft, glass, chat, chatDanger }
    var kind = Kind.quiet
    var isWide = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.dynamicTypeSize) private var size

    func makeBody(configuration: Configuration) -> some View {
        let ink: Color = switch kind { case .call: Theme.onSignal; case .strong: Theme.onPrimary; case .quiet, .soft, .glass, .chat: Theme.foreground; case .chatDanger: Theme.destructive }
        let paper: Color = switch kind { case .call: Theme.signal; case .strong: Theme.primary; case .quiet: Theme.raised; case .soft: Theme.accent; case .glass, .chat, .chatDanger: .clear }
        let glass: Glass = switch kind { case .glass: .regular.interactive(); case .chat, .chatDanger: .overChat.interactive(); default: .identity }
        // En très grand texte, un bouton passe à la ligne plutôt que de couper ses mots.
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        configuration.label.font(.pli(15, 650)).lineLimit(size.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.8).multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, size.isAccessibilitySize ? 8 : 0).frame(maxWidth: isWide ? .infinity : nil, minHeight: 44)
            .foregroundStyle(ink).background(paper, in: shape).contentShape(shape)
            .glassEffect(glass, in: shape)
            .opacity(enabled ? 1 : Theme.off).scaleEffect(configuration.isPressed ? 0.97 : 1).brightness(configuration.isPressed ? -0.04 : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
extension ButtonStyle where Self == PliButton {
    static func pli(_ kind: PliButton.Kind = .quiet, wide: Bool = false) -> PliButton { PliButton(kind: kind, isWide: wide) }
}

/// Répond sous le doigt, sans rien changer d'autre.
struct PressButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1).opacity(configuration.isPressed ? 0.7 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
extension ButtonStyle where Self == PressButton { static var press: PressButton { PressButton() } }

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

extension View {
    /// Ce qui défile s'éteint avant l'heure et le titre : flouté seulement, il se lisait encore derrière eux.
    /// - Parameter full: jusqu'où il reste plein, avant de s'effacer.
    func fadesUnderTop(_ paper: Color, full: CGFloat = 0.5) -> some View {
        overlay {
            GeometryReader { room in
                let height = room.safeAreaInsets.top
                LinearGradient(stops: [.init(color: paper.opacity(0.88), location: 0), .init(color: paper.opacity(0.88), location: full), .init(color: paper.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: height).offset(y: -height)
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    /// Toute la ligne ouvre un menu, et reste en place : le système cache ce qui porte un menu tant qu'il est ouvert, il se pose donc derrière elle.
    /// - Parameter inset: à donner quand la ligne touche les bords de l'écran. Sur toute la largeur, le système cacherait la feuille entière.
    func opensMenu<Items: View>(_ title: String, value: String = "", inset: CGFloat = 0, @ViewBuilder items: () -> Items) -> some View {
        allowsHitTesting(false).accessibilityHidden(true)
            .background { Menu(content: items) { Color.clear.contentShape(.rect) }.menuOrder(.fixed).buttonStyle(.row).accessibilityLabel(title).accessibilityValue(value).clipShape(.rect(cornerRadius: inset > 0 ? 12 : 0, style: .continuous)).padding(.horizontal, inset) }
    }
}

/// Le haut d'une ligne : un nom, et quand. En très grand texte ils se posent l'un sous l'autre : la date ne mange plus le nom.
struct RowHead<Name: View, Detail: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    var lines = 1
    @ViewBuilder var name: Name
    @ViewBuilder var detail: Detail
    var body: some View {
        if size.isAccessibilitySize { VStack(alignment: .leading, spacing: 1) { name.lineLimit(lines + 1); detail.lineLimit(1) }.multilineTextAlignment(.leading) }
        else { HStack(alignment: .firstTextBaseline, spacing: 8) { name.lineLimit(lines); Spacer(minLength: 4); detail.lineLimit(1).layoutPriority(1) } }
    }
}

/// Un écran qui tient en entier, et qui défile seulement quand le texte est trop grand pour lui.
struct Roomy<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        GeometryReader { space in ScrollView { content.frame(maxWidth: .infinity, minHeight: space.size.height) }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden) }
    }
}

/// La hauteur de son contenu, sans dépasser la place qu'on lui laisse : au-delà, il défile.
struct Capped<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { Fit { ViewThatFits(in: .vertical) { content; ScrollView { content } } } }
    private struct Fit: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let ideal = subviews[0].sizeThatFits(.init(width: proposal.width, height: nil))
            return CGSize(width: ideal.width, height: min(ideal.height, proposal.height ?? ideal.height))
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews[0].place(at: bounds.origin, proposal: .init(bounds.size)) }
    }
}

/// Combien d'e-mails attendent d'être lus. Au-delà de 99, le nombre exact n'apprend plus rien.
struct UnreadBadge: View {
    var count: Int
    @ScaledMetric(relativeTo: .caption) private var side: CGFloat = 18
    var body: some View {
        Text(count > 99 ? "99+" : String(count)).font(.pli(11, 700)).monospacedDigit().foregroundStyle(Theme.onSignal).padding(.horizontal, 5.5).frame(minWidth: side, minHeight: side)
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
    /// Sur une feuille blanche, et non sur le fond des pages.
    var isOnSheet = false
    var run: () -> Void = {}
    var body: some View {
        VStack(spacing: 6) {
            if isDone { Envelope(width: 80).padding(.bottom, 18) }
            Text(title).font(.pli(17, 700)).multilineTextAlignment(.center)
            if !text.isEmpty { Text(text).font(.pli(14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center) }
            if let action { Button(action, action: run).buttonStyle(.pli(isOnSheet ? .soft : .quiet)).padding(.top, 12) }
        }.padding(.horizontal, 36).frame(maxWidth: .infinity)
    }
}

/// Ce qui vient de se passer, et de quoi revenir en arrière.
struct NoticeBar: View {
    var box: Mailbox
    /// Un avis qu'on montre ailleurs.
    var hides: Notice.ID?
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var size
    @State private var pull: CGFloat = 0

    var body: some View {
        ZStack {
            if let notice = box.notice, notice.id != hides {
                // En très grand texte, le bouton passe dessous : à côté, il ne laissait aux mots qu'une lettre par ligne.
                let isBig = size.isAccessibilitySize, layout = isBig ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 14))
                layout {
                    if notice.isError { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white.opacity(0.85)).accessibilityLabel("Erreur") }
                    Text(notice.text).font(.pli(14, 500)).lineLimit(isBig ? 6 : 3).fixedSize(horizontal: false, vertical: true)
                    if let action = notice.action { Button(action) { box.runNoticeAction() }.buttonStyle(.word).font(.pli(14, 700)).foregroundStyle(Theme.signal).fixedSize() }
                }
                .foregroundStyle(.white).padding(.leading, 18).padding(.trailing, 18).padding(.top, notice.action == nil || isBig ? 14 : 3).padding(.bottom, notice.action == nil ? 14 : 3)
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
                    AccessibilityNotification.Announcement(notice.text + (notice.action.map { ". Bouton « \($0) » en bas de l’écran." } ?? "")).post()
                }
            }
        }
        .padding(.horizontal, 16).dynamicTypeSize(...DynamicTypeSize.accessibility3).animation(.snappy(duration: 0.22), value: box.notice?.id)
    }
}
