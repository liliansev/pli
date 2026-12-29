import SwiftUI

/// Une feuille en verre, à la hauteur de ce qu'elle porte : rien ne défile, rien ne manque, et la liste se voit derrière.
/// Pas de fond ici ni dans son contenu : c'est le verre du système qu'on voit.
struct GlassSheet<Content: View, Page: View, Foot: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    var title: String
    /// Une page longue, poussée dedans : la feuille monte pour elle, et redescend au retour.
    @Binding var showsPage: Bool
    @ViewBuilder var content: Content
    @ViewBuilder var page: Page
    /// Son bouton, toujours sous le pouce.
    @ViewBuilder var foot: Foot
    @State private var isPushed = false
    /// Un iPhone à bouton n'a pas de bande libre en bas : son dernier bouton toucherait le bord.
    @State private var hasRoom = true
    @State private var bar: CGFloat = 68
    @State private var tall: CGFloat = 420
    @State private var low: CGFloat = 0
    /// Où la feuille peut se poser, et où elle est.
    @State private var stops: Set<PresentationDetent> = [.height(490)]
    @State private var stop = PresentationDetent.height(490)
    @State private var isOut = false
    private var goal: PresentationDetent { showsPage ? size.isAccessibilitySize ? .large : .fraction(0.8) : .height(bar + tall + low) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) { content }.frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 2).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                    .navigationDestination(isPresented: $isPushed) { page.modifier(SheetPage()) }
            }
            .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { bar = $0 }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline).toolbar { CloseItem() }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) { VStack(spacing: 0) { foot }.frame(maxWidth: .infinity).padding(.bottom, hasRoom ? 0 : 14).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { low = $0 } }
        .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.bottom > 0 } action: { hasRoom = $0 }
        // Poussée dans le même instant, la page garderait la hauteur d'avant : sa liste s'arrêterait au milieu le temps de monter.
        .task(id: showsPage) { if showsPage { try? await Task.sleep(for: .milliseconds(80)) }; isPushed = showsPage }
        .onChange(of: isPushed) { if !isPushed { showsPage = false } }
        .scrollEdgeEffectStyle(.soft, for: .bottom).presentationDetents(stops, selection: $stop).presentationDragIndicator(.visible)
        .task(id: goal) { await move(to: goal) }.task { try? await Task.sleep(for: .seconds(0.5)); isOut = true }
    }
    /// Le système ne glisse que d'une hauteur permise à une autre : la nouvelle s'ajoute, la feuille y va, l'ancienne s'en va.
    private func move(to goal: PresentationDetent) async {
        guard isOut else { (stops, stop) = ([goal], goal); return }
        stops.insert(goal)
        try? await Task.sleep(for: .milliseconds(16))
        guard !Task.isCancelled else { return }
        stop = goal
        try? await Task.sleep(for: .seconds(0.6))
        if !Task.isCancelled { stops = showsPage ? [goal, .large] : [goal] }
    }
}
extension GlassSheet where Foot == EmptyView {
    init(title: String, showsPage: Binding<Bool>, @ViewBuilder content: () -> Content, @ViewBuilder page: () -> Page) { self.init(title: title, showsPage: showsPage, content: content, page: page) { EmptyView() } }
}
extension GlassSheet where Page == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content, @ViewBuilder foot: () -> Foot) { self.init(title: title, showsPage: .constant(false), content: content, page: { EmptyView() }, foot: foot) }
}

private struct SheetPage: ViewModifier {
    func body(content: Content) -> some View {
        // Une page apporte un fond plein : sans lui, le verre de la feuille reste.
        content.containerBackground(.clear, for: .navigation).scrollIndicators(.hidden).navigationBarTitleDisplayMode(.inline).toolbar { CloseItem() }
    }
}

/// La carte d'une feuille : un givre posé sur le verre.
struct SheetCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { VStack(spacing: 0) { content }.background(Theme.frost).clipShape(.rect(cornerRadius: Theme.card, style: .continuous)) }
}

/// Entre deux lignes, à partir du texte.
struct SheetRule: View {
    var inset: CGFloat = 50
    var body: some View { Rectangle().fill(Theme.foreground.opacity(0.08)).frame(height: 1).padding(.leading, inset) }
}

