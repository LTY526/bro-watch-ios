import Foundation
import Security
import XCTest
@testable import BroWatch

private final class MockKeychainBackend: KeychainBackend, @unchecked Sendable {
    private let lock = NSLock()
    var storedItems: [String: Data] = [:]
    var lastAddedAttributes: [String: Any]?
    var lastReadQuery: [String: Any]?
    var forcedReadStatus: OSStatus?

    func copyMatching(_ query: [String: Any]) -> (OSStatus, AnyObject?) {
        lock.lock()
        defer { lock.unlock() }
        lastReadQuery = query
        if let forcedReadStatus {
            return (forcedReadStatus, nil)
        }
        guard let account = query[kSecAttrAccount as String] as? String,
              let data = storedItems[account] else {
            return (errSecItemNotFound, nil)
        }
        return (errSecSuccess, data as CFData)
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        lastAddedAttributes = attributes
        guard let account = attributes[kSecAttrAccount as String] as? String,
              let data = attributes[kSecValueData as String] as? Data else {
            return errSecParam
        }
        if storedItems[account] != nil {
            return errSecDuplicateItem
        }
        storedItems[account] = data
        return errSecSuccess
    }

    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard let account = query[kSecAttrAccount as String] as? String,
              storedItems[account] != nil,
              let data = attributes[kSecValueData as String] as? Data else {
            return errSecItemNotFound
        }
        storedItems[account] = data
        return errSecSuccess
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard let account = query[kSecAttrAccount as String] as? String else {
            return errSecParam
        }
        let existed = storedItems.removeValue(forKey: account) != nil
        return existed ? errSecSuccess : errSecItemNotFound
    }
}

final class KeychainAndRegistryTests: XCTestCase {
    func testKeychainTokenStoreUsesExpectedAccessibilityAndNoSync() throws {
        let backend = MockKeychainBackend()
        let store = KeychainTokenStore(service: "local.bro-watch.ios.test", backend: backend)
        let serverA = UUID()
        let serverB = UUID()

        try store.saveToken("token-alpha", for: serverA)
        XCTAssertEqual(store.readToken(for: serverA), "token-alpha")
        XCTAssertNil(store.readToken(for: serverB))

        let added = try XCTUnwrap(backend.lastAddedAttributes)
        XCTAssertEqual(
            added[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        )
        XCTAssertEqual(added[kSecAttrSynchronizable as String] as? Bool, false)

        // Update existing token
        try store.saveToken("token-alpha-v2", for: serverA)
        XCTAssertEqual(store.readToken(for: serverA), "token-alpha-v2")

        // Delete removes only target server
        try store.saveToken("token-beta", for: serverB)
        store.deleteToken(for: serverA)
        XCTAssertNil(store.readToken(for: serverA))
        XCTAssertEqual(store.readToken(for: serverB), "token-beta")
    }

    func testKeychainTokenStoreGracefullyFallsBackToNilWhenUnreadable() throws {
        let backend = MockKeychainBackend()
        let store = KeychainTokenStore(service: "local.bro-watch.ios.test", backend: backend)
        let serverID = UUID()

        try store.saveToken("secret-token", for: serverID)
        backend.forcedReadStatus = errSecInteractionNotAllowed
        XCTAssertNil(store.readToken(for: serverID))

        backend.forcedReadStatus = errSecAuthFailed
        XCTAssertNil(store.readToken(for: serverID))
    }

    func testTokenStoreFactoryIsolatesUnderTestStoreEnv() throws {
        let store = TokenStoreFactory.makeDefault(environment: ["BRO_WATCH_TEST_STORE": "1"])
        XCTAssertTrue(store is InMemoryTokenStore)
        let id = UUID()
        try store.saveToken("ephemeral-token", for: id)
        XCTAssertEqual(store.readToken(for: id), "ephemeral-token")
    }

    @MainActor
    func testServerRegistryStorePersistsSwitchesAndRemovesServers() {
        let suiteName = "browatch.tests.registry.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let registry = ServerRegistryStore(defaults: defaults)
        let home = registry.upsert(baseURL: "http://192.168.1.50:8080", displayName: "Home NAS")
        let remote = registry.upsert(baseURL: "https://watch.example.com", displayName: nil)

        XCTAssertEqual(registry.servers.count, 2)
        XCTAssertEqual(remote.name, "watch.example.com")
        XCTAssertEqual(registry.activeServerID, remote.id)

        registry.select(serverID: home.id)
        XCTAssertEqual(registry.activeServer?.id, home.id)

        // Reload from UserDefaults
        let reloaded = ServerRegistryStore(defaults: defaults)
        XCTAssertEqual(reloaded.servers.count, 2)
        XCTAssertEqual(reloaded.activeServerID, home.id)

        // Upserting existing URL updates instead of duplicating
        let updated = reloaded.upsert(baseURL: "http://192.168.1.50:8080", displayName: "Unraid")
        XCTAssertEqual(updated.id, home.id)
        XCTAssertEqual(reloaded.servers.count, 2)
        XCTAssertEqual(reloaded.activeServer?.name, "Unraid")

        // Removing active server clears activeServerID
        reloaded.remove(serverID: home.id)
        XCTAssertNil(reloaded.activeServerID)
        XCTAssertEqual(reloaded.servers.count, 1)
    }
}
