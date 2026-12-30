import Foundation

/// Personnes, entreprises et échanges entièrement fictifs : les mêmes que la démo du site.
struct Seed: Decodable, Sendable {
    struct File: Decodable, Sendable { var name: String; var mime: String; var file: String?; var pdf: String?; var cid: String? }
    struct Mail: Decodable, Sendable {
        var from: Address?
        var to: [Address]?
        var cc: [Address]?
        /// Minutes avant maintenant.
        var ago: Double
        var text: String
        var html: String?
        var files: [File]?
        var labels: [String]?
        var headers: [String: String]?
        /// Position dans le fil du message visé par une réaction.
        var reactionTo: Int?
        var emoji: String?
    }
    struct Thread: Decodable, Sendable { var subject: String; var labels: [String]?; var messages: [Mail] }
    struct Draft: Decodable, Sendable { var to: [Address]; var subject: String; var text: String; var ago: Double }
    struct Label: Decodable, Sendable { var id: String; var name: String; var color: LabelColor? }

    var me: Address
    var labels: [Label]
    var threads: [Thread]
    var drafts: [Draft]
    var replies: [String]

    static func data(_ name: String) -> Data {
        // Ces fichiers sont livrés avec l'app : leur absence serait une app mal assemblée.
        try! Data(contentsOf: Resources.bundle.url(forResource: "files", withExtension: nil)!.appending(path: name))
    }
    /// Complément réservé aux apps de présentation. Le premier jeu reste intact,
    /// y compris l’ordre qui donne leurs identifiants aux messages d’origine.
    private struct Presentation: Decodable {
        let threads: [Thread]
        let drafts: [Draft]
    }

    static func load(presentation: Bool = false) -> Seed {
        var seed = try! JSONDecoder().decode(Seed.self, from: data("seed.json"))
        if presentation {
            let extra = try! JSONDecoder().decode(Presentation.self, from: data("presentation.json"))
            seed.threads += extra.threads
            seed.drafts += extra.drafts
            return seed
        }
        #if DEBUG
        // « -graine chemin » : des échanges fictifs de plus, pour essayer un cas que la démo n'a pas.
        if let path = UserDefaults.standard.string(forKey: "graine"), let more = try? JSONDecoder().decode([Thread].self, from: Data(contentsOf: URL(filePath: path))) { seed.threads += more }
        // « -brouillons 200 » : autant de brouillons fictifs, pour essayer une longue liste.
        let people = ["Karine Évrard", "David Leroy", "Inès Moreau", "Paul Garnier", "Nadia Belkacem", "Tom Riva"], about = ["Compte rendu de mardi", "Devis à relire", "Photos du chantier", "Une idée pour juin", "Planning de la semaine"]
        for i in 0..<max(0, UserDefaults.standard.integer(forKey: "brouillons")) {
            seed.drafts.insert(Draft(to: [Address(name: people[i % people.count], email: "b\(i)@brouillon.example")], subject: "\(about[i % about.count]) (\(i + 1))", text: "Bonjour, voici où j’en suis pour l’instant.", ago: 2000 + Double(i) * 700), at: 0)
        }
        #endif
        return seed
    }
}

enum Resources {
    /// Dans l'app assemblée, les ressources sont dans « Contents/Resources » ; en ligne de commande, à côté du programme.
    static let bundle: Bundle = Bundle.main.url(forResource: "Pli_PliKit", withExtension: "bundle").flatMap(Bundle.init(url:)) ?? .module
}
