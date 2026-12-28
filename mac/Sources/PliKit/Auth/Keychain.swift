import Foundation
import Security

/// L'accès à Gmail ne quitte jamais le Trousseau de ce Mac.
struct Keychain: Sendable {
    var service = (Bundle.main.bundleIdentifier ?? "app.pli.mac") + ".google"
    private let account = "acces"

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }
    func read() -> String? {
        var item: CFTypeRef?
        let search = query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    func write(_ value: String) throws {
        let data = Data(value.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            let item = query.merging([kSecValueData: data, kSecAttrLabel: "Pli : accès à Gmail", kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SignInError("Le Trousseau de \(Device.this) n’a pas accepté d’enregistrer l’accès.") }
    }
    func erase() { SecItemDelete(query as CFDictionary) }
}
