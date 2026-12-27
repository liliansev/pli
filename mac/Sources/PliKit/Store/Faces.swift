import CoreGraphics
import CryptoKit
import Foundation
import Observation

/// Les vraies images des avatars : la photo de profil des gens, le logo des entreprises.
/// Gardées sur ce Mac, elles s'affichent sans attendre. Tout s'efface à la déconnexion.
@MainActor @Observable public final class Faces {
    public static let shared = Faces(root: .cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "pli.essais", directoryHint: .isDirectory).appending(path: "Visages", directoryHint: .isDirectory))

    /// Ce qu'on sait des photos du carnet Google.
    public enum Reading: Equatable { case idle, running, ready(Int), failed(String) }
    public private(set) var reading = Reading.idle

    /// L'image d'une adresse ou d'un site. Chaque avatar ne suit que la sienne : une photo qui arrive ne redessine pas toute la liste.
    @Observable final class Slot {
        var image: CGImage?
        @ObservationIgnored var asked = 0
    }
    /// Où sont les photos, et ce qu'on a déjà cherché en vain.
    private struct Notes: Codable {
        var photos: [String: URL] = [:]
        var readAt: Date?
        var misses: [String: Date] = [:]
    }

    @ObservationIgnored public var preferences: Preferences?
    @ObservationIgnored private let root: URL
    @ObservationIgnored private let google: URLSession
    @ObservationIgnored private let fetcher: FaceFetcher
    @ObservationIgnored private var people: PeopleAPI?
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

    init(root: URL, web: @autoclosure () -> URLSessionConfiguration = .ephemeral) {
        (self.root, google, fetcher) = (root, URLSession(configuration: web()), FaceFetcher(web()))
    }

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

    /// La photo d'abord : une entreprise qui a la sienne chez Google l'a choisie.
    public func image(_ person: Address, isService: Bool) -> CGImage? {
        guard let preferences else { return nil }
        if preferences.usesPhotos, let photo = slot(person.email.lowercased()).image { return photo }
        guard preferences.showsLogos, let site = firm(person, isService: isService) else { return nil }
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
        if slot.image == nil || isOld(key, file) { Task { await fetch(key) } }
        return slot
    }
    /// Un logo se redemande au bout de deux mois. Une photo change d'adresse quand elle change : le carnet le dit.
    private func isOld(_ key: String, _ file: URL) -> Bool {
        guard !key.contains("@"), let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return false }
        return Date().timeIntervalSince(date) > 60 * Self.day
    }

    /* --- Aller les chercher --- */

    private func fetch(_ key: String) async {
        let isPhoto = key.contains("@")
        guard isLive, !underway.contains(key), let preferences, isPhoto ? preferences.usesPhotos : preferences.showsLogos else { return }
        if let until = notes.misses[key], until > Date() { return }
        let source = notes.photos[key]
        if isPhoto, source == nil { return }
        let asked = era
        underway.insert(key)
        let find = if let source, isPhoto { await fetcher.photo(source) } else { await fetcher.logo(key) }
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
            try Portrait.file(image, isLogo: !key.contains("@"))?.write(to: url(key), options: .atomic)
        } catch { NSLog("Pli : image d’avatar non gardée (%@)", error.localizedDescription) }
    }

    /// Relit le carnet Google, pour les photos nouvelles ou changées.
    public func readContacts() async {
        guard isLive, let people, preferences?.usesPhotos == true, reading != .running else { return }
        let asked = era
        reading = .running
        do {
            let photos = try await people.photos(me: me)
            guard asked == era else { return }
            for (email, old) in notes.photos where photos[email] != old {
                try? FileManager.default.removeItem(at: url(email))
                slots[email]?.image = nil
            }
            for email in photos.keys where photos[email] != notes.photos[email] { notes.misses[email] = nil }
            notes.photos = photos
            notes.readAt = Date()
            save()
            reading = .ready(photos.count)
            for key in slots.keys where slots[key]?.image == nil && photos[key] != nil { Task { await fetch(key) } }
        } catch {
            guard asked == era else { return }
            reading = .failed(explain(error))
            // L'accord a été retiré chez Google : les réglages proposent de le redonner.
            if error as? PeopleError == .refused { preferences?.allowsPhotos = false }
        }
    }

    /// Le battement de l'app : le carnet une fois par jour, et ce qui attendait le réseau.
    func beat() async {
        guard isLive, nextTry < Date() else { return }
        nextTry = Date().addingTimeInterval(60)
        let late = Array(waiting.prefix(40))
        waiting.subtract(late)
        for key in late { Task { await fetch(key) } }
        if let read = notes.readAt, Date().timeIntervalSince(read) < Self.day { return }
        // Une panne chez Google ne se redemande pas toutes les minutes.
        if case .failed = reading { nextTry = Date().addingTimeInterval(3600) }
        await readContacts()
    }

    /// L'interrupteur vient de changer : les images déjà affichées suivent seules, les autres se demandent.
    public func refresh() {
        for key in slots.keys where slots[key]?.image == nil { Task { await fetch(key) } }
    }

    /* --- Du premier affichage à la déconnexion --- */

    /// `tokens` : rien dans la démo, qui reste sans réseau.
    func open(_ me: String, tokens: (any TokenSource)?) {
        if self.me == me, isLive == (tokens != nil) { return }
        self.me = me
        isLive = tokens != nil
        people = tokens.map { PeopleAPI(tokens: $0, session: google) }
        notes = (try? JSONDecoder().decode(Notes.self, from: Data(contentsOf: root.appending(path: "notes.json")))) ?? Notes()
        reading = notes.readAt == nil ? .idle : .ready(notes.photos.count)
        nextTry = .distantPast
        refresh()
    }
    func close() {
        era += 1
        isLive = false
        people = nil
        underway = []
        waiting = []
        if reading == .running { reading = .idle }
    }
    func erase() {
        close()
        (notes, me, reading) = (Notes(), "", .idle)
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
        } catch { NSLog("Pli : liste des photos non gardée (%@)", error.localizedDescription) }
    }

    #if DEBUG
    /// Pose une image comme si elle venait d'arriver, pour les essais.
    public func put(_ data: Data, for key: String) -> Bool {
        guard let image = key.contains("@") ? Portrait.photo(data) : Portrait.logo(data)?.image else { return false }
        _ = slot(key)
        keep(image, key)
        return true
    }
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
