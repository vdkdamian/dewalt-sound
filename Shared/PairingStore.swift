import DeWaltSoundKit
import Foundation
import Security

/// Keeps the remote access key next to the API token, one per server.
nonisolated enum PairingStore {
    private static func query(_ address: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.novem.DeWaltSound.remote",
         kSecAttrAccount as String: address,
         kSecUseDataProtectionKeychain as String: true]
    }

    static func read(_ address: String) -> RemotePairing? {
        var request = query(address)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(RemotePairing.self, from: data)
    }

    static func save(_ pairing: RemotePairing?, for address: String) throws {
        // The buttons of the Live Activity also need the key while the iPhone is locked.
        SecItemDelete(query(address) as CFDictionary)
        guard let pairing else { return }
        let fields: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(pairing),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemAdd(query(address).merging(fields) { _, value in value } as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}

extension RadioServer {
    /// A server with its saved token and remote access key.
    convenience init(saved address: String) throws {
        try self.init(address: address, token: TokenStore.read(address), remote: PairingStore.read(address))
    }
}
