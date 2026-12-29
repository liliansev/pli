import PliKit
import SwiftUI

/// Mes chiffres, en bas de l'accueil : les mails qui arrivent, et ma semaine. Les mêmes dessins que sur le Mac, lus au doigt.

/// Un nombre et son nom. Le carré sert de légende : il a la couleur du dessin.
struct Figure: View {
    var value: Int
    var name: String
    var color: Color
    /// Le premier des deux : « Différencier sans couleur » le montre en creux, ici comme dans le dessin.
    var isFirst = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var plain
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            let square = RoundedRectangle(cornerRadius: 3.5, style: .continuous)
            Group { if plain, isFirst { square.strokeBorder(color, lineWidth: 2.5) } else { square.fill(color) } }.frame(width: 12, height: 12)
            Text(spaced(value)).font(.pliDisplay(23)).tracking(-0.6).monospacedDigit().contentTransition(.numericText())
            Text(name).font(.pli(15)).foregroundStyle(Theme.muted)
        }.fixedSize()
    }
}
/// Les deux nombres, côte à côte, ou l'un sous l'autre en très grand texte.
private struct Figures<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) { HStack(spacing: 22) { content }; VStack(alignment: .leading, spacing: 2) { content } }
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading).accessibilityElement(children: .combine)
    }
}
/// « 1 204 », à la française.
private func spaced(_ value: Int) -> String { value.formatted(.number.locale(Locale(identifier: "fr_FR"))) }

/// Le titre d'un dessin : la période montrée.
private struct FlowTitle: View {
    var text: String
    var body: some View { Text(text).font(.pli(17, 700)).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader) }
}

/// Toucher montre une période, glisser de côté passe de l'une à l'autre. Vers le haut ou le bas, la page défile.
private struct Pointing: ViewModifier {
    var find: (CGFloat) -> Date?
    var choose: (Date?) -> Void
    var toggle: (Date?) -> Void
    func body(content: Content) -> some View {
        content.contentShape(.rect).onTapGesture { toggle(find($0.x)) }.gesture(Slide { choose(find($0)) })
    }
    private struct Slide: UIGestureRecognizerRepresentable {
        var run: (CGFloat) -> Void
        final class Judge: NSObject, UIGestureRecognizerDelegate {
            func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
                guard let pan = gesture as? UIPanGestureRecognizer else { return false }
                let speed = pan.velocity(in: pan.view)
                return abs(speed.x) > abs(speed.y) * 1.3
            }
            func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer && other.view is UIScrollView }
        }
        func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }
        func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
            let pan = UIPanGestureRecognizer()
            pan.maximumNumberOfTouches = 1
            pan.delegate = context.coordinator
            return pan
        }
        func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
            if pan.state == .began || pan.state == .changed { run(context.converter.localLocation.x) }
        }
    }
}

