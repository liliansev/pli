import Foundation

/// Le rendez-vous d'un fichier « .ics ». Ce qu'on ne sait pas lire à coup sûr rend `nil` : mieux vaut ouvrir le fichier que se tromper d'heure.
public struct Invitation: Hashable, Sendable {
    public enum Unit: String, Sendable { case day = "DAILY", week = "WEEKLY", month = "MONTHLY", year = "YEARLY" }
    public struct Day: Hashable, Sendable {
        /// Dimanche vaut 1, comme dans l'agenda d'Apple.
        public var weekday: Int
        /// Le deuxième du mois : 2. Le dernier : -1. Tous : 0.
        public var rank: Int
    }
    public struct Rhythm: Hashable, Sendable {
        public var unit: Unit
        public var every = 1
        public var count: Int?
        public var until: Date?
        public var days: [Day] = []
    }
    public var title: String
    public var place: String?
    public var notes: String?
    public var link: String?
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// Le fuseau où l'heure de début est donnée : une série y garde son heure. `nil` pour un jour entier, ou une heure sans fuseau.
    public var zone: TimeZone?
    public var rhythm: Rhythm?
    public var isCancelled: Bool

    public init?(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        // Une ligne qui commence par un blanc continue la précédente.
        let lines = Self.folds.replace(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")).split(separator: "\n").compactMap { Line($0) }
        let method = lines.first { $0.name == "METHOD" }?.value.uppercased()
        // Une réponse à mon invitation n'est pas un rendez-vous à noter.
        guard method == nil || ["REQUEST", "PUBLISH", "CANCEL", "ADD"].contains(method) else { return nil }
        var events: [[Line]] = [], depth: [String] = []
        for line in lines {
            if line.name == "BEGIN" { depth.append(line.value.uppercased()); if depth.last == "VEVENT" { events.append([]) } }
            else if line.name == "END" { _ = depth.popLast() }
            // Une alarme a aussi sa description.
            else if depth.last == "VEVENT", !events.isEmpty { events[events.count - 1].append(line) }
        }
        // Une date déplacée d'une série vient après la série elle-même.
        guard let event = events.first(where: { !$0.contains { $0.name == "RECURRENCE-ID" } }) ?? events.first else { return nil }
        func line(_ name: String) -> Line? { event.first { $0.name == name } }
        func said(_ name: String) -> String? { line(name).map { Self.plain($0.value).trimmed }.flatMap { $0.isEmpty ? nil : $0 } }
        guard let from = line("DTSTART"), let begin = Self.moment(from) else { return nil }
        (start, isAllDay, zone) = begin
        if let last = line("DTEND") {
            guard let stop = Self.moment(last), stop.date >= start else { return nil }
            // Un jour entier finit, par convention, le lendemain à minuit.
            end = isAllDay && stop.date > start ? stop.date.addingTimeInterval(-1) : stop.date
        } else if let length = line("DURATION") {
            guard let seconds = Self.length(length.value) else { return nil }
            end = start.addingTimeInterval(isAllDay ? max(0, seconds - 1) : seconds)
        } else { end = start }
        if let rule = line("RRULE") {
            guard let rhythm = Self.rhythm(rule.value), line("RDATE") == nil, line("EXDATE") == nil else { return nil }
            self.rhythm = rhythm
        }
        (title, place, notes) = (said("SUMMARY") ?? "Rendez-vous", said("LOCATION"), said("DESCRIPTION"))
        link = [said("URL"), said("X-GOOGLE-CONFERENCE"), said("X-MICROSOFT-SKYPETEAMSMEETINGURL")].compactMap { $0 }.first { $0.lowercased().hasPrefix("https://") }
        isCancelled = method == "CANCEL" || line("STATUS")?.value.uppercased() == "CANCELLED"
    }

    /// « demain 14:00 à 15:00 », « 14 janv., toute la journée ».
    public func when(now: Date = Date()) -> String {
        let calendar = Calendar.current, isShort = calendar.isDate(start, inSameDayAs: end)
        let text = isAllDay ? isShort ? "\(Dates.dueDay(start, now: now)), toute la journée" : "\(Dates.dueDay(start, now: now)) au \(Dates.dueDay(end, now: now))"
            : end == start ? Dates.brief(start, now: now) : "\(Dates.brief(start, now: now)) à \(isShort ? Dates.timeOf(end) : Dates.brief(end, now: now))"
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /* --- Le format --- */

    private static let folds = Pattern(#"\n[ \t]"#)
    private struct Line {
        var name: String
        var options: [String: String] = [:]
        var value: String
        init?(_ text: Substring) {
            // Entre guillemets, un deux-points ne sépare rien.
            var (quoted, cut, pieces, start) = (false, nil as String.Index?, [Substring](), text.startIndex)
            for at in text.indices {
                switch text[at] {
                case "\"": quoted.toggle()
                case ";" where !quoted: pieces.append(text[start..<at]); start = text.index(after: at)
                case ":" where !quoted: pieces.append(text[start..<at]); cut = at
                default: break
                }
                if cut != nil { break }
            }
            guard let cut, let first = pieces.first else { return nil }
            (name, value) = (first.uppercased(), String(text[text.index(after: cut)...]))
            for piece in pieces.dropFirst() {
                let pair = piece.split(separator: "=", maxSplits: 1)
                if pair.count == 2 { options[pair[0].uppercased()] = pair[1].trimmingCharacters(in: ["\""]) }
            }
        }
    }
    private static func plain(_ text: String) -> String {
        var (out, isEscaped) = ("", false)
        for one in text {
            if isEscaped { out.append(one == "n" || one == "N" ? "\n" : one); isEscaped = false } else if one == "\\" { isEscaped = true } else { out.append(one) }
        }
        return out
    }
    private static func moment(_ line: Line) -> (date: Date, isDay: Bool, zone: TimeZone?)? {
        let text = line.value.trimmed, digits = text.filter(\.isNumber)
        func number(_ from: Int, _ count: Int) -> Int? { Int(digits.dropFirst(from).prefix(count)) }
        guard text.count >= 8, let year = number(0, 4), let month = number(4, 2), let day = number(6, 2) else { return nil }
        var parts = DateComponents(year: year, month: month, day: day), calendar = Calendar(identifier: .gregorian)
        if digits.count == 8, line.options["VALUE"]?.uppercased() == "DATE" || text.count == 8 { return calendar.date(from: parts).map { ($0, true, nil) } }
        guard digits.count == 14, let hour = number(8, 2), let minute = number(10, 2), let second = number(12, 2) else { return nil }
        (parts.hour, parts.minute, parts.second) = (hour, minute, second)
        var place: TimeZone?
        if text.hasSuffix("Z") { place = .gmt } else if let name = line.options["TZID"] {
            place = zone(name)
            guard place != nil else { return nil }
        }
        if let place { calendar.timeZone = place }
        return calendar.date(from: parts).map { ($0, false, place) }
    }
    /// Outlook donne ses propres noms aux fuseaux.
    private static let outlook = [
        "Romance Standard Time": "Europe/Paris", "W. Europe Standard Time": "Europe/Berlin", "Central Europe Standard Time": "Europe/Budapest", "Central European Standard Time": "Europe/Warsaw",
        "GMT Standard Time": "Europe/London", "Greenwich Standard Time": "Africa/Abidjan", "UTC": "UTC", "Morocco Standard Time": "Africa/Casablanca", "W. Central Africa Standard Time": "Africa/Lagos",
        "E. Europe Standard Time": "Europe/Chisinau", "FLE Standard Time": "Europe/Kiev", "GTB Standard Time": "Europe/Athens", "Israel Standard Time": "Asia/Jerusalem", "Russian Standard Time": "Europe/Moscow", "Turkey Standard Time": "Europe/Istanbul",
        "Eastern Standard Time": "America/New_York", "Central Standard Time": "America/Chicago", "Mountain Standard Time": "America/Denver", "Pacific Standard Time": "America/Los_Angeles",
        "Arabian Standard Time": "Asia/Dubai", "India Standard Time": "Asia/Kolkata", "China Standard Time": "Asia/Shanghai", "Tokyo Standard Time": "Asia/Tokyo", "Singapore Standard Time": "Asia/Singapore", "AUS Eastern Standard Time": "Australia/Sydney",
    ]
    private static func zone(_ name: String) -> TimeZone? {
        if let known = outlook[name] { return TimeZone(identifier: known) }
        // « /citadel.org/20210210_1/Europe/Paris » : la ville est au bout.
        return name.contains("/") ? TimeZone(identifier: name) ?? TimeZone(identifier: name.split(separator: "/").suffix(2).joined(separator: "/")) : nil
    }
    private static let lengths = Pattern(#"^\+?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$"#)
    private static func length(_ text: String) -> Double? {
        lengths.first(text.trimmed).map { found in zip(1...5, [604_800, 86_400, 3_600, 60, 1]).reduce(0) { $0 + (Double(found[$1.0]) ?? 0) * $1.1 } }
    }
    private static func rhythm(_ text: String) -> Rhythm? {
        var rhythm: Rhythm?, rest: [(String, String)] = []
        for part in text.trimmed.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map { $0.uppercased() }
            guard pair.count == 2 else { return nil }
            if pair[0] == "FREQ" { rhythm = Unit(rawValue: pair[1]).map { Rhythm(unit: $0) } } else { rest.append((pair[0], pair[1])) }
        }
        guard var rhythm else { return nil }
        for (name, value) in rest {
            switch name {
            case "INTERVAL": guard let every = Int(value), every > 0 else { return nil }; rhythm.every = every
            case "COUNT": guard let count = Int(value), count > 0 else { return nil }; rhythm.count = count
            case "UNTIL": guard let line = Line("UNTIL:\(value)"[...]), let until = moment(line) else { return nil }; rhythm.until = until.isDay ? until.date.addingTimeInterval(86_399) : until.date
            case "WKST": break
            case "BYDAY":
                guard rhythm.unit != .day else { return nil }
                for one in value.split(separator: ",") {
                    guard let at = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"].firstIndex(of: String(one.suffix(2))), let rank = one.count == 2 ? 0 : Int(one.dropLast(2)) else { return nil }
                    rhythm.days.append(Day(weekday: at + 1, rank: rank))
                }
            // Le reste existe, mais rare : on ne devine pas.
            default: return nil
            }
        }
        return rhythm
    }
}
