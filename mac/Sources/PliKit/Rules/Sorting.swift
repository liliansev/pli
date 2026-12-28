import Foundation

/// « Faire le tri » : une discussion à la fois, avec un début, une fin, et rien qui s'ajoute en route.
public struct Sorting: Equatable, Sendable {
    public enum Move: Sendable, CaseIterable { case reply, todo, archive, trash }
    public struct Step: Equatable, Sendable {
        public let key: String
        public let move: Move
        /// Le temps passé dessus, en une ou plusieurs fois.
        public var seconds: TimeInterval = 0
        /// Réglée pendant que le compteur tournait : le temps depuis son départ.
        public var sprinted: TimeInterval?
    }
    /// Deux minutes pour une seule discussion.
    public struct Sprint: Equatable, Sendable {
        public let key: String
        public internal(set) var ends: Date
        /// Le temps déjà passé sur cette discussion quand le compteur est parti.
        let base: TimeInterval
        /// Le temps est passé : à la personne de dire si elle continue ou si elle planifie.
        public internal(set) var isOver = false
    }

    /// Au bout de la file. Un nouvel e-mail ne rouvre pas un tri déjà fini.
    public enum End: Sendable {
        /// Gmail a peut-être plus ancien : on regarde avant de dire que c'est fini, et on enchaîne s'il y en a.
        case looking
        /// Vingt-cinq de faites, et il en reste : à la personne de dire si elle continue.
        case pause
        case clear
        /// Rien de plus ici, sans pouvoir le jurer : hors connexion, ou trop loin à chercher.
        case unsure
    }

    public let id = UUID()
    public let began: Date

    /// Ce qu'il y a à traiter, dans l'ordre. Ce qui arrive en route attend son bout, puis s'enchaîne.
    public internal(set) var queue: [String]
    /// Ce qu'on en a fait, dans l'ordre des gestes : « Annuler » reprend le dernier.
    public internal(set) var steps: [Step] = []
    /// Celles qu'on laisse dans Inbox.
    public internal(set) var passed: Set<String> = []
    /// Celle qu'on regarde. Rien : c'est la fin.
    public internal(set) var at: String?
    /// N'a de sens qu'au bout.
    public internal(set) var end = End.looking
    /// La longueur de file où on souffle un peu.
    var goal = batch
    /// Le nombre de pages d'Inbox au-delà duquel on n'a pas encore vérifié que rien n'a été sauté. Une seule page ne saute rien.
    var proven = 1
    /// Où on en est dans la file ; la fin vient après la dernière.
    public var place: Int { at.flatMap(queue.firstIndex) ?? queue.count }
    /// Le temps passé, sans les pauses : au-delà de deux minutes sur une discussion, on était sans doute ailleurs.
    public private(set) var spent: TimeInterval = 0
    private var stays: [String: TimeInterval] = [:]
    private var since: Date
    /// Le compteur, s'il tourne.
    public internal(set) var sprint: Sprint?
    /// Parti de l'accueil : c'est là qu'on revient.
    var isFromHome = false

    static let batch = 25
    private static let pause: TimeInterval = 120
    /// La règle : ce qui prend moins de deux minutes se fait tout de suite.
    public static let sprint: TimeInterval = 120

    init(_ keys: [String], now: Date) { (queue, since, began) = (keys, now, now) }

    mutating func tick(_ now: Date) {
        // Sur l'écran de fin, plus rien ne se traite.
        guard let at else { return since = now }
        // Avec un compteur, on réfléchit bien une minute de plus quand il s'arrête. Au-delà, on était ailleurs.
        let span = min(max(0, now.timeIntervalSince(since)), sprint == nil ? Self.pause : Self.sprint + 60)
        spent += span
        stays[at, default: 0] += span
        since = now
    }
    /// Deux minutes à partir de maintenant. Relancé, le compteur garde son départ.
    mutating func start(_ now: Date) {
        guard let at else { return }
        tick(now)
        sprint = Sprint(key: at, ends: now.addingTimeInterval(Self.sprint), base: sprint?.base ?? stays[at] ?? 0)
    }
    mutating func close(_ key: String, _ move: Move, _ now: Date) {
        tick(now)
        let all = stays[key] ?? 0
        steps.append(Step(key: key, move: move, seconds: all, sprinted: sprint.flatMap { $0.key == key && !$0.isOver ? all - $0.base : nil }))
    }
    func isDone(_ key: String) -> Bool { steps.contains { $0.key == key } }

    /// « 1 min 12 », « 42 s » : le temps d'une seule discussion.
    public static func brief(_ seconds: TimeInterval) -> String {
        let all = max(1, Int(seconds.rounded())), rest = all % 60
        if all < 60 { return "\(all) s" }
        return "\(all / 60) min" + (rest == 0 ? "" : " \(rest)")
    }
    /// « 1:42 ». Arrondi vers le haut : le compteur part bien de deux minutes, et zéro veut dire fini.
    public static func countdown(_ left: TimeInterval) -> String {
        // Un dixième de marge : une seconde affichée un rien trop tôt ne doit pas en sauter une.
        let all = max(0, Int((left - 0.1).rounded(.up)))
        return "\(all / 60):\(all % 60 < 10 ? "0" : "")\(all % 60)"
    }

    /// « 6 min », « 1 h 05 » : une estimation, arrondie vers le haut.
    static func span(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : minutes % 60 < 10 ? " 0\(minutes % 60)" : " \(minutes % 60)")
    }
    /// « en 6 minutes ».
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 1 { return "moins d’une minute" }
        if minutes < 60 { return plural(minutes, "minute") }
        let rest = minutes % 60
        return plural(minutes / 60, "heure") + (rest == 0 ? "" : " \(rest)")
    }
}
