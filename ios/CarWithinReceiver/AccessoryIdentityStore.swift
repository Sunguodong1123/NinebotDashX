import Foundation
import Security

/// Validates a local identity before replacing the device-only Keychain record.
enum AccessoryIdentityStore {
    private static let service = "local.tds.carkit.mfi-identity"
    private static let chainAccount = "certificate-chain"
    private static let leafAccount = "leaf-certificate"
    private static let keyTag = Data("local.tds.carkit.mfi-identity.private-key".utf8)
    private static let maximumIdentityFileSize = 65_536

    private static var identityQuery: [CFString: Any] {
        dataQuery(account: "validated-identity")
    }

    static func load() throws -> AccessoryIdentity {
        var query = identityQuery
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            // Older builds stored these three pieces under separate Keychain accounts.
            let chain = try readData(account: chainAccount)
            let leaf = try readData(account: leafAccount)
            return try AccessoryIdentity(certificateChain: chain, leafCertificate: leaf, privateKey: readPrivateKey())
        }
        try requireSuccess(status)
        guard var bytes = result as? Data else { throw StoreError.invalidStoredIdentity }
        defer { bytes.resetBytes(in: 0..<bytes.count) }
        guard let record = try PropertyListSerialization.propertyList(from: bytes, options: [], format: nil) as? [String: Data],
              let chain = record["chain"], let leaf = record["leaf"], let key = record["key"] else {
            throw StoreError.invalidStoredIdentity
        }
        return try AccessoryIdentity(certificateChain: chain, leafCertificate: leaf, privateKeyX963: key)
    }

    static func importIdentity(from directory: URL) throws -> AccessoryIdentity {
        let chain = try readBounded(directory.appendingPathComponent("certificate.p7b"))
        let leaf = try readBounded(directory.appendingPathComponent("leaf.cer"))
        var key = try readBounded(directory.appendingPathComponent("private.x963"))
        defer { key.resetBytes(in: 0..<key.count) }

        let identity = try AccessoryIdentity(certificateChain: chain, leafCertificate: leaf, privateKeyX963: key)
        var archive = try PropertyListSerialization.data(
            fromPropertyList: ["chain": chain, "leaf": leaf, "key": key], format: .binary, options: 0)
        defer { archive.resetBytes(in: 0..<archive.count) }
        let attributes: [CFString: Any] = [
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData: archive
        ]
        let status = SecItemUpdate(identityQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = identityQuery.merging(attributes) { _, replacement in replacement }
            try requireSuccess(SecItemAdd(item as CFDictionary, nil))
        } else {
            try requireSuccess(status)
        }
        return identity
    }

    private static func readBounded(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize,
              size > 0, size <= maximumIdentityFileSize else {
            throw StoreError.invalidStagingFile(url.lastPathComponent)
        }
        let data = try Data(contentsOf: url, options: [.uncached])
        guard !data.isEmpty, data.count <= maximumIdentityFileSize else {
            throw StoreError.invalidStagingFile(url.lastPathComponent)
        }
        return data
    }

    private static func readPrivateKey() throws -> SecKey {
        var query = privateKeyQuery()
        query[kSecReturnRef] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        guard status != errSecItemNotFound else { throw StoreError.identityMissing }
        try requireSuccess(status)
        guard let key = value as! SecKey? else { throw StoreError.invalidStoredIdentity }
        return key
    }

    private static func readData(account: String) throws -> Data {
        var query = dataQuery(account: account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        guard status != errSecItemNotFound else { throw StoreError.identityMissing }
        try requireSuccess(status)
        guard let data = value as? Data else { throw StoreError.invalidStoredIdentity }
        return data
    }

    private static func privateKeyQuery() -> [CFString: Any] {
        [
            kSecClass: kSecClassKey,
            kSecAttrApplicationTag: keyTag,
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate
        ]
    }

    private static func dataQuery(account: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrSynchronizable: false
        ]
    }

    private static func requireSuccess(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw StoreError.keychain(status) }
    }

    private enum StoreError: LocalizedError {
        case identityMissing
        case invalidStagingFile(String)
        case invalidStoredIdentity
        case keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .identityMissing: return CWL("Keychain 中未存储 MFi 身份")
            case .invalidStagingFile(let name): return CWL("身份导入文件缺失或无效：{1}", [String(describing: name)])
            case .invalidStoredIdentity: return CWL("已存储的 MFi 身份无效")
            case .keychain(let status):
                return (SecCopyErrorMessageString(status, nil) as String?) ?? CWL("Keychain 错误 {1}", [String(describing: status)])
            }
        }
    }
}
