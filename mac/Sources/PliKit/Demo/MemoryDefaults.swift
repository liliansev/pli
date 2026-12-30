import Foundation

/// Des réglages gardés en mémoire, le temps d’une présentation ou d’un essai.
///
/// Un vrai domaine par essai laisse un fichier dans les préférences du Mac : au bout de milliers, macOS n'arrive plus à enregistrer celles des autres apps.
final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [String: Any] = [:], fallback: [String: Any] = [:]

    init() { super.init(suiteName: nil)! }

    override func object(forKey key: String) -> Any? { lock.withLock { kept[key] ?? fallback[key] } }
    override func set(_ value: Any?, forKey key: String) { lock.withLock { kept[key] = value } }
    override func removeObject(forKey key: String) { lock.withLock { kept[key] = nil } }
    override func register(defaults: [String: Any]) { lock.withLock { fallback.merge(defaults) { $1 } } }

    override func string(forKey key: String) -> String? { object(forKey: key) as? String }
    override func array(forKey key: String) -> [Any]? { object(forKey: key) as? [Any] }
    override func dictionary(forKey key: String) -> [String: Any]? { object(forKey: key) as? [String: Any] }
    override func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
    override func stringArray(forKey key: String) -> [String]? { object(forKey: key) as? [String] }
    override func integer(forKey key: String) -> Int { (object(forKey: key) as? NSNumber)?.intValue ?? 0 }
    override func double(forKey key: String) -> Double { (object(forKey: key) as? NSNumber)?.doubleValue ?? 0 }
    override func bool(forKey key: String) -> Bool { (object(forKey: key) as? NSNumber)?.boolValue ?? false }

    override func set(_ value: Int, forKey key: String) { set(value as Any?, forKey: key) }
    override func set(_ value: Double, forKey key: String) { set(value as Any?, forKey: key) }
    override func set(_ value: Bool, forKey key: String) { set(value as Any?, forKey: key) }
}
