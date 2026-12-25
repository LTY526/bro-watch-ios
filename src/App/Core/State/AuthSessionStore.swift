import Foundation
import Observation

enum AuthRoute: Equatable {
    case bootstrapping
    case selectServer
    case setup(ServerProfile)
    case login(ServerProfile, notice: String?)
    case offlineRetry(ServerProfile, message: String)
    case authenticated(AuthUser, ServerProfile)
}

@MainActor
@Observable
final class AuthSessionStore {
    static let sessionExpiredNotice = "Your session expired. Please sign in again."
    static let credentialsUpdatedNotice = "Credentials updated — please sign in again."

    let apiClient: BroWatchAPIClient
    let registry: ServerRegistryStore
    @ObservationIgnored let tokenStore: any TokenStoring

    private(set) var route: AuthRoute = .bootstrapping
    private(set) var emailEnabled: Bool = true
    private(set) var isWorking: Bool = false
    private(set) var inlineError: String?
    private(set) var retryAfterSeconds: Int?
    private(set) var isRateLimited: Bool = false

    @ObservationIgnored var onWillSignOut: (@MainActor () -> Void)?
    @ObservationIgnored private var hasConfiguredHandler = false
    @ObservationIgnored private var pendingSelfCredentialUpdateServerID: UUID?

    init(
        apiClient: BroWatchAPIClient,
        registry: ServerRegistryStore,
        tokenStore: any TokenStoring
    ) {
        self.apiClient = apiClient
        self.registry = registry
        self.tokenStore = tokenStore
    }

    var activeToken: String? {
        guard let server = registry.activeServer else { return nil }
        return tokenStore.readToken(for: server.id)
    }

    func clearError() {
        inlineError = nil
        retryAfterSeconds = nil
        isRateLimited = false
    }

    func bootstrap() async {
        await configureSessionExpiredHandlerIfNeeded()
        clearError()

        guard let server = registry.activeServer else {
            route = .selectServer
            return
        }

        await validateSessionOrFallback(for: server)
    }

    func connectServer(rawURL: String, displayName: String?) async {
        await configureSessionExpiredHandlerIfNeeded()
        clearError()
        isWorking = true
        defer { isWorking = false }

        do {
            let probe = try await apiClient.probeServer(rawInput: rawURL)
            let profile = registry.upsert(
                baseURL: probe.resolvedBaseURL,
                displayName: displayName,
                lastConnectedAt: Date()
            )
            if probe.needsSetup {
                tokenStore.deleteToken(for: profile.id)
                route = .setup(profile)
            } else if tokenStore.readToken(for: profile.id) != nil {
                await validateSessionOrFallback(for: profile)
            } else {
                route = .login(profile, notice: nil)
            }
        } catch let error as APIError {
            inlineError = error.localizedDescription
            retryAfterSeconds = error.retryAfterSeconds
            isRateLimited = error.httpStatusCode == 429
        } catch {
            inlineError = error.localizedDescription
        }
    }

    func switchServer(to server: ServerProfile) async {
        await configureSessionExpiredHandlerIfNeeded()
        clearError()
        registry.select(serverID: server.id)
        await validateSessionOrFallback(for: server)
    }

    func removeServer(_ server: ServerProfile) {
        tokenStore.deleteToken(for: server.id)
        let wasActive = registry.activeServerID == server.id
        registry.remove(serverID: server.id)
        if wasActive {
            clearError()
            emailEnabled = true
            route = .selectServer
        }
    }

    func changeServer() {
        clearError()
        emailEnabled = true
        route = .selectServer
    }

    func submitSetup(username: String, password: String) async {
        guard case .setup(let server) = route else { return }
        await configureSessionExpiredHandlerIfNeeded()
        clearError()

        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUsername.isEmpty, !password.isEmpty else {
            inlineError = "Enter both a username and password."
            return
        }

        isWorking = true
        defer { isWorking = false }

        do {
            let response = try await apiClient.setup(
                baseURL: server.baseURL,
                username: trimmedUsername,
                password: password
            )
            guard registry.activeServerID == server.id else { return }
            try tokenStore.saveToken(response.token, for: server.id)
            registry.markConnected(serverID: server.id)
            emailEnabled = response.emailEnabled
            let refreshedServer = registry.activeServer ?? server
            route = .authenticated(response.user, refreshedServer)
        } catch let error as APIError {
            guard registry.activeServerID == server.id else { return }
            if case .http(let statusCode, _, _, _, _) = error, statusCode == 409 {
                route = .login(server, notice: "Setup has already been completed. Please sign in.")
                return
            }
            inlineError = error.localizedDescription
            retryAfterSeconds = error.retryAfterSeconds
            isRateLimited = error.httpStatusCode == 429
        } catch {
            guard registry.activeServerID == server.id else { return }
            inlineError = error.localizedDescription
        }
    }

