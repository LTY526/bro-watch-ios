import Foundation
import Observation

struct ServerProfile: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var name: String
    var baseURL: String
    var lastConnectedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        baseURL: String,
        lastConnectedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.lastConnectedAt = lastConnectedAt
    }
}

@MainActor
@Observable
final class ServerRegistryStore {
    static let profilesKey = "browatch.servers.profiles"
    static let activeServerIDKey = "browatch.servers.activeID"

    @ObservationIgnored private let defaults: UserDefaults?

    private(set) var servers: [ServerProfile]
    private(set) var activeServerID: UUID?

    var activeServer: ServerProfile? {
        guard let activeServerID else { return nil }
        return servers.first { $0.id == activeServerID }
    }

    convenience init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let isTest = environment["BRO_WATCH_TEST_STORE"] != nil
        self.init(defaults: isTest ? nil : .standard)
    }

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: Self.profilesKey),
           let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data) {
            self.servers = decoded
        } else {
            self.servers = []
        }

        if let rawID = defaults?.string(forKey: Self.activeServerIDKey),
           let parsedID = UUID(uuidString: rawID),
           self.servers.contains(where: { $0.id == parsedID }) {
            self.activeServerID = parsedID
        } else {
            self.activeServerID = nil
        }
    }

    @discardableResult
    func upsert(
        baseURL: String,
        displayName: String? = nil,
        lastConnectedAt: Date? = Date()
    ) -> ServerProfile {
        let normalizedKey = baseURL.lowercased()
        let cleanedName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let index = servers.firstIndex(where: { $0.baseURL.lowercased() == normalizedKey }) {
            var existing = servers[index]
            existing.baseURL = baseURL
            if let cleanedName, !cleanedName.isEmpty {
                existing.name = cleanedName
            }
            if let lastConnectedAt {
                existing.lastConnectedAt = lastConnectedAt
            }
            servers[index] = existing
            activeServerID = existing.id
            persist()
            return existing
        }

        let resolvedName: String
        if let cleanedName, !cleanedName.isEmpty {
            resolvedName = cleanedName
        } else {
            resolvedName = URLNormalizer.defaultDisplayName(forNormalizedBaseURL: baseURL)
        }

        let profile = ServerProfile(
            name: resolvedName,
            baseURL: baseURL,
            lastConnectedAt: lastConnectedAt
        )
        servers.insert(profile, at: 0)
        activeServerID = profile.id
        persist()
        return profile
    }

    func select(serverID: UUID?) {
        if let serverID, servers.contains(where: { $0.id == serverID }) {
            activeServerID = serverID
        } else if serverID == nil {
            activeServerID = nil
        }
        persist()
    }

    func markConnected(serverID: UUID, at date: Date = Date()) {
        guard let index = servers.firstIndex(where: { $0.id == serverID }) else { return }
        servers[index].lastConnectedAt = date
        persist()
    }

    func remove(serverID: UUID) {
        servers.removeAll { $0.id == serverID }
        if activeServerID == serverID {
            activeServerID = nil
        }
        persist()
    }

    private func persist() {
        guard let defaults else { return }
        if let encoded = try? JSONEncoder().encode(servers) {
            defaults.set(encoded, forKey: Self.profilesKey)
        }
        if let activeServerID {
            defaults.set(activeServerID.uuidString, forKey: Self.activeServerIDKey)
        } else {
            defaults.removeObject(forKey: Self.activeServerIDKey)
        }
    }
}
