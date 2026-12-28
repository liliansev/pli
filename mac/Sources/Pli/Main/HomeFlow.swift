import PliKit
import SwiftUI

/// Un nombre et son nom. Le carré sert de légende : il a la couleur du dessin.
struct Figure: View {
    var value: Int
    var name: String
    var color: Color
    /// La forme de son repère, quand le Mac demande de ne pas compter sur la couleur.
    var isRound = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var needsShape
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            RoundedRectangle(cornerRadius: needsShape && isRound ? 5 : 3, style: .continuous).fill(needsShape && isRound ? .clear : color).strokeBorder(color, lineWidth: 2.5).frame(width: 10, height: 10)
            Text(spaced(value)).font(.pliDisplay(24)).tracking(-0.6).monospacedDigit().contentTransition(.numericText())
            Text(name).font(.pli(13)).foregroundStyle(Theme.muted)
        }.fixedSize()
    }
}
/// « 1 204 », à la française.
private func spaced(_ value: Int) -> String { value.formatted(.number.locale(Locale(identifier: "fr_FR"))) }

/// Les mails reçus et ceux que j'ai traités, en deux courbes. L'écart entre les deux, c'est ce qui attend encore.
struct FlowCard: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    @AppStorage("flowStep") private var step = Flow.Step.months
    /// La période sous la souris : ses nombres remplacent ceux de la période en cours.
    @State private var pointed: Date?
    @State private var late = false

    static var received: Color { Theme.incoming }
    static var treated: Color { Theme.vivid }

    var body: some View {
        let now = box.now, points = box.flow.points(step, now), shown = points.first { $0.date == pointed } ?? points.last
        HomeCard(fills: true) {
            HomeTitle(text: title(shown, now)) {
                Segments("Période", selection: $step, [("Mois", .months), ("Semaines", .weeks)]).frame(width: 172).padding(.trailing, -4)
            }
            HStack(spacing: 20) {
                if let shown {
                    Figure(value: shown.received, name: shown.received > 1 ? "reçus" : "reçu", color: Self.received, isRound: true)
                    Figure(value: shown.treated, name: shown.treated > 1 ? "traités" : "traité", color: Self.treated).tip("Lus, ou rangés hors d’Inbox")
                }
            }.padding(.horizontal, 10).frame(height: 32).accessibilityElement(children: .combine)
            Group {
                if points.count > 1 { FlowPlot(points: points, isMonth: step == .months, pointed: $pointed) } else { Text(waiting(points)).font(.pli(13)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).opacity(late || !points.isEmpty ? 1 : 0).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }.frame(minHeight: 96, maxHeight: .infinity).padding(.top, 8)
        }
        .animation(still ? nil : .snappy(duration: 0.2), value: shown)
        .onChange(of: step) { pointed = nil }
        // Compter prend un instant la première fois : on ne le dit que si ça dure.
        .task { try? await Task.sleep(for: .milliseconds(500)); late = true }
    }

    private func title(_ point: Flow.Point?, _ now: Date) -> String {
        guard let point, !point.isNow else { return step == .months ? "Tes mails ce mois-ci" : "Tes mails cette semaine" }
        return step == .months ? Dates.month(point.date, now: now) : Dates.week(point.date, now: now)
    }
    private func waiting(_ points: [Flow.Point]) -> String {
        if points.count == 1 || box.flow.isKnown(step, box.now) { return "La courbe se dessinera \(step == .months ? "le mois prochain" : "la semaine prochaine")." }
        return box.isFlowCut || box.isOffline ? "Gmail ne répond pas. La courbe viendra dès son retour." : "Je compte tes mails de l’année…"
    }
}

