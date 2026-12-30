import CryptoKit
import Foundation

/// Une tâche telle qu'une autre app la garde.
public struct Slip: Hashable, Sendable {
    /// Son nom là-bas. Vide : elle est à créer.
    public var id: String
    /// La tâche de Pli dont elle est la copie, si elle le dit encore.
    public var todo: UUID?
    public var title: String
    /// Un jour, sans heure.
    public var due: Date?
    public var isDone: Bool
    /// Ce qui est écrit dessous. Vide : on ne sait pas, ou il n'y a rien, et rien n'y sera changé.
    public var note = ""
    /// L'heure écrite là-bas, « 1430 ». Elle ne compte que pour une tâche sans e-mail : celle d'un e-mail est dans son adresse.
    public var time: String?
    /// Son nom chez iCloud, le même sur tous mes appareils.
    public var common: String?
    public init(id: String, todo: UUID?, title: String, due: Date?, isDone: Bool, note: String = "") { (self.id, self.todo, self.title, self.due, self.isDone, self.note) = (id, todo, title, due, isDone, note) }
    /// Écrite à la main là-bas. Une adresse de Pli, même illisible ici, dit le contraire.
    var isByHand: Bool { todo == nil && !note.lowercased().contains(TodoLink.start) }
    /// Le nom qu'elle prend en arrivant dans Pli. Deux appareils qui la voient en même temps lui donnent le même.
    var born: UUID { SHA256.hash(data: Data((common ?? id).utf8)).withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) } }
}

public enum MirrorError: Error { case noAccess, noList, unreadable }

/// L'app où les tâches sont recopiées.
@MainActor public protocol TodoMirror: AnyObject {
    /// Toutes les copies, `known` comprises où qu'on les ait rangées là-bas.
    func slips(known: [String]) async throws -> [Slip]
    /// Écrit une copie, et rend son nom. Une note vide laisse celle qui s'y trouve.
    func write(_ slip: Slip, note: String) throws -> String
    func erase(_ id: String) throws
}

