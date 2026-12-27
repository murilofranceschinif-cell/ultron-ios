import Foundation
import Security
import UltronCore

/// As chaves e o pareamento ficam só no Keychain deste iPhone: fora de backups, do iCloud e dos registros.
enum Vault {
    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "O iPhone não deixou guardar a chave com segurança (erro \(status)). Nada foi salvo." }
    }

    private static let service = "ultron"

    private static func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name]
    }

    static func read(_ name: String) -> String? {
        var q = query(name)
        q[kSecReturnData] = true
        q[kSecMatchLimit] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    /// nil apaga.
    static func write(_ name: String, _ value: String?) throws {
        let q = query(name) as CFDictionary
        guard let value, !value.isEmpty else {
            let s = SecItemDelete(q)
            guard s == errSecSuccess || s == errSecItemNotFound else { throw Failure(status: s) }
            return
        }
        let new: [CFString: Any] = [kSecValueData: Data(value.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var s = SecItemUpdate(q, new as CFDictionary)
        if s == errSecItemNotFound {
            s = SecItemAdd(query(name).merging(new) { a, _ in a } as CFDictionary, nil)
        }
        guard s == errSecSuccess else { throw Failure(status: s) }
    }

    // MARK: -

    static func key(_ p: Provider) -> String? { read("key.\(p.rawValue)") }
    static func setKey(_ p: Provider, _ value: String?) throws { try write("key.\(p.rawValue)", value) }
    static func allKeys() -> [Provider: String] {
        Provider.allCases.reduce(into: [:]) { $0[$1] = key($1) }
    }

    static var pc: PCAddress? { read("pc").flatMap { try? JSONDecoder().decode(PCAddress.self, from: Data($0.utf8)) } }
    static func setPC(_ a: PCAddress?) throws {
        try write("pc", a.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) })
    }

    /// O Keychain sobrevive à remoção do app. Uma instalação nova começa limpa.
    static func forgetEverything() {
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
    }
}