/// Les deux courbes, leur dégradé, et le repère de la période montrée.
private struct FlowPlot: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityDifferentiateWithoutColor) private var needsShape
    var points: [Flow.Point]
    var isMonth: Bool
    @Binding var pointed: Date?
    /// Au départ les courbes sont à plat, puis elles montent.
    @State private var isUp = false
    /// La place des nombres à gauche, de l'air à droite, et les dates dessous.
    private static let left: CGFloat = 40, right: CGFloat = 22, foot: CGFloat = 24, head: CGFloat = 7

    var body: some View {
        let top = Self.ceiling(points.map(\.received).max() ?? 0), up = isUp || still
        GeometryReader { area in
            let size = CGSize(width: max(1, area.size.width - Self.left - Self.right), height: max(1, area.size.height - Self.foot - Self.head))
            let gap = size.width / CGFloat(points.count - 1), here = points.firstIndex { $0.date == pointed } ?? points.count - 1
            let received = Levels(points.map { up ? Double($0.received) / Double(top) : 0 }), treated = Levels(points.map { up ? Double($0.treated) / Double(top) : 0 })
            ZStack(alignment: .topLeading) {
                ForEach([top, top / 2, 0], id: \.self) { value in
                    let y = Self.head + size.height * (1 - CGFloat(value) / CGFloat(top))
                    Rectangle().fill(Theme.border).frame(width: size.width, height: 1).offset(x: Self.left, y: y - 0.5)
                    Text(spaced(value)).font(.pli(11)).monospacedDigit().foregroundStyle(Theme.muted).frame(width: Self.left - 10, height: 14, alignment: .trailing).offset(y: y - 7)
                }
                Group {
                    if pointed != nil { Capsule().fill(Theme.muted.opacity(0.5)).frame(width: 1.5, height: size.height).offset(x: gap * CGFloat(here) - 0.75) }
                    wave(received, FlowCard.received, 0.3, 2, above: treated, dash: needsShape ? [7, 5] : [])
                    wave(treated, FlowCard.treated, 0.68, 2.5)
                    dot(received.list[here], FlowCard.received).offset(x: gap * CGFloat(here))
                    dot(treated.list[here], FlowCard.treated).offset(x: gap * CGFloat(here))
                }.frame(width: size.width, height: size.height, alignment: .topLeading).offset(x: Self.left, y: Self.head)
                dates(gap, here).offset(x: Self.left, y: Self.head + size.height + 9)
                zones(gap, area.size.height)
            }
        }
        .animation(still ? nil : .smooth(duration: 0.8), value: isUp).animation(still ? nil : .smooth(duration: 0.45), value: points)
        .onAppear { isUp = true }
        .accessibilityElement(children: .ignore).accessibilityLabel("Mails reçus et traités, \(isMonth ? "mois par mois" : "semaine par semaine")")
        .accessibilityValue(points.map { "\(isMonth ? Dates.month($0.date) : Dates.week($0.date)) : \(plural($0.received, "reçu")), \(plural($0.treated, "traité"))" }.joined(separator: ". "))
    }

    /// Le dernier bout est en pointillé : la période n'est pas finie.
    /// `above` : son dégradé s'arrête à cette courbe, pour ne pas en ternir la couleur.
    private func wave(_ levels: Levels, _ color: Color, _ strength: Double, _ width: CGFloat, above other: Levels? = nil, dash: [CGFloat] = []) -> some View {
        ZStack {
            Wave(levels: levels, part: .area).fill(LinearGradient(colors: [color.opacity(strength), color.opacity(strength * 0.4), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                .mask { ZStack { Rectangle(); if let other { Wave(levels: other, part: .area).blendMode(.destinationOut) } }.compositingGroup() }
            Wave(levels: levels, part: .past).stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
            Wave(levels: levels, part: .now).stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round, dash: [0.5, width * 2.4]))
        }
    }
    private func dot(_ level: Double, _ color: Color) -> some View {
        GeometryReader { area in Circle().fill(Theme.background).overlay { Circle().strokeBorder(color, lineWidth: 2.5) }.frame(width: 11, height: 11).position(x: 0, y: area.size.height * (1 - level)) }
    }
    /// Autant de dates que la largeur en tient, celle d'aujourd'hui toujours.
    private func dates(_ gap: CGFloat, _ here: Int) -> some View {
        let every = max(1, Int(((isMonth ? 38 : 56) / gap).rounded(.up)))
        return ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
            if (points.count - 1 - index) % every == 0 {
                Text(Dates.tick(point.date, isMonth: isMonth)).font(.pli(11.5, index == here ? 700 : 500)).foregroundStyle(index == here ? Theme.foreground : Theme.muted)
                    .lineLimit(1).fixedSize().frame(width: 0, height: 14).offset(x: gap * CGFloat(index))
            }
        }
    }
    /// Chaque période répond sur toute la hauteur, jusqu'à mi-chemin de ses voisines.
    private func zones(_ gap: CGFloat, _ height: CGFloat) -> some View {
        ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
            Color.clear.frame(width: gap, height: height).contentShape(.rect).pointed { pointed = $0 ? point.date : pointed == point.date ? nil : pointed }
                .offset(x: Self.left + gap * (CGFloat(index) - 0.5))
        }
    }

    /// Un nombre rond juste au-dessus, dont la moitié est ronde aussi.
    static func ceiling(_ most: Int) -> Int {
        if most <= 10 { return max(2, most + most % 2) }
        let tenth = Int(pow(10, floor(log10(Double(most))))) / 10
        return [10, 12, 15, 20, 25, 30, 40, 50, 60, 80, 100].map { $0 * tenth }.first { $0 >= most && $0 % 2 == 0 } ?? 100 * tenth
    }
}