/// L'adresse d'une tâche, écrite dans sa copie : un clic y ramène, et elle se reconnaît même si son nom a changé là-bas.
public enum TodoLink {
    static let start = "pli://tache/"
    /// Le nom de la tâche seul, comme l'écrivaient les anciennes versions.
    private static let bare = Pattern(#"pli://tache/([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})(?![0-9a-z_-])"#, .caseInsensitive)
    /// Le nom et tout le reste, serrés : dans Rappels, l'adresse se voit sous la tâche.
    private static let full = Pattern(#"pli://tache/([\w-]{30,})"#)
    public static func text(_ id: UUID) -> String { "pli://tache/\(id.uuidString)" }
    public static func find(_ text: String) -> UUID? { read(text)?.id ?? bare.first(text).flatMap { UUID(uuidString: $0[1]) } }

    static func trail(_ text: String) -> TodoTrail? { read(text)?.trail }
    static func text(_ id: UUID, _ trail: TodoTrail) -> String { trail.packed(id).map { "pli://tache/\($0)" } ?? text(id) }
    /// La même note, avec son adresse à jour. Ce que la personne y a écrit reste, et une adresse effacée ne revient pas.
    /// L'adresse d'une autre tâche ne se touche pas : deux appareils se la reprendraient sans fin.
    static func put(_ trail: TodoTrail, of todo: UUID? = nil, in note: String) -> String {
        guard let id = find(note), todo == nil || todo == id, let old = (read(note) == nil ? bare : full).first(note) else { return note }
        return note.replacingCharacters(in: old.range, with: text(id, trail))
    }
    /// La cadence suit l'adresse, « ?r=w1-5-900 » : une version qui ne la connaît pas la laisse en place.
    private static let turning = Pattern(#"(pli://tache/[\w-]{30,})(?:\?r=([\w-]*))?"#)
    static func cadence(_ note: String) -> Cadence? { turning.first(note).flatMap { Cadence(code: $0[2]) } }
    static func put(_ cadence: Cadence?, of todo: UUID, in note: String) -> String {
        guard find(note) == todo, let old = turning.first(note) else { return note }
        return note.replacingCharacters(in: old.range, with: old[1] + (cadence.map { "?r=\($0.code)" } ?? ""))
    }
    private static func read(_ text: String) -> (id: UUID, trail: TodoTrail)? { full.first(text).flatMap { TodoTrail.unpack($0[1]) } }
}

/// Ce qu'il faut à un autre appareil pour reprendre la tâche : son e-mail si elle en a un, l'heure de son retour, et si elle a été retirée.
struct TodoTrail: Hashable, Sendable {
    /// Une empreinte du compte, jamais son adresse.
    var box: UInt32
    /// Le sujet qui la demande, puis ceux qui reviennent avec lui. Vide : je l'ai écrite moi-même.
    var threads: [String]
    var message: String
    /// L'heure du retour, « 0930 » ; « 0930r » pour une relance.
    var at: String?
    /// Deux appareils la suivent : la retirer d'ici se dit à l'autre.
    var isShared = false
    /// À la seconde.
    var gone: Date?

    static func box(_ account: String) -> UInt32 { SHA256.hash(data: Data(account.lowercased().utf8)).prefix(4).reduce(0) { $0 << 8 | UInt32($1) } }

    init(_ todo: Todo, box: UInt32) { (self.box, threads, message, at) = (box, Array((todo.origin + (todo.reminder?.threads ?? [])).unique.prefix(4)), todo.message, todo.at) }
    /// Un rappel écrit à la main.
    init(box: UInt32, at: String?) { (self.box, threads, message, self.at) = (box, [], "", at) }

    private static let version: UInt8 = 1
    /// `nil` : des numéros qui ne sont pas ceux de Gmail.
    func packed(_ id: UUID) -> String? {
        var out = Data([Self.version])
        func add(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.bigEndian) { out.append(contentsOf: $0) } }
        withUnsafeBytes(of: id.uuid) { out.append(contentsOf: $0) }
        add(box)
        let time = at.flatMap { UInt16($0.prefix(4)) }, isFirst = message == threads.first, isFree = threads.isEmpty
        out.append((isShared ? 1 : 0) | (at?.hasSuffix("r") == true ? 2 : 0) | (time == nil ? 0 : 4) | (gone == nil ? 0 : 8) | (isFirst ? 16 : 0) | (isFree ? 32 : 0))
        if let time { add(time) }
        if let gone { add(UInt32(clamping: Int(gone.timeIntervalSince1970))) }
        for name in (isFirst || isFree ? [] : [message]) + threads {
            guard let number = UInt64(name, radix: 16), String(number, radix: 16) == name else { return nil }
            add(number)
        }
        return out.base64url
    }
    static func unpack(_ text: String) -> (id: UUID, trail: TodoTrail)? {
        guard let data = Data(base64url: text), data.first == version else { return nil }
        var rest = Array(data.dropFirst())
        func take(_ count: Int) -> UInt64? {
            guard rest.count >= count else { return nil }
            defer { rest.removeFirst(count) }
            return rest.prefix(count).reduce(0) { $0 << 8 | UInt64($1) }
        }
        guard rest.count >= 16 else { return nil }
        let id = rest.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
        rest.removeFirst(16)
        guard let box = take(4), let flags = take(1) else { return nil }
        var (at, gone): (String?, Date?) = (nil, nil)
        if flags & 4 != 0 { guard let time = take(2) else { return nil }; at = String(format: "%04d", Int(time)) + (flags & 2 != 0 ? "r" : "") }
        if flags & 8 != 0 { guard let seconds = take(4) else { return nil }; gone = Date(timeIntervalSince1970: Double(seconds)) }
        // Sans e-mail. Une version d'avant ne sait pas la lire, et la laisse tranquille.
        if flags & 32 != 0 { return rest.isEmpty ? (id, TodoTrail(box: UInt32(box), threads: [], message: "", at: at, isShared: flags & 1 != 0, gone: gone)) : nil }
        guard rest.count.isMultiple(of: 8) else { return nil }
        var names: [String] = []
        while let number = take(8) { names.append(String(number, radix: 16)) }
        let message = flags & 16 != 0 ? names.first : names.isEmpty ? nil : names.removeFirst()
        guard let message, !names.isEmpty else { return nil }
        return (id, TodoTrail(box: UInt32(box), threads: names, message: message, at: at, isShared: flags & 1 != 0, gone: gone))
    }
    private init(box: UInt32, threads: [String], message: String, at: String?, isShared: Bool, gone: Date?) { (self.box, self.threads, self.message, self.at, self.isShared, self.gone) = (box, threads, message, at, isShared, gone) }
}

extension Todo {
    /// Ce que les deux côtés doivent dire maintenant. Un champ changé ici l'emporte ; sinon c'est l'autre côté qui a pu changer.
    func matched(with there: Slip) -> Slip {
        var next = there
        (next.title, next.due, next.isDone) = (title, due, done != nil)
        guard let copy else { return next }
        let written = there.title.trimmed
        if title == copy.title, !written.isEmpty { next.title = written }
        if due == copy.due { next.due = there.due }
        if next.due != there.due { next.time = nil }
        if (done != nil) == copy.isDone { next.isDone = there.isDone }
        return next
    }
    /// L'heure du retour, telle qu'on l'écrit dans la copie. `nil` : son e-mail ne revient pas.
    var at: String? {
        guard let reminder else { return nil }
        let time = Calendar.current.dateComponents([.hour, .minute], from: reminder.due)
        return String(format: "%02d%02d", time.hour ?? 9, time.minute ?? 0) + (reminder.unlessAnswered ? "r" : "")
    }
    /// Le retour prévu, pour voir s'il change ici. L'heure écrite, elle, change aussi quand on voyage.
    var mark: String? { reminder.map { "\(Int($0.due.timeIntervalSince1970))\($0.unlessAnswered ? "r" : "")" } }
    /// L'heure choisie sur l'autre appareil. Déjà passée, elle ne ramène rien.
    mutating func set(at text: String, threads: [String], now: Date) {
        guard done == nil, let due, let time = Int(text.prefix(4)), time >= 0, time < 2400,
              let moment = Calendar.current.date(bySettingHour: time / 100, minute: time % 100, second: 0, of: due), moment > now else { return }
        var one = reminder ?? Reminder(id: id, threads: threads, known: [], made: now, due: moment, stays: true)
        // Déjà revenu, puis reporté là-bas : il repart pour ce moment-là.
        if one.landed { (one.landed, one.seen, one.made) = (false, false, now) }
        (one.due, one.unlessAnswered) = (moment, text.hasSuffix("r"))
        reminder = one
    }
}
