import Foundation

/// Une tâche dite d'une phrase : « Appeler Karim demain à 14h ». Le moment s'y lit, avec son heure si elle y est.
public struct TodoPhrase: Equatable, Sendable {
    public private(set) var moment: Date?
    /// « tous les lundis » : elle reviendra. Lu seulement si on le demande.
    public private(set) var cadence: Cadence?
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

    public init(_ text: String, now: Date = Date(), _ calendar: Calendar = .current, repeats: Bool = false) {
        title = text.trimmed
        var flat = Due.flat(text)
        // Sans accents ni majuscules, un mot garde sa place. Sinon, on ne montre ni ne retire rien.
        guard flat.count == text.count else { moment = Due.find(text, sent: now, now: now, calendar).flatMap { ReminderTime.on($0, now: now, calendar) }; return }
        func own(_ range: Range<String.Index>) -> Range<String.Index> {
            text.index(text.startIndex, offsetBy: flat.distance(from: flat.startIndex, to: range.lowerBound))..<text.index(text.startIndex, offsetBy: flat.distance(from: flat.startIndex, to: range.upperBound))
        }
        let turning = repeats ? Cadence.spot(flat) : nil, turned = turning.map { own($0.range) }
        // Déjà lus : « tous les lundis » n'annonce pas lundi prochain, et rien d'autre.
        var cadenceEnd = 0
        if let turning {
            cadenceEnd = flat.distance(from: flat.startIndex, to: turning.range.upperBound)
            flat.replaceSubrange(turning.range, with: String(repeating: "_", count: flat.distance(from: turning.range.lowerBound, to: turning.range.upperBound)))
        }
        var day = Due.spot(flat, sent: now, now: now, calendar)
        var time: (hour: Int, minute: Int, words: Range<String.Index>)?
        if let found = day, let named = Self.part.first(String(flat[found.words.upperBound...])) {
            day?.words = found.words.lowerBound..<flat.index(found.words.upperBound, offsetBy: named[0].count)
            time = Self.parts[named[1]].map { ($0, 0, found.words) }
        } else if let found = day, let said = flat[found.words].split(separator: " ").last, said != "soir", let hour = Self.parts[String(said)],
                  let then = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: found.day), then > now {
            // « ce midi », « cet après-midi » : déjà passé, il reste la journée.
            time = (hour, 0, found.words)
        }
        // « tous les ans le 3 mars » : l'article part avec la date.
        if turning != nil, let words = day?.words, flat[..<words.lowerBound].hasSuffix(" le ") { day?.words = flat.index(words.lowerBound, offsetBy: -3)..<words.upperBound }
        let after = turning == nil ? nil : flat.index(flat.startIndex, offsetBy: cadenceEnd)
        for found in Self.hour.matches(flat) {
            let isNext = [day?.words.upperBound, after].compactMap(\.self).contains { $0 <= found.range.lowerBound && flat[$0..<found.range.lowerBound].allSatisfy { " ,".contains($0) } }
            // Un nombre seul peut être une durée : il faut « à », ou le jour juste devant.
            guard !found[1].isEmpty || isNext else { continue }
            let at = found[6].isEmpty ? (Int(found[2] + found[4]), Int(found[3] + found[5]) ?? 0) : (12, 0)
            guard let hour = at.0, hour < 24, at.1 < 60 else { continue }
            // « Demain soir à 8h » : vingt heures.
            let named = day.map { String(flat[$0.words]) } ?? turning?.part, late = named?.hasSuffix("soir") == true && (5...11).contains(hour) || named?.hasSuffix("apres-midi") == true && (1...7).contains(hour)
            time = (late ? hour + 12 : hour, at.1, found.range)
            break
        }
        guard day != nil || time != nil || turning != nil else { return }
        if let turning {
            let hour = time?.hour ?? Self.parts[turning.part] ?? 9
            guard let start = calendar.date(bySettingHour: hour, minute: time?.minute ?? 0, second: 0, of: day?.day ?? now) else { return }
            let usual = Cadence(turning.unit, every: turning.every, from: start, calendar), one = Cadence(turning.unit, every: turning.every, day: turning.day ?? usual.day, time: usual.time)
            // Avec un jour, elle commence là ; sinon, la prochaine fois que ça tombe.
            moment = one.first(now: day.map { max(now, calendar.startOfDay(for: $0.day)) } ?? now, calendar)
            cadence = moment == nil ? nil : one
        } else if let time {
            func on(_ day: Date) -> Date? { calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) }
            // Une heure sans jour : la prochaine fois qu'il sera cette heure-là.
            let found = day.map { on($0.day) } ?? on(now).flatMap { $0 > now ? $0 : calendar.date(byAdding: .day, value: 1, to: now).flatMap(on) }
            moment = found.flatMap { $0 > now ? $0 : nil }
        } else { moment = day.flatMap { ReminderTime.on($0.day, now: now, calendar) } }
        guard moment != nil else { return }
        marks = Array(Set([day?.words, time.flatMap { $0.words.lowerBound == day?.words.lowerBound ? nil : $0.words }].compactMap(\.self).map(own) + [turned].compactMap(\.self))).sorted { $0.lowerBound < $1.lowerBound }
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