/// Une icône, un nom, sa valeur à droite ; dessous en très grand texte.
struct SheetLine<Value: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    var symbol, title: String
    var ink: Color?
    /// Sa valeur est si courte qu'elle reste à côté, même en très grand texte.
    var isShort = false
    /// Ça travaille : la roue prend la place de l'icône.
    var isBusy = false
    @ViewBuilder var value: Value

    var body: some View {
        let isBig = size.isAccessibilitySize && !isShort, layout = isBig ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 12) {
            Group { if isBusy { ProgressView().controlSize(.small) } else { Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(ink ?? Theme.primary) } }.frame(width: 24).accessibilityHidden(true)
            layout {
                Text(title).font(.pli(15, 550)).foregroundStyle(ink ?? Theme.foreground).fixedSize(horizontal: !size.isAccessibilitySize, vertical: size.isAccessibilitySize).layoutPriority(isShort ? 1 : 0)
                value.frame(maxWidth: .infinity, alignment: isBig ? .leading : .trailing)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, size.isAccessibilitySize ? 10 : 0).frame(minHeight: 46).contentShape(.rect)
    }
}
extension SheetLine where Value == EmptyView {
    init(symbol: String, title: String, ink: Color? = nil, isBusy: Bool = false) { self.init(symbol: symbol, title: title, ink: ink, isShort: true, isBusy: isBusy) { EmptyView() } }
}

/// Ce qui est choisi, et le signe qui dit comment en changer.
struct SheetValue: View {
    var text: String
    var isOn = false
    var mark: String?
    var body: some View {
        HStack(spacing: 7) {
            Text(text).font(.pli(15, isOn ? 650 : 400)).monospacedDigit().foregroundStyle(isOn ? Theme.primary : Theme.muted).lineLimit(1)
            if let mark { Image(systemName: mark).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted) }
        }
    }
}

/// Ce qui se prend et se lâche d'un toucher : des ronds de verre côte à côte, leur nom dessous.
struct RoundMarks: View {
    struct Mark: Identifiable {
        var title, symbol: String
        /// Sous le nom : combien.
        var note: String?
        var isOn: Bool
        /// Pris en partie seulement.
        var isPart = false
        var isOff = false
        /// Ce que VoiceOver en dit de plus.
        var spoken = ""
        var run: () -> Void
        var id: String { title }
    }
    @Environment(\.dynamicTypeSize) private var size
    var marks: [Mark]

    var body: some View {
        // Un nom en très grand texte ne tient plus sous un rond : une ligne chacun, sa coche devant.
        if size.isAccessibilitySize {
            SheetCard { ForEach(marks) { mark in
                if mark.id != marks.first?.id { SheetRule(inset: 14) }
                Button(action: mark.run) {
                    SheetLine(symbol: mark.isOn ? "checkmark.circle.fill" : mark.isPart ? "minus.circle" : "circle", title: mark.title) { if let note = mark.note { Text(note).font(.pli(14)).monospacedDigit().foregroundStyle(Theme.muted) } }
                }.buttonStyle(.row).disabled(mark.isOff).opacity(mark.isOff ? Theme.off : 1).accessibilityLabel(mark.title).accessibilityValue(mark.spoken).accessibilityAddTraits(mark.isOn ? .isSelected : [])
            } }
        } else {
            GlassEffectContainer(spacing: 6) { HStack(alignment: .top, spacing: 0) { ForEach(marks) { round($0) } } }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }
    private func round(_ mark: Mark) -> some View {
        Button(action: mark.run) {
            VStack(spacing: 7) {
                Image(systemName: mark.symbol).symbolVariant(mark.isOn || mark.isPart ? .fill : .none).font(.system(size: 19, weight: mark.isOn ? .semibold : .medium)).foregroundStyle(mark.isOn ? Theme.onPrimary : mark.isPart ? Theme.primary : Theme.foreground).opacity(mark.isOff ? Theme.off : 1)
                    .frame(width: Dock.side, height: Dock.side).glassEffect(mark.isOn ? .regular.tint(Theme.primary).interactive() : mark.isPart ? .regular.tint(Theme.primary.opacity(0.18)).interactive() : .regular.interactive(), in: .circle)
                VStack(spacing: 2) {
                    Text(mark.title).font(.pli(12, mark.isOn ? 700 : 500)).foregroundStyle(mark.isOn || mark.isPart ? Theme.primary : Theme.foreground).minimumScaleFactor(0.8)
                    if let note = mark.note { Text(note).font(.pli(12)).monospacedDigit().foregroundStyle(Theme.muted) }
                }.lineLimit(1).opacity(mark.isOff ? Theme.off : 1)
            }.frame(maxWidth: .infinity).contentShape(.rect)
        }.buttonStyle(.plain).disabled(mark.isOff)
            .accessibilityLabel(mark.title).accessibilityValue(mark.spoken).accessibilityAddTraits(mark.isOn ? .isSelected : [])
    }
}