    func submitLogin(username: String, password: String) async {
        guard case .login(let server, _) = route else { return }
        await configureSessionExpiredHandlerIfNeeded()
        clearError()

        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUsername.isEmpty, !password.isEmpty else {
            inlineError = "Enter both your username and password."
            return
        }

        isWorking = true
        defer { isWorking = false }

        do {
            let response = try await apiClient.login(
                baseURL: server.baseURL,
                username: trimmedUsername,
                password: password
            )
            guard registry.activeServerID == server.id else { return }
            try tokenStore.saveToken(response.token, for: server.id)
            registry.markConnected(serverID: server.id)
            emailEnabled = response.emailEnabled
            let refreshedServer = registry.activeServer ?? server
            route = .authenticated(response.user, refreshedServer)
        } catch let error as APIError {
            guard registry.activeServerID == server.id else { return }
            inlineError = error.localizedDescription
            retryAfterSeconds = error.retryAfterSeconds
            isRateLimited = error.httpStatusCode == 429
        } catch {
            guard registry.activeServerID == server.id else { return }
            inlineError = error.localizedDescription
        }
    }

    func retryOfflineSession() async {
        guard case .offlineRetry(let server, _) = route else { return }
        await validateSessionOrFallback(for: server)
    }

    func signOut() async {
        clearError()
        onWillSignOut?()

        let currentServer: ServerProfile? = switch route {
        case .authenticated(_, let server): server
        case .offlineRetry(let server, _): server
        case .login(let server, _): server
        case .setup(let server): server
        case .bootstrapping, .selectServer: registry.activeServer
        }

        guard let server = currentServer else {
            route = .selectServer
            return
        }

        isWorking = true
        defer { isWorking = false }

        if let token = tokenStore.readToken(for: server.id) {
            _ = try? await apiClient.logout(baseURL: server.baseURL, token: token, serverID: server.id)
        }
        tokenStore.deleteToken(for: server.id)
        emailEnabled = true
        route = .login(server, notice: nil)
    }

    func beginSelfCredentialUpdate(for serverID: UUID) {
        pendingSelfCredentialUpdateServerID = serverID
    }

    func cancelSelfCredentialUpdate(for serverID: UUID) {
        if pendingSelfCredentialUpdateServerID == serverID {
            pendingSelfCredentialUpdateServerID = nil
        }
    }

    func completeSelfCredentialUpdate(for serverID: UUID) {
        if pendingSelfCredentialUpdateServerID == serverID {
            pendingSelfCredentialUpdateServerID = nil
        }
        guard registry.activeServerID == serverID,
              let server = registry.activeServer else {
            return
        }
        tokenStore.deleteToken(for: serverID)
        clearError()
        emailEnabled = true
        route = .login(server, notice: Self.credentialsUpdatedNotice)
    }

    func handleSessionExpired(for serverID: UUID) {
        guard registry.activeServerID == serverID,
              let server = registry.activeServer else {
            return
        }
        if pendingSelfCredentialUpdateServerID == serverID {
            completeSelfCredentialUpdate(for: serverID)
            return
        }
        if case .login(let existingServer, let existingNotice) = route,
           existingServer.id == serverID,
           existingNotice == Self.credentialsUpdatedNotice {
            tokenStore.deleteToken(for: serverID)
            return
        }
        tokenStore.deleteToken(for: serverID)
        clearError()
        emailEnabled = true
        route = .login(server, notice: Self.sessionExpiredNotice)
    }

    // MARK: - Private Helpers

    private func configureSessionExpiredHandlerIfNeeded() async {
        guard !hasConfiguredHandler else { return }
        hasConfiguredHandler = true
        await apiClient.setSessionExpiredHandler { [weak self] expiredServerID in
            await MainActor.run {
                self?.handleSessionExpired(for: expiredServerID)
            }
        }
    }

    private func validateSessionOrFallback(for server: ServerProfile) async {
        isWorking = true
        defer { isWorking = false }

        let existingToken = tokenStore.readToken(for: server.id)

        do {
            let status = try await apiClient.fetchAuthStatus(baseURL: server.baseURL)
            guard registry.activeServerID == server.id else { return }
            if status.needsSetup {
                tokenStore.deleteToken(for: server.id)
                route = .setup(server)
                return
            }
        } catch let error as APIError {
            guard registry.activeServerID == server.id else { return }
            if error.isTransientOfflineOrServerError {
                route = .offlineRetry(server, message: error.localizedDescription)
                return
            }
            if existingToken == nil {
                route = .offlineRetry(server, message: error.localizedDescription)
                return
            }
        } catch {
            guard registry.activeServerID == server.id else { return }
            route = .offlineRetry(server, message: error.localizedDescription)
            return
        }

        guard let token = existingToken else {
            route = .login(server, notice: nil)
            return
        }

        do {
            let meResponse = try await apiClient.fetchMeSession(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                notifySessionExpired: false
            )
            guard registry.activeServerID == server.id else { return }
            registry.markConnected(serverID: server.id)
            emailEnabled = meResponse.emailEnabled
            let updatedServer = registry.activeServer ?? server
            route = .authenticated(meResponse.user, updatedServer)
        } catch let error as APIError {
            guard registry.activeServerID == server.id else { return }
            if error.isGenuineSessionExpired {
                tokenStore.deleteToken(for: server.id)
                route = .login(server, notice: Self.sessionExpiredNotice)
            } else {
                route = .offlineRetry(server, message: error.localizedDescription)
            }
        } catch {
            guard registry.activeServerID == server.id else { return }
            route = .offlineRetry(server, message: error.localizedDescription)
        }
    }
}
