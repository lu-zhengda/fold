import CryptoKit
import Foundation
import Security

enum HistoryError: LocalizedError {
    case inUse
    case missingKey
    case keychain(OSStatus)
    case damaged
    case missingIndex
    case locked

    var errorDescription: String? {
        switch self {
        case .inUse: "Another copy of Fold is using this history. Quit it and try again."
        case .missingKey: "The encryption key is missing. Restore the original login keychain to open this history."
        case .keychain: "Fold can’t access its encryption key. Unlock your login keychain and try again."
        case .damaged: "Fold couldn’t verify the encrypted history. Check the original keychain and history files."
        case .missingIndex: "The history index is missing. Your clip files have been left in place."
        case .locked: "Unlock this private clip to continue."
        }
    }
}

protocol HistoryKeyProvider {
    func key(create: Bool) throws -> SymmetricKey
}

/// Fold's Developer ID and local ad hoc builds use the login keychain without a provisioning profile.
struct HistoryKeychain: HistoryKeyProvider {
    var service = "local.fold.clipboard.encryption"
    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "history-v1",
            kSecAttrSynchronizable as String: false
        ]
    }

    func key(create: Bool) throws -> SymmetricKey {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecSuccess {
            guard let bytes = result as? Data, bytes.count == 32 else { throw HistoryError.missingKey }
            return SymmetricKey(data: bytes)
        }
        guard status == errSecItemNotFound else { throw HistoryError.keychain(status) }
        guard create else { throw HistoryError.missingKey }

        var record = query
        record[kSecAttrLabel as String] = "Fold encrypted clipboard history"
        record[kSecValueData as String] = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        let added = SecItemAdd(record as CFDictionary, nil)
        guard added == errSecSuccess || added == errSecDuplicateItem else { throw HistoryError.keychain(added) }
        return try key(create: false)
    }
}

/// Each file is independently authenticated. A payload can only open at its original storage ID.
struct HistoryCipher {
    private static let header = Data("Fold.v1\n".utf8)
    let key: SymmetricKey

    static func isSealed(_ bytes: Data) -> Bool { bytes.starts(with: header) }

    func seal(_ value: some Encodable, name: String) throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let plain = try encoder.encode(value)
        let box = try AES.GCM.seal(plain, using: key, authenticating: Self.header + Data(name.utf8))
        guard let combined = box.combined else { throw HistoryError.damaged }
        return Self.header + combined
    }

    func open<T: Decodable>(_ type: T.Type, data: Data, name: String) throws -> T {
        guard Self.isSealed(data) else { throw HistoryError.damaged }
        do {
            let box = try AES.GCM.SealedBox(combined: data.dropFirst(Self.header.count))
            let plain = try AES.GCM.open(box, using: key, authenticating: Self.header + Data(name.utf8))
            return try PropertyListDecoder().decode(type, from: plain)
        } catch {
            throw HistoryError.damaged
        }
    }

    func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try open(type, data: Data(contentsOf: url), name: url.lastPathComponent)
    }

    func write(_ value: some Encodable, to url: URL) throws {
        try seal(value, name: url.lastPathComponent).write(to: url, options: .atomic)
    }
}
