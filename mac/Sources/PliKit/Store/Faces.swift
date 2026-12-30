import CoreGraphics
import CryptoKit
import Foundation
import Observation

/// Les vraies images des avatars : le logo des entreprises.
/// Gardées sur ce Mac, elles s'affichent sans attendre. Tout s'efface à la déconnexion.
@MainActor @Observable public final class Faces {
    public static let shared = Faces(root: .cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "pli.essais", directoryHint: .isDirectory).appending(path: "Visages", directoryHint: .isDirectory))

    /// L'image d'un site. Chaque avatar ne suit que la sienne : un logo qui arrive ne redessine pas toute la liste.
    @Observable final class Slot {
        var image: CGImage?
        @ObservationIgnored var asked = 0
    }
    /// Ce qu'on a déjà cherché en vain, et quand le redemander.
    private struct Notes: Codable {
        var misses: [String: Date] = [:]
        /// La façon de chercher, et depuis quand. Une image trouvée avec l'ancienne reste montrée, le temps d'être redemandée.
        var method: Int?
        var since: Date?
    }

    @ObservationIgnored public var preferences: Preferences?
    @ObservationIgnored private let root: URL
    @ObservationIgnored private let fetcher: FaceFetcher
    @ObservationIgnored private var me = ""
    /// Faux dans la démo, qui ne va jamais sur le réseau.
    @ObservationIgnored private var isLive = false
    /// Change à chaque compte : une image demandée pour le précédent n'arrive nulle part.
    @ObservationIgnored private var era = 0
    @ObservationIgnored private var notes = Notes()
    @ObservationIgnored private var slots: [String: Slot] = [:]
    @ObservationIgnored private var sites: [String: String?] = [:]
    @ObservationIgnored private var underway: Set<String> = []
    /// À redemander quand le réseau revient.
    @ObservationIgnored private var waiting: Set<String> = []
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var nextTry = Date.distantPast

    private static let day: TimeInterval = 86_400
    private static let room = 320
    /// 2 : le logo officiel d'une marque passe avant l'icône de son site.
    private static let method = 2

    init(root: URL, fetcher: FaceFetcher = FaceFetcher()) { (self.root, self.fetcher) = (root, fetcher) }

    /* --- Ce que montrent les avatars --- */

    /// Le site de l'entreprise qui écrit, si c'en est une.
    public func firm(_ person: Address, isService: Bool) -> String? {
        let key = "\(isService)\n\(person.name)\n\(person.email)"
        if let known = sites[key] { return known }
        if sites.count > 4000 { sites = [:] }
        let site = Logo.firm(person, isService: isService)
        sites[key] = .some(site)
        return site
    }

    public func image(_ person: Address, isService: Bool) -> CGImage? {
        guard let preferences, preferences.showsLogos, let site = firm(person, isService: isService) else { return nil }
        return slot(site).image
    }

    /// Lue sur le disque dans l'instant : l'image est là dès le premier affichage, sans passer par les initiales.
    private func slot(_ key: String) -> Slot {
        turn += 1
        if let known = slots[key] {
            known.asked = turn
            return known
        }
        if slots.count >= Self.room {
            for old in slots.sorted(by: { $0.value.asked < $1.value.asked }).prefix(Self.room / 3) { slots[old.key] = nil }
        }
        let slot = Slot()
        slot.asked = turn
        slots[key] = slot
        let file = url(key)
        if !key.isEmpty, let data = try? Data(contentsOf: file) { slot.image = Portrait.read(data) }
        if slot.image == nil || isOld(file) { Task { await fetch(key) } }
        return slot
    }
    /// Un logo se redemande au bout de deux mois.
    private func isOld(_ file: URL) -> Bool {
        guard let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return false }
        return Date().timeIntervalSince(date) > 60 * Self.day || date < notes.since ?? .distantPast
    }

    /* --- Aller les chercher --- */

    private func fetch(_ key: String) async {
        guard isLive, !underway.contains(key), preferences?.showsLogos == true else { return }
        if let until = notes.misses[key], until > Date() { return }
        let asked = era
        underway.insert(key)
        let find = await fetcher.logo(key)
        guard asked == era else { return }
        underway.remove(key)
        switch find {
        case .found(let image): keep(image, key)
        case .nothing(let days):
            notes.misses[key] = Date().addingTimeInterval(Double(days) * Self.day)
            save()
        case .offline: waiting.insert(key)
        }
    }
    private func keep(_ image: CGImage, _ key: String) {
        waiting.remove(key)
        if notes.misses.removeValue(forKey: key) != nil { save() }
        slots[key]?.image = image
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try Portrait.file(image)?.write(to: url(key), options: .atomic)
        } catch { NSLog("Pli : image d’avatar non gardée (%@)", error.localizedDescription) }
    }

    /// Le battement de l'app : ce qui attendait le réseau.
    func beat() {
        guard isLive, nextTry < Date() else { return }
        nextTry = Date().addingTimeInterval(60)
        let late = Array(waiting.prefix(40))
        waiting.subtract(late)
        for key in late { Task { await fetch(key) } }
    }

    /// L'interrupteur vient de changer : les images déjà affichées suivent seules, les autres se demandent.
    public func refresh() {
        for key in slots.keys where slots[key]?.image == nil { Task { await fetch(key) } }
    }

    /* --- Du premier affichage à la déconnexion --- */

    /// `isLive` : faux dans la démo, qui reste sans réseau.
    func open(_ me: String, isLive: Bool) {
        if self.me == me, self.isLive == isLive { return }
        (self.me, self.isLive) = (me, isLive)
        notes = (try? JSONDecoder().decode(Notes.self, from: Data(contentsOf: root.appending(path: "notes.json")))) ?? Notes()
        nextTry = .distantPast
        if isLive, notes.method != Self.method {
            notes = Notes(method: Self.method, since: Date())
            save()
            for key in slots.keys { Task { await fetch(key) } }
        } else { refresh() }
    }
    func close() {
        era += 1
        isLive = false
        underway = []
        waiting = []
    }
    func erase() {
        close()
        (notes, me) = (Notes(), "")
        for slot in slots.values { slot.image = nil }
        slots = [:]
        sites = [:]
        try? FileManager.default.removeItem(at: root)
    }

    /// Le nom du fichier ne dit pas de qui il s'agit.
    private func url(_ key: String) -> URL {
        root.appending(path: SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined())
    }
    private func save() {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try JSONEncoder().encode(notes).write(to: root.appending(path: "notes.json"), options: .atomic)
        } catch { NSLog("Pli : liste des logos non gardée (%@)", error.localizedDescription) }
    }

    #if DEBUG
    /// Le logo d'un vrai site public, montré à la place de celui d'une adresse de la démo.
    public func borrow(_ site: String, for key: String) async -> String {
        switch await fetcher.logo(site) {
        case .found(let image): _ = slot(key); keep(image, key); return "logo"
        case .nothing(let days): return "rien (\(days) j)"
        case .offline: return "hors connexion"
        }
    }
    #endif
}
