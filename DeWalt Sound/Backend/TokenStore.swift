import Foundation
import Security

enum TokenStore {
    private static func query(_ address: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.novem.DeWaltSound.server",
         kSecAttrAccount as String: address,
         kSecUseDataProtectionKeychain as String: true]
    }

    static func read(_ address: String) -> String {
        var request = query(address)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ token: String, for address: String) throws {
        if token.isEmpty && read(address).isEmpty { return }
        let request = query(address)
        let fields: [String: Any] = [kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = token.isEmpty ? SecItemDelete(request as CFDictionary)
            : SecItemUpdate(request as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            if token.isEmpty { return }
            status = SecItemAdd(request.merging(fields) { _, value in value } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}
