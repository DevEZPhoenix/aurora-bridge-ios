import Foundation
import Security

enum PairingStore {
    private static func query(_ host: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "dev.wallpaperengine.wallpaper-pairing",
         kSecAttrAccount as String: host]
    }
    static func read(_ host: String) -> WallpaperPairing? {
        var q = query(host)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess, let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(WallpaperPairing.self, from: data)
    }
    static func save(_ pairing: WallpaperPairing, host: String) throws {
        let data = try JSONEncoder().encode(pairing)
        let q = query(host)
        let update = [kSecValueData as String: data]
        var status = SecItemUpdate(q as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = q
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw WallpaperError.invalid("Conectado, pero iOS no pudo guardar el emparejamiento (\(status)).") }
    }
    static func remove(_ host: String) throws {
        let status = SecItemDelete(query(host) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw WallpaperError.invalid("No se pudo olvidar el equipo.") }
    }
}