/// Les mails reçus et ceux que j'ai traités, en deux courbes. L'écart entre les deux, c'est ce qui attend encore.
struct FlowChart: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    @AppStorage("flowStep") private var step = Flow.Step.months
    /// La période touchée : ses nombres remplacent ceux de la période en cours.
    @State private var pointed: Date?
    @State private var late = false

    static var received: Color { Theme.incoming }
    static var treated: Color { Theme.vivid }

    var body: some View {
        let now = box.now, points = box.flow.points(step, now), shown = points.first { $0.date == pointed } ?? points.last
        VStack(alignment: .leading, spacing: 6) {
            // En très grand texte, la période passe sous le titre au lieu de le couper.
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                FlowTitle(text: title(shown, now)).frame(maxWidth: .infinity, alignment: .leading)
                Menu {
                    Picker("Période", selection: $step) { Text("Par mois").tag(Flow.Step.months); Text("Par semaine").tag(Flow.Step.weeks) }
                } label: {
                    HStack(spacing: 5) { Text(step == .months ? "Par mois" : "Par semaine"); Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold)) }
                        .font(.pli(15, 600)).foregroundStyle(Theme.primary).frame(minHeight: 44).contentShape(.rect)
                }.fixedSize()
            }
            if let shown {
                Figures {
                    Figure(value: shown.received, name: shown.received > 1 ? "reçus" : "reçu", color: Self.received, isFirst: true)
                    Figure(value: shown.treated, name: shown.treated > 1 ? "traités" : "traité", color: Self.treated)
                }
            }
            Group {
                if points.count > 1 { FlowPlot(points: points, isMonth: step == .months, pointed: $pointed).dynamicTypeSize(...DynamicTypeSize.xxLarge) }
                else { Text(waiting(points)).font(.pli(15)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).opacity(late || !points.isEmpty ? 1 : 0).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }.frame(height: shown == nil ? 226 : 180).padding(.top, 8)
        }
        .animation(still ? nil : .snappy(duration: 0.2), value: shown)
        .sensoryFeedback(.selection, trigger: pointed)
        .onChange(of: step) { pointed = nil }
        // Compter prend un instant la première fois : on ne le dit que si ça dure.
        .task { try? await Task.sleep(for: .milliseconds(500)); late = true }
    }

    private func title(_ point: Flow.Point?, _ now: Date) -> String {
        guard let point, !point.isNow else { return step == .months ? "Mails du mois" : "Mails de la semaine" }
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
    @Environment(\.accessibilityDifferentiateWithoutColor) private var plain
    var points: [Flow.Point]
    var isMonth: Bool
    @Binding var pointed: Date?
    /// Au départ les courbes sont à plat, puis elles montent.
    @State private var isUp = false
    /// La place des nombres à gauche, de l'air à droite, et les dates dessous.
    private static let left: CGFloat = 44, right: CGFloat = 16, foot: CGFloat = 26, head: CGFloat = 7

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
                    Text(spaced(value)).font(.pli(12)).monospacedDigit().foregroundStyle(Theme.muted).frame(width: Self.left - 10, height: 16, alignment: .trailing).offset(y: y - 8)
                }
                Group {
                    if pointed != nil { Capsule().fill(Theme.muted.opacity(0.5)).frame(width: 1.5, height: size.height).offset(x: gap * CGFloat(here) - 0.75) }
                    wave(received, FlowChart.received, 0.3, 2, above: treated, dash: plain ? [8, 6] : [])
                    wave(treated, FlowChart.treated, 0.68, 2.5)
                    dot(received.list[here], FlowChart.received).offset(x: gap * CGFloat(here))
                    dot(treated.list[here], FlowChart.treated).offset(x: gap * CGFloat(here))
                }.frame(width: size.width, height: size.height, alignment: .topLeading).offset(x: Self.left, y: Self.head)
                dates(gap, here).offset(x: Self.left, y: Self.head + size.height + 9)
            }
        }
        .contentShape(.rect)
        .overlay { GeometryReader { area in
            let gap = max(1, area.size.width - Self.left - Self.right) / CGFloat(points.count - 1)
            Color.clear.modifier(Pointing { x in points[min(max(Int(((x - Self.left) / gap).rounded()), 0), points.count - 1)].date } choose: { pointed = $0 } toggle: { pointed = pointed == $0 ? nil : $0 })
        } }
        .animation(still ? nil : .smooth(duration: 0.8), value: isUp).animation(still ? nil : .smooth(duration: 0.45), value: points)
        .onAppear { isUp = true }
        .accessibilityElement(children: .ignore).accessibilityLabel("Mails reçus et traités, \(isMonth ? "mois par mois" : "semaine par semaine")")
        .accessibilityValue(points.last { $0.date == pointed ?? points.last?.date }.map { "\(isMonth ? Dates.month($0.date) : Dates.week($0.date)) : \(plural($0.received, "reçu")), \(plural($0.treated, "traité"))" } ?? "")
        // Une période à la fois, comme au doigt : douze à la suite ne se retiennent pas.
        .accessibilityAdjustableAction { way in
            let here = points.firstIndex { $0.date == pointed } ?? points.count - 1
            pointed = points[min(max(here + (way == .increment ? 1 : -1), 0), points.count - 1)].date
        }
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
        let every = max(1, Int(((isMonth ? 44 : 62) / gap).rounded(.up)))
        return ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
            if (points.count - 1 - index) % every == 0 {
                Text(Dates.tick(point.date, isMonth: isMonth)).font(.pli(12, index == here ? 700 : 500)).foregroundStyle(index == here ? Theme.foreground : Theme.muted)
                    .lineLimit(1).fixedSize()
                    // La dernière s'arrête à la marge, comme tout le reste.
                    .frame(width: 0, height: 16, alignment: index == points.count - 1 ? .trailing : .center).offset(x: gap * CGFloat(index) + (index == points.count - 1 ? Self.right : 0))
            }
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

