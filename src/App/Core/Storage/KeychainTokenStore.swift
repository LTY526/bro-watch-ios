import Foundation
import Security

protocol TokenStoring: Sendable {
    func readToken(for serverID: UUID) -> String?
    func saveToken(_ token: String, for serverID: UUID) throws
    func deleteToken(for serverID: UUID)
}

protocol KeychainBackend: Sendable {
    func copyMatching(_ query: [String: Any]) -> (OSStatus, AnyObject?)
    func add(_ attributes: [String: Any]) -> OSStatus
    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}

struct SecurityKeychainBackend: KeychainBackend {
    func copyMatching(_ query: [String: Any]) -> (OSStatus, AnyObject?) {
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result)
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        SecItemAdd(attributes as CFDictionary, nil)
    }

    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }
}

enum KeychainStoreError: Error, Equatable, LocalizedError, Sendable {
    case encodingFailed
    case saveFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            "Failed to encode authentication token."
        case .saveFailed(let status):
            "Could not save authentication token to Keychain (status \(status))."
        }
    }
}

final class KeychainTokenStore: TokenStoring, Sendable {
    private let service: String
    private let backend: any KeychainBackend

    init(
        service: String = "\(Bundle.main.bundleIdentifier ?? "local.bro-watch.ios").auth-token",
        backend: any KeychainBackend = SecurityKeychainBackend()
    ) {
        self.service = service
        self.backend = backend
    }

    func readToken(for serverID: UUID) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverID.uuidString,
            kSecAttrSynchronizable as String: false,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        let (status, result) = backend.copyMatching(query)
        guard status == errSecSuccess,
              let data = result as? Data,
              let token = String(data: data, encoding: .utf8),
              !token.isEmpty else {
            return nil
        }
        return token
    }

    func saveToken(_ token: String, for serverID: UUID) throws {
        guard let data = token.data(using: .utf8) else {
            throw KeychainStoreError.encodingFailed
        }

        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverID.uuidString,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String,
            kSecAttrSynchronizable as String: false,
            kSecValueData as String: data,
        ]

        let addStatus = backend.add(attributes)
        if addStatus == errSecSuccess {
            return
        }

        if addStatus == errSecDuplicateItem {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: serverID.uuidString,
                kSecAttrSynchronizable as String: false,
            ]
            let updates: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String,
            ]
            let updateStatus = backend.update(query, attributes: updates)
            guard updateStatus == errSecSuccess else {
                throw KeychainStoreError.saveFailed(updateStatus)
            }
            return
        }

        throw KeychainStoreError.saveFailed(addStatus)
    }

    func deleteToken(for serverID: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverID.uuidString,
            kSecAttrSynchronizable as String: false,
        ]
        _ = backend.delete(query)
    }
}

final class InMemoryTokenStore: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [UUID: String] = [:]

    func readToken(for serverID: UUID) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return tokens[serverID]
    }

    func saveToken(_ token: String, for serverID: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        tokens[serverID] = token
    }

    func deleteToken(for serverID: UUID) {
        lock.lock()
        defer { lock.unlock() }
        tokens.removeValue(forKey: serverID)
    }
}

enum TokenStoreFactory {
    static func makeDefault(environment: [String: String] = ProcessInfo.processInfo.environment) -> any TokenStoring {
        if environment["BRO_WATCH_TEST_STORE"] != nil {
            return InMemoryTokenStore()
        }
        return KeychainTokenStore()
    }
}