/// Les hauteurs d'une courbe, entre 0 et 1. Elles savent glisser de l'une à l'autre.
struct Levels: VectorArithmetic {
    var list: [Double]
    init(_ list: [Double] = []) { self.list = list }
    static var zero: Levels { Levels() }
    private static func join(_ a: Levels, _ b: Levels, _ how: (Double, Double) -> Double) -> Levels {
        Levels((0..<max(a.list.count, b.list.count)).map { how($0 < a.list.count ? a.list[$0] : 0, $0 < b.list.count ? b.list[$0] : 0) })
    }
    static func + (a: Levels, b: Levels) -> Levels { join(a, b, +) }
    static func - (a: Levels, b: Levels) -> Levels { join(a, b, -) }
    mutating func scale(by factor: Double) { list = list.map { $0 * factor } }
    var magnitudeSquared: Double { list.reduce(0) { $0 + $1 * $1 } }
}

/// Une courbe douce qui passe par chaque point, sans jamais dépasser ni creuser entre deux.
struct Wave: Shape {
    enum Part { case area, past, now }
    var levels: Levels
    var part: Part
    var animatableData: Levels { get { levels } set { levels = newValue } }

    func path(in rect: CGRect) -> Path {
        let ys = levels.list, count = ys.count
        guard count > 1 else { return Path() }
        let gap = rect.width / CGFloat(count - 1), rises = zip(ys.dropFirst(), ys).map { $0 - $1 }
        // Un sommet ou un creux est plat ; entre les deux, la pente la plus faible l'emporte.
        let slopes = (0..<count).map { i -> Double in
            guard i > 0 else { return rises[0] }
            guard i < count - 1 else { return rises[count - 2] }
            let (a, b) = (rises[i - 1], rises[i])
            return a * b <= 0 ? 0 : 2 * a * b / (a + b)
        }
        func at(_ i: Int, _ shift: Double = 0) -> CGPoint { CGPoint(x: rect.minX + gap * (CGFloat(i) + shift), y: rect.maxY - rect.height * (ys[i] + slopes[i] * shift)) }
        var path = Path()
        let range = switch part { case .area: 0..<count - 1; case .past: 0..<count - 2; case .now: count - 2..<count - 1 }
        path.move(to: at(range.lowerBound))
        for i in range { path.addCurve(to: at(i + 1), control1: at(i, 1 / 3), control2: at(i + 1, -1 / 3)) }
        if part == .area {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
