import Foundation

/// Une tâche dite d'une phrase : « Appeler Karim demain à 14h ». Le moment s'y lit, avec son heure si elle y est.
public struct TodoPhrase: Equatable, Sendable {
    public private(set) var moment: Date?
    /// Les mots qui disent quand, dans la phrase telle qu'elle est écrite.
    public private(set) var marks: [Range<String.Index>] = []
    /// La phrase sans ces mots, s'ils l'ouvrent ou la ferment : « demain » serait faux le lendemain.
    public private(set) var title: String

    /// « à 14h30 », « vers 9 h », « à 14:30 ». Une durée ou une distance n'est pas une heure : « à 2h de Paris », « jusqu'à 18h ».
    private static let hour = Pattern(#"(?<!['\p{L}\d])(?:(a|vers) ?)?(?:(\d{1,2}) ?(?:heures?|h) ?(\d{2})?|(\d{1,2}):(\d{2})|(midi))(?![\p{L}\d]| de\b| d')"#)
    /// « demain soir » : les heures que Pli propose déjà.
    private static let part = Pattern(#"^ ?(matin|midi|apres-midi|soir)\b"#)
    private static let parts = ["matin": 9, "midi": 12, "apres-midi": 14, "soir": 18]
    private static let linking: Set<String> = ["de", "du", "des", "pour", "avant", "apres", "depuis", "jusqu'a", "a", "au", "sur", "ce", "le", "les", "la", "l", "chaque", "tous", "et", "ou", "que", "quel", "entre", "vers", "mais", "pas", "d'ici", "ici", "prochain", "dernier", "un", "cet", "cette", "par"]
    private static let gap = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.!:;"))

    public init(_ text: String, now: Date = Date(), _ calendar: Calendar = .current) {
        title = text.trimmed
        let flat = Due.flat(text)
        // Sans accents ni majuscules, un mot garde sa place. Sinon, on ne montre ni ne retire rien.
        guard flat.count == text.count else { moment = Due.find(text, sent: now, now: now, calendar).flatMap { ReminderTime.on($0, now: now, calendar) }; return }
        var day = Due.spot(flat, sent: now, now: now, calendar)
        var time: (hour: Int, minute: Int, words: Range<String.Index>)?
        if let found = day, let named = Self.part.first(String(flat[found.words.upperBound...])) {
            day?.words = found.words.lowerBound..<flat.index(found.words.upperBound, offsetBy: named[0].count)
            time = Self.parts[named[1]].map { ($0, 0, found.words) }
        }
        for found in Self.hour.matches(flat) {
            let isNext = day.map { $0.words.upperBound <= found.range.lowerBound && flat[$0.words.upperBound..<found.range.lowerBound].allSatisfy { " ,".contains($0) } } == true
            // Un nombre seul peut être une durée : il faut « à », ou le jour juste devant.
            guard !found[1].isEmpty || isNext else { continue }
            let at = found[6].isEmpty ? (Int(found[2] + found[4]), Int(found[3] + found[5]) ?? 0) : (12, 0)
            guard let hour = at.0, hour < 24, at.1 < 60 else { continue }
            // « Demain soir à 8h » : vingt heures.
            let named = day.map { flat[$0.words] }, late = named?.hasSuffix("soir") == true && (5...11).contains(hour) || named?.hasSuffix("apres-midi") == true && (1...7).contains(hour)
            time = (late ? hour + 12 : hour, at.1, found.range)
            break
        }
        guard day != nil || time != nil else { return }
        if let time {
            func on(_ day: Date) -> Date? { calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) }
            // Une heure sans jour : la prochaine fois qu'il sera cette heure-là.
            let found = day.map { on($0.day) } ?? on(now).flatMap { $0 > now ? $0 : calendar.date(byAdding: .day, value: 1, to: now).flatMap(on) }
            moment = found.flatMap { $0 > now ? $0 : nil }
        } else { moment = day.flatMap { ReminderTime.on($0.day, now: now, calendar) } }
        guard moment != nil else { return }
        func own(_ range: Range<String.Index>) -> Range<String.Index> {
            text.index(text.startIndex, offsetBy: flat.distance(from: flat.startIndex, to: range.lowerBound))..<text.index(text.startIndex, offsetBy: flat.distance(from: flat.startIndex, to: range.upperBound))
        }
        marks = Array(Set([day?.words, time.flatMap { $0.words.lowerBound == day?.words.lowerBound ? nil : $0.words }].compactMap(\.self).map(own))).sorted { $0.lowerBound < $1.lowerBound }
        title = Self.bare(text, marks)
    }

    /// Un mot qui tient à la phrase y reste : « la réunion de lundi », « Lundi de Pentecôte ».
    private static func bare(_ text: String, _ marks: [Range<String.Index>]) -> String {
        func isEmpty(_ range: Range<String.Index>) -> Bool { text[range].unicodeScalars.allSatisfy(gap.contains) }
        func words(_ part: Substring) -> [String] { Due.flat(String(part)).split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init) }
        var kept = text.startIndex..<text.endIndex
        for mark in marks.reversed() where isEmpty(mark.upperBound..<kept.upperBound) { kept = kept.lowerBound..<mark.lowerBound }
        if kept.upperBound < text.endIndex, words(text[kept]).last.map(linking.contains) ?? true { kept = text.startIndex..<text.endIndex }
        let end = kept.upperBound
        for mark in marks where mark.upperBound <= end && isEmpty(kept.lowerBound..<mark.lowerBound) { kept = mark.upperBound..<end }
        if kept.lowerBound > text.startIndex, words(text[kept]).first.map({ linking.contains($0) || $0.hasPrefix("d'") }) ?? true { kept = text.startIndex..<end }
        let left = kept == text.startIndex..<text.endIndex ? text.trimmed : text[kept].trimmingCharacters(in: gap)
        return kept.lowerBound > text.startIndex ? left.prefix(1).uppercased() + left.dropFirst() : left
    }
}