/// Mes réponses et mes tris, jour par jour. Comparés à moi seul, et seulement quand c'est mieux.
struct WeekChart: View {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var plain
    var box: Mailbox
    /// Le jour touché : ses nombres remplacent ceux de la semaine.
    @State private var pointed: Date?
    private static let tall: CGFloat = 104
    private static var answered: Color { Theme.primary }
    private static var sorted: Color { Theme.vivid }

    var body: some View {
        let now = box.now, week = box.journal.week(now), days = box.journal.days(now), day = days.first { $0.date == pointed && $0.date <= now }
        VStack(alignment: .leading, spacing: 6) {
            FlowTitle(text: day.map { Calendar.current.isDate($0.date, inSameDayAs: now) ? "Aujourd’hui" : Dates.weekdayName($0.date).capitalized } ?? "Ta semaine").frame(minHeight: 44)
            if week.isEmpty {
                Text(box.journal.isEmpty ? "Tes réponses et tes tris sur cet iPhone se compteront ici." : "Une nouvelle semaine commence.").font(.pli(15)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                let (replies, treated) = (day?.replies ?? week.replies, day?.treated ?? week.treated)
                Figures {
                    Figure(value: replies, name: replies > 1 ? "réponses" : "réponse", color: Self.answered, isFirst: true)
                    Figure(value: treated, name: treated > 1 ? "réglées" : "réglée", color: Self.sorted)
                }
            }
            bars(days, now).padding(.top, 10)
            if let gain = box.journal.gain(now) { Text(gain.text).font(.pli(15, 600)).foregroundStyle(Theme.primary).fixedSize(horizontal: false, vertical: true).padding(.top, 6) }
        }
        .sensoryFeedback(.selection, trigger: pointed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ta semaine : \(plural(week.replies, "réponse")), \(plural(week.treated, "discussion réglée", "discussions réglées"))\(box.journal.gain(now).map { ". \($0.text)" } ?? "")")
        .accessibilityValue(days.filter { $0.replies + $0.treated > 0 }.map { "\(Dates.weekdayName($0.date).capitalized) : \(plural($0.replies, "réponse")), \(plural($0.treated, "discussion réglée", "discussions réglées"))" }.joined(separator: ". "))
    }

    private func bars(_ days: [Journal.Day], _ now: Date) -> some View {
        // Une petite semaine ne touche pas le plafond.
        let most = max(8, days.map { max($0.replies, $0.treated) }.max() ?? 0)
        return HStack(alignment: .bottom, spacing: 0) {
            ForEach(days) { day in
                let isToday = Calendar.current.isDate(day.date, inSameDayAs: now), isPointed = pointed == day.date && day.date <= now
                VStack(spacing: 7) {
                    HStack(alignment: .bottom, spacing: 4) { bar(day.replies, most, Self.answered, isFirst: true); bar(day.treated, most, Self.sorted) }.frame(height: Self.tall, alignment: .bottom)
                    Text(Dates.weekdayName(day.date).prefix(1).uppercased()).font(.pli(13, isToday ? 750 : 500)).foregroundStyle(isToday || isPointed ? Theme.foreground : Theme.muted).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                .padding(.vertical, 8).frame(maxWidth: .infinity)
                .background { if isPointed { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.fill).padding(.horizontal, 2) } }
            }
        }
        .overlay { GeometryReader { area in
            Color.clear.modifier(Pointing { x in
                let day = days[min(max(Int(x / max(1, area.size.width) * 7), 0), days.count - 1)]
                return day.date <= now ? day.date : pointed
            } choose: { pointed = $0 } toggle: { pointed = pointed == $0 ? nil : $0 })
        } }
    }
    private func bar(_ value: Int, _ most: Int, _ color: Color, isFirst: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        return Group { if plain, isFirst, value > 0 { shape.strokeBorder(color, lineWidth: 2.5) } else { shape.fill(value > 0 ? color : Theme.accent) } }
            .frame(width: 15, height: value > 0 ? max(8, Self.tall * CGFloat(value) / CGFloat(most)) : 5)
    }
}
