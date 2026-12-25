import Foundation
import XCTest
@testable import BroWatch

@MainActor
final class AuthSessionStoreTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.setHandler(nil)
        super.tearDown()
    }

    private func makeStack() -> (AuthSessionStore, ServerRegistryStore, InMemoryTokenStore, BroWatchAPIClient) {
        let registry = ServerRegistryStore(defaults: nil)
        let tokenStore = InMemoryTokenStore()
        let apiClient = BroWatchAPIClient(protocolClasses: [StubURLProtocol.self])
        let store = AuthSessionStore(apiClient: apiClient, registry: registry, tokenStore: tokenStore)
        return (store, registry, tokenStore, apiClient)
    }

    func testColdLaunchPreservesTokenOnOfflineAnd5xx() async throws {
        let (store, registry, tokenStore, _) = makeStack()
        let server = registry.upsert(baseURL: "https://watch.example.com", displayName: "Home")
        try tokenStore.saveToken("valid-token", for: server.id)

        StubURLProtocol.setHandler { _ in
            throw URLError(.timedOut)
        }
        await store.bootstrap()
        if case .offlineRetry(let active, _) = store.route {
            XCTAssertEqual(active.id, server.id)
        } else {
            XCTFail("Expected offlineRetry, got \(store.route)")
        }
        XCTAssertEqual(tokenStore.readToken(for: server.id), "valid-token")

        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(url: request.url!, status: 503, body: #"{"error":"Service unavailable"}"#)
        }
        await store.retryOfflineSession()
        if case .offlineRetry = store.route {
            XCTAssertEqual(tokenStore.readToken(for: server.id), "valid-token")
        } else {
            XCTFail("Expected offlineRetry on 503, got \(store.route)")
        }
    }

    func testColdLaunchGenuine401ClearsTokenAndOpensLogin() async throws {
        let (store, registry, tokenStore, _) = makeStack()
        let server = registry.upsert(baseURL: "https://watch.example.com", displayName: "Home")
        try tokenStore.saveToken("expired-token", for: server.id)

        StubURLProtocol.setHandler { request in
            let url = request.url!
            if url.path == "/api/auth/status" {
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":false}"#)
            }
            return StubURLProtocol.jsonResponse(url: url, status: 401, body: #"{"error":"Authentication required"}"#)
        }
        await store.bootstrap()
        if case .login(let active, let notice) = store.route {
            XCTAssertEqual(active.id, server.id)
            XCTAssertNotNil(notice)
        } else {
            XCTFail("Expected login on genuine 401, got \(store.route)")
        }
        XCTAssertNil(tokenStore.readToken(for: server.id))
    }

    func testLoginStoresMobileBearerTokenAndSignOutCallsLogoutAndClearsKeychain() async throws {
        let (store, _, tokenStore, _) = makeStack()
        let sawLogoutBearer = XCTestExpectation(description: "Logout called with Bearer token")

        StubURLProtocol.setHandler { request in
            let url = request.url!
            switch url.path {
            case "/api/info":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"app":"bro-watch","version":"0.2.0","apiVersion":1}"#)
            case "/api/auth/status":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":false}"#)
            case "/api/auth/login":
                let body = StubURLProtocol.readBody(from: request)
                XCTAssertTrue(body.contains(#""clientType":"mobile""#))
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":1,"username":"admin","role":"admin"},"token":"mobile-tok-1","expiresAt":1800000000000}"#
                )
            case "/api/auth/logout":
                if request.value(forHTTPHeaderField: "Authorization") == "Bearer mobile-tok-1" {
                    sawLogoutBearer.fulfill()
                }
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"ok":true}"#)
            default:
                throw URLError(.badURL)
            }
        }

        await store.connectServer(rawURL: "https://watch.example.com", displayName: "Home")
        guard case .login(let server, _) = store.route else {
            return XCTFail("Expected login route")
        }

        await store.submitLogin(username: "admin", password: "password123")
        guard case .authenticated(let user, let authedServer) = store.route else {
            return XCTFail("Expected authenticated route")
        }
        XCTAssertEqual(user, AuthUser(id: 1, username: "admin", role: .admin))
        XCTAssertEqual(authedServer.id, server.id)
        XCTAssertEqual(tokenStore.readToken(for: server.id), "mobile-tok-1")

        await store.signOut()
        await fulfillment(of: [sawLogoutBearer], timeout: 2)
        XCTAssertNil(tokenStore.readToken(for: server.id))
        if case .login(let afterLogoutServer, _) = store.route {
            XCTAssertEqual(afterLogoutServer.id, server.id)
        } else {
            XCTFail("Expected login after signOut")
        }
    }

    func testMultiServerSwitchingIsolatesTokensAndIgnoresStale401() async throws {
        let (store, registry, tokenStore, _) = makeStack()
        let serverA = registry.upsert(baseURL: "https://a.example.com", displayName: "Server A")
        let serverB = registry.upsert(baseURL: "https://b.example.com", displayName: "Server B")
        try tokenStore.saveToken("token-A", for: serverA.id)
        try tokenStore.saveToken("token-B", for: serverB.id)

        StubURLProtocol.setHandler { request in
            let url = request.url!
            if url.path == "/api/auth/status" {
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":false}"#)
            }
            if url.host == "a.example.com" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer token-A")
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":10,"username":"alice","role":"user"}}"#
                )
            }
            if url.host == "b.example.com" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer token-B")
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":20,"username":"bob","role":"admin"}}"#
                )
            }
            throw URLError(.badURL)
        }

        await store.switchServer(to: serverA)
        guard case .authenticated(let userA, let activeA) = store.route else {
            return XCTFail("Expected authenticated on server A")
        }
        XCTAssertEqual(userA.username, "alice")
        XCTAssertEqual(activeA.id, serverA.id)

        await store.switchServer(to: serverB)
        guard case .authenticated(let userB, let activeB) = store.route else {
            return XCTFail("Expected authenticated on server B")
        }
        XCTAssertEqual(userB.username, "bob")
        XCTAssertEqual(activeB.id, serverB.id)

        // Stale 401 callback for serverA must NOT log out serverB or delete serverB's token
        store.handleSessionExpired(for: serverA.id)
        if case .authenticated(let stillUserB, let stillActiveB) = store.route {
            XCTAssertEqual(stillUserB.username, "bob")
            XCTAssertEqual(stillActiveB.id, serverB.id)
        } else {
            XCTFail("Stale 401 for server A should not affect active server B")
        }
        XCTAssertEqual(tokenStore.readToken(for: serverB.id), "token-B")
    }

    func testSetupFlowStoresTokenAndHandles409AlreadyCompleted() async throws {
        let (store, _, tokenStore, _) = makeStack()

        StubURLProtocol.setHandler { request in
            let url = request.url!
            switch url.path {
            case "/api/info":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"app":"bro-watch","version":"0.2.0","apiVersion":1}"#)
            case "/api/auth/status":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":true}"#)
            case "/api/auth/setup":
                let body = StubURLProtocol.readBody(from: request)
                XCTAssertTrue(body.contains(#""clientType":"mobile""#))
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 201,
                    body: #"{"user":{"id":1,"username":"founder","role":"admin"},"token":"setup-tok","expiresAt":1800000000000}"#
                )
            default:
                throw URLError(.badURL)
            }
        }

        await store.connectServer(rawURL: "https://new.example.com", displayName: "New Server")
        guard case .setup(let server) = store.route else {
            return XCTFail("Expected setup route")
        }

        await store.submitSetup(username: "founder", password: "password123")
        guard case .authenticated(let user, _) = store.route else {
            return XCTFail("Expected authenticated after setup")
        }
        XCTAssertEqual(user.username, "founder")
        XCTAssertEqual(tokenStore.readToken(for: server.id), "setup-tok")

        // Now test 409 setup conflict routing cleanly to login
        let (store2, _, _, _) = makeStack()
        StubURLProtocol.setHandler { request in
            let url = request.url!
            switch url.path {
            case "/api/info":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"app":"bro-watch","version":"0.2.0","apiVersion":1}"#)
            case "/api/auth/status":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":true}"#)
            case "/api/auth/setup":
                return StubURLProtocol.jsonResponse(url: url, status: 409, body: #"{"error":"Setup has already been completed"}"#)
            default:
                throw URLError(.badURL)
            }
        }
        await store2.connectServer(rawURL: "https://race.example.com", displayName: nil)
        await store2.submitSetup(username: "founder", password: "password123")
        if case .login(_, let notice) = store2.route {
            XCTAssertNotNil(notice)
        } else {
            XCTFail("Expected login route on 409 setup conflict")
        }
    }

    func testLoginWrongPasswordAndRateLimitFeedback() async {
        let (store, _, _, _) = makeStack()
        StubURLProtocol.setHandler { request in
            let url = request.url!
            switch url.path {
            case "/api/info":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"app":"bro-watch","version":"0.2.0","apiVersion":1}"#)
            case "/api/auth/status":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":false}"#)
            case "/api/auth/login":
                return StubURLProtocol.jsonResponse(url: url, status: 401, body: #"{"error":"Invalid username or password"}"#)
            default:
                throw URLError(.badURL)
            }
        }

        await store.connectServer(rawURL: "https://watch.example.com", displayName: nil)
        await store.submitLogin(username: "alice", password: "wrong")
        if case .login = store.route {
            XCTAssertEqual(store.inlineError, "Invalid username or password")
        } else {
            XCTFail("Expected to stay on login after wrong password")
        }

        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(
                url: request.url!,
                status: 429,
                headers: ["Retry-After": "45"],
                body: #"{"error":"Too many requests. Please try again later."}"#
            )
        }
        await store.submitLogin(username: "alice", password: "wrong")
        XCTAssertTrue(store.isRateLimited)
        XCTAssertEqual(store.retryAfterSeconds, 45)
        XCTAssertTrue(store.inlineError?.contains("45 seconds") == true)
    }

    func testColdLaunchMissingTokenKeepsServerAndRemoveServerDeletesToken() async throws {
        let (store, registry, tokenStore, _) = makeStack()
        let server = registry.upsert(baseURL: "https://watch.example.com", displayName: "Home")

        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(url: request.url!, status: 200, body: #"{"needsSetup":false}"#)
        }
        await store.bootstrap()
        if case .login(let active, _) = store.route {
            XCTAssertEqual(active.id, server.id)
        } else {
            XCTFail("Expected login when token missing")
        }

        try tokenStore.saveToken("tok", for: server.id)
        store.removeServer(server)
        XCTAssertNil(tokenStore.readToken(for: server.id))
        XCTAssertTrue(registry.servers.isEmpty)
        XCTAssertEqual(store.route, .selectServer)
    }

    func testBootstrapWithTokenChecksAuthStatusFirstAndRoutesToSetupWhenNeedsSetup() async throws {
        let (store, registry, tokenStore, _) = makeStack()
        let server = registry.upsert(baseURL: "https://reset.example.com", displayName: "Reset")
        try tokenStore.saveToken("stale-token", for: server.id)

        let paths = AuthTestLockedArray<String>()
        StubURLProtocol.setHandler { request in
            let url = request.url!
            paths.append(url.path)
            if url.path == "/api/auth/status" {
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":true}"#)
            }
            XCTFail("Should not call \(url.path) when needsSetup is true")
            return StubURLProtocol.jsonResponse(url: url, status: 500, body: #"{"error":"Unexpected"}"#)
        }

        await store.bootstrap()
        XCTAssertEqual(store.route, .setup(server))
        XCTAssertNil(tokenStore.readToken(for: server.id))
        XCTAssertEqual(paths.items, ["/api/auth/status"])
    }

    func testSignOutInvokesWillSignOutBeforeAwaitingLogout() async throws {
        let (store, registry, tokenStore, _) = makeStack()
        let server = registry.upsert(baseURL: "https://watch.example.com", displayName: "Home")
        try tokenStore.saveToken("live-tok", for: server.id)

        let events = AuthTestLockedArray<String>()
        store.onWillSignOut = {
            events.append("willSignOut")
        }

        StubURLProtocol.setHandler { request in
            let url = request.url!
            if url.path == "/api/auth/status" {
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":false}"#)
            }
            if url.path == "/api/auth/me" {
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":1,"username":"admin","role":"admin"}}"#
                )
            }
            if url.path == "/api/auth/logout" {
                events.append("logoutRequest")
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"ok":true}"#)
            }
            throw URLError(.badURL)
        }

        await store.bootstrap()
        guard case .authenticated = store.route else {
            return XCTFail("Expected authenticated")
        }

        await store.signOut()
        XCTAssertEqual(events.items, ["willSignOut", "logoutRequest"])
        XCTAssertNil(tokenStore.readToken(for: server.id))
    }

    func testConnectServerReusesExistingKeychainTokenAndNoTokenBootstrapHandlesOffline() async throws {
        let (store, registry, tokenStore, _) = makeStack()
        let existing = registry.upsert(baseURL: "https://watch.example.com", displayName: "Home")
        try tokenStore.saveToken("saved-token", for: existing.id)

        StubURLProtocol.setHandler { request in
            let url = request.url!
            switch url.path {
            case "/api/info":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"app":"bro-watch","version":"0.2.0","apiVersion":1}"#)
            case "/api/auth/status":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":false}"#)
            case "/api/auth/me":
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer saved-token")
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"user":{"id":2,"username":"alex","role":"user"}}"#)
            default:
                throw URLError(.badURL)
            }
        }

        await store.connectServer(rawURL: "https://watch.example.com", displayName: "Home")
        if case .authenticated(let user, _) = store.route {
            XCTAssertEqual(user.username, "alex")
        } else {
            XCTFail("Expected reconnect with existing token to authenticate, got \(store.route)")
        }

        // Expired token on connectServer clears stale token and falls back cleanly to login
        try tokenStore.saveToken("expired-reconnect-token", for: existing.id)
        StubURLProtocol.setHandler { request in
            let url = request.url!
            switch url.path {
            case "/api/info":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"app":"bro-watch","version":"0.2.0","apiVersion":1}"#)
            case "/api/auth/status":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":false}"#)
            case "/api/auth/me":
                return StubURLProtocol.jsonResponse(url: url, status: 401, body: #"{"error":"Authentication required"}"#)
            default:
                throw URLError(.badURL)
            }
        }
        await store.connectServer(rawURL: "https://watch.example.com", displayName: "Home")
        if case .login(let active, let notice) = store.route {
            XCTAssertEqual(active.id, existing.id)
            XCTAssertNotNil(notice)
            XCTAssertNil(tokenStore.readToken(for: existing.id))
        } else {
            XCTFail("Expected login fallback when reconnect token is expired, got \(store.route)")
        }

        // No-token bootstrap routes to offlineRetry on network/5xx errors
        let (store2, registry2, _, _) = makeStack()
        let offlineServer = registry2.upsert(baseURL: "https://down.example.com", displayName: "Down")
        StubURLProtocol.setHandler { _ in
            throw URLError(.notConnectedToInternet)
        }
        await store2.bootstrap()
        if case .offlineRetry(let active, _) = store2.route {
            XCTAssertEqual(active.id, offlineServer.id)
        } else {
            XCTFail("Expected offlineRetry on no-token network error, got \(store2.route)")
        }

        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(url: request.url!, status: 503, body: #"{"error":"Unavailable"}"#)
        }
        await store2.retryOfflineSession()
        if case .offlineRetry(let active, _) = store2.route {
            XCTAssertEqual(active.id, offlineServer.id)
        } else {
            XCTFail("Expected offlineRetry on no-token 503 error, got \(store2.route)")
        }
    }

    func testSetupFormValidatorAndRateLimitFlag() {
        XCTAssertNotNil(AuthFormValidator.validateSetup(username: "a", password: "password123", confirmPassword: "password123"))
        XCTAssertNotNil(AuthFormValidator.validateSetup(username: "bad user!", password: "password123", confirmPassword: "password123"))
        XCTAssertNotNil(AuthFormValidator.validateSetup(username: String(repeating: "a", count: 65), password: "password123", confirmPassword: "password123"))
        XCTAssertNotNil(AuthFormValidator.validateSetup(username: "admin_1.2-3", password: "short", confirmPassword: "short"))
        let tooLongPassword = String(repeating: "x", count: 1025)
        XCTAssertNotNil(AuthFormValidator.validateSetup(username: "admin_1.2-3", password: tooLongPassword, confirmPassword: tooLongPassword))
        XCTAssertNotNil(AuthFormValidator.validateSetup(username: "admin_1.2-3", password: "password123", confirmPassword: "otherpassword"))
        XCTAssertNil(AuthFormValidator.validateSetup(username: "admin_1.2-3", password: "password123", confirmPassword: "password123"))
    }

    func testEmailEnabledHydratedFromLoginSetupBootstrapAndResetOnSignOut() async throws {
        let (store, registry, tokenStore, _) = makeStack()
        let profile = registry.upsert(baseURL: "https://watch.example.com", displayName: "Home")

        // 1. Bootstrap via GET /api/auth/me hydrates emailEnabled: false
        try tokenStore.saveToken("tok-boot", for: profile.id)
        StubURLProtocol.setHandler { request in
            let url = request.url!
            switch url.path {
            case "/api/auth/status":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":false}"#)
            case "/api/auth/me":
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":2,"username":"alex","role":"user"},"emailEnabled":false}"#
                )
            case "/api/auth/logout":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"ok":true}"#)
            case "/api/auth/login":
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":2,"username":"alex","role":"user"},"emailEnabled":false,"token":"tok-login","expiresAt":1800000000000}"#
                )
            default:
                return StubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
        }

        await store.bootstrap()
        XCTAssertFalse(store.emailEnabled)

        // 2. Sign out resets emailEnabled back to default true
        await store.signOut()
        XCTAssertTrue(store.emailEnabled)

        // 3. Login hydrates emailEnabled: false again
        await store.submitLogin(username: "alex", password: "password123")
        XCTAssertFalse(store.emailEnabled)

        // 4. Setup hydrates emailEnabled: false
        tokenStore.deleteToken(for: profile.id)
        StubURLProtocol.setHandler { request in
            let url = request.url!
            switch url.path {
            case "/api/auth/status":
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":true}"#)
            case "/api/auth/setup":
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 201,
                    body: #"{"user":{"id":1,"username":"admin","role":"admin"},"emailEnabled":false,"token":"tok-setup","expiresAt":1800000000000}"#
                )
            default:
                return StubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
        }
        await store.bootstrap()
        await store.submitSetup(username: "admin", password: "password123")
        XCTAssertFalse(store.emailEnabled)
    }
}

private final class AuthTestLockedArray<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [T] = []

    var items: [T] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ value: T) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }
}
