import Foundation
import Security

enum CarPlayWiFiPasswords {
    private static let service = "app.ninebotdash.carplay.wifi"

    private static var items: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrSynchronizable as String: false]
    }

    private static func item(_ ssid: String) -> [String: Any] {
        var query = items
        query[kSecAttrAccount as String] = ssid
        return query
    }

    static func networks() throws -> [String] {
        var query = items
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        try check(status)
        guard let entries = result as? [[String: Any]] else { throw error(errSecDecode) }
        return entries.compactMap { $0[kSecAttrAccount as String] as? String }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func password(for ssid: String) throws -> String? {
        var query = item(ssid)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data, let password = String(data: data, encoding: .utf8) else {
            throw error(errSecDecode)
        }
        return password
    }

    static func remember(_ password: String, for ssid: String) throws {
        let query = item(ssid)
        let attributes: [String: Any] = [
            kSecValueData as String: Data(password.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let newItem = query.merging(attributes) { _, new in new }
            try check(SecItemAdd(newItem as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    static func remove(_ ssid: String) throws {
        let status = SecItemDelete(item(ssid) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw error(status) }
    }

    private static func error(_ status: OSStatus) -> NSError {
        NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
}
