import Foundation
import XCTest
@testable import BroWatch

private final class LockedRecorder<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ initial: Value) {
        self.value = initial
    }

    func withLock<R>(_ body: (inout Value) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }

    var snapshot: Value {
        withLock { $0 }
    }
}

@MainActor
final class AdminUsersAndOutboxTests: XCTestCase {
    private let server = ServerProfile(name: "Home", baseURL: "https://watch.example.com")

    override func tearDown() {
        StubURLProtocol.setHandler(nil)
        super.tearDown()
    }

    private func makeAPIClient() -> BroWatchAPIClient {
        BroWatchAPIClient(protocolClasses: [StubURLProtocol.self])
    }

    // MARK: - User Validation & Guards

    func testUserValidationAndDeleteGuards() {
        XCTAssertNil(UserAdminUtils.validateUsername("alice_01.dev-2"))
        XCTAssertNotNil(UserAdminUtils.validateUsername("a"))
        XCTAssertNotNil(UserAdminUtils.validateUsername("bad user!"))

        XCTAssertNil(UserAdminUtils.validatePassword("12345678"))
        XCTAssertNil(UserAdminUtils.validatePassword(String(repeating: "x", count: 1024)))
        XCTAssertNotNil(UserAdminUtils.validatePassword("short"))
        XCTAssertNotNil(UserAdminUtils.validatePassword(String(repeating: "x", count: 1025)))

        let admin1 = UserDTO(id: 1, username: "admin", role: .admin, createdAt: 1000, updatedAt: 1000, credits: nil)
        let user2 = UserDTO(id: 2, username: "alex", role: .user, createdAt: 1000, updatedAt: 1000, credits: nil)
        let admin3 = UserDTO(id: 3, username: "ops", role: .admin, createdAt: 1000, updatedAt: 1000, credits: nil)

        XCTAssertFalse(UserAdminUtils.canDeleteUser(admin1, currentUserID: 1, allUsers: [admin1, user2]))
        XCTAssertEqual(
            UserAdminUtils.deleteDisabledReason(admin1, currentUserID: 1, allUsers: [admin1, user2]),
            "Cannot delete your own account"
        )
        XCTAssertTrue(UserAdminUtils.canDeleteUser(user2, currentUserID: 1, allUsers: [admin1, user2]))
        XCTAssertTrue(UserAdminUtils.canDeleteUser(admin3, currentUserID: 1, allUsers: [admin1, admin3]))
        XCTAssertFalse(UserAdminUtils.canDeleteUser(admin3, currentUserID: 99, allUsers: [admin3, user2]))
        XCTAssertEqual(
            UserAdminUtils.deleteDisabledReason(admin3, currentUserID: 99, allUsers: [admin3, user2]),
            "Cannot delete the sole remaining admin"
        )
    }

    func testCreditAdjustmentAndOverrideValidation() {
        switch UserAdminUtils.validateCreditAdjustment("+5", currentBalance: 3) {
        case .success(let value):
            XCTAssertEqual(value.delta, 5)
            XCTAssertEqual(value.nextBalance, 8)
        case .failure(let error):
            XCTFail("Unexpected error: \(error)")
        }

        switch UserAdminUtils.validateCreditAdjustment("-5", currentBalance: 3) {
        case .success:
            XCTFail("Should reject negative resulting balance")
        case .failure(let error):
            XCTAssertTrue(error.localizedDescription.contains("exceeds current balance"))
        }

        if case .success = UserAdminUtils.validateCreditAdjustment("0", currentBalance: 5) {
            XCTFail("Should reject zero adjustment")
        }

        switch UserAdminUtils.validateDailyAllowanceOverride("   ") {
        case .success(let value):
            XCTAssertNil(value)
        case .failure(let error):
            XCTFail("Unexpected error: \(error)")
        }

        switch UserAdminUtils.validateDailyAllowanceOverride("25") {
        case .success(let value):
            XCTAssertEqual(value, 25)
        case .failure(let error):
            XCTFail("Unexpected error: \(error)")
        }

        if case .success = UserAdminUtils.validateDailyAllowanceOverride("1001") {
            XCTFail("Should reject > 1000")
        }
    }

    func testUpdateUserCreditsPayloadExplicitlyEncodesNull() throws {
        let clearData = try JSONEncoder().encode(UpdateUserCreditsPayload(dailyAllowanceOverride: nil))
        let clearObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: clearData) as? [String: Any])
        XCTAssertTrue(clearObj.keys.contains("dailyAllowanceOverride"))
        XCTAssertTrue(clearObj["dailyAllowanceOverride"] is NSNull)

        let setData = try JSONEncoder().encode(UpdateUserCreditsPayload(dailyAllowanceOverride: 12))
        let setObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: setData) as? [String: Any])
        XCTAssertEqual(setObj["dailyAllowanceOverride"] as? Int, 12)
    }

    // MARK: - Users & Credits API

    func testUsersCRUDAndCreditsAPIs() async throws {
        let apiClient = makeAPIClient()
        let recordedCalls = LockedRecorder<[(method: String, path: String, body: String)]>([])

        StubURLProtocol.setHandler { request in
            let url = request.url!
            let method = request.httpMethod ?? "GET"
            let body = StubURLProtocol.readBody(from: request)
            recordedCalls.withLock { $0.append((method, url.path, body)) }

            switch (method, url.path) {
            case ("GET", "/api/users"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"users":[{"id":1,"username":"admin","role":"admin","createdAt":1700000000000,"updatedAt":1700000000000,"credits":{"enabled":true,"unlimited":true,"balance":null,"dailyAllowance":null,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":null,"nextRefillAt":null}},{"id":2,"username":"alex","role":"user","createdAt":1700000001000,"updatedAt":1700000001000,"credits":{"enabled":true,"unlimited":false,"balance":4,"dailyAllowance":5,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":"2026-12-25","nextRefillAt":1700086400000}}]}"#
                )
            case ("POST", "/api/users"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 201,
                    body: #"{"user":{"id":3,"username":"sam","role":"user","createdAt":1700000002000,"updatedAt":1700000002000}}"#
                )
            case ("PATCH", "/api/users/3"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":3,"username":"sam","role":"admin","createdAt":1700000002000,"updatedAt":1700000003000}}"#
                )
            case ("DELETE", "/api/users/3"):
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"ok":true}"#)
            case ("GET", "/api/users/2/credits"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"enabled":true,"unlimited":false,"balance":4,"dailyAllowance":5,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":"2026-12-25","nextRefillAt":1700086400000,"user":{"id":2,"username":"alex","role":"user"},"entries":[{"id":10,"userId":2,"delta":-1,"balanceAfter":4,"reason":"request_spend","requestId":42,"actorUserId":null,"actorUsername":null,"note":"Dune","createdAt":1700000100000}],"pagination":{"page":1,"pageSize":20,"total":1,"totalPages":1}}"#
                )
            case ("POST", "/api/users/2/credits/adjust"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"creditSummary":{"enabled":true,"unlimited":false,"balance":9,"dailyAllowance":5,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":"2026-12-25","nextRefillAt":1700086400000},"entry":{"id":11,"userId":2,"delta":5,"balanceAfter":9,"reason":"admin_adjust","requestId":null,"actorUserId":1,"actorUsername":"admin","note":"Bonus","createdAt":1700000200000}}"#
                )
            case ("PATCH", "/api/users/2/credits"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"creditSummary":{"enabled":true,"unlimited":false,"balance":9,"dailyAllowance":5,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":"2026-12-25","nextRefillAt":1700086400000}}"#
                )
            default:
                return StubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
        }

        let listed = try await apiClient.fetchUsers(baseURL: server.baseURL, token: "tok", serverID: server.id)
        XCTAssertEqual(listed.users.count, 2)

        let created = try await apiClient.createUser(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: CreateUserPayload(username: "sam", password: "password123", role: .user)
        )
        XCTAssertEqual(created.user.username, "sam")

        let updated = try await apiClient.updateUser(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            id: 3,
            payload: UpdateUserPayload(role: .admin, password: nil)
        )
        XCTAssertEqual(updated.user.role, .admin)

        let deleted = try await apiClient.deleteUser(baseURL: server.baseURL, token: "tok", serverID: server.id, id: 3)
        XCTAssertTrue(deleted.ok)

        let credits = try await apiClient.fetchUserCredits(baseURL: server.baseURL, token: "tok", serverID: server.id, userId: 2)
        XCTAssertEqual(credits.user.username, "alex")
        XCTAssertEqual(credits.entries.count, 1)

        let adjusted = try await apiClient.adjustUserCredits(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            userId: 2,
            payload: AdjustUserCreditsPayload(delta: 5, note: "Bonus")
        )
        XCTAssertEqual(adjusted.creditSummary.balance, 9)

        let overrideCleared = try await apiClient.updateUserCredits(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            userId: 2,
            payload: UpdateUserCreditsPayload(dailyAllowanceOverride: nil)
        )
        XCTAssertNil(overrideCleared.creditSummary.dailyAllowanceOverride)

        let patchCreditsBody = recordedCalls.snapshot.last?.body ?? ""
        XCTAssertTrue(patchCreditsBody.contains(#""dailyAllowanceOverride":null"#))
    }

    // MARK: - Admin Self-Revocation Coordination

    func testAdminSelfRevocationNoticeNotOverwrittenByRacingSessionExpiry() throws {
        let registry = ServerRegistryStore(defaults: nil)
        let tokenStore = InMemoryTokenStore()
        let apiClient = makeAPIClient()
        let session = AuthSessionStore(apiClient: apiClient, registry: registry, tokenStore: tokenStore)

        let savedServer = registry.upsert(baseURL: "https://watch.example.com", displayName: "Home")
        try tokenStore.saveToken("admin-token", for: savedServer.id)

        // Case 1: Racing 401/SSE disconnect arrives BEFORE PATCH completes
        session.beginSelfCredentialUpdate(for: savedServer.id)
        session.handleSessionExpired(for: savedServer.id)
        XCTAssertNil(tokenStore.readToken(for: savedServer.id))
        if case .login(let loginServer, let notice) = session.route {
            XCTAssertEqual(loginServer.id, savedServer.id)
            XCTAssertEqual(notice, AuthSessionStore.credentialsUpdatedNotice)
        } else {
            XCTFail("Expected login route with credentialsUpdatedNotice, got \(session.route)")
        }

        // Case 2: Subsequent racing 401 after completeSelfCredentialUpdate must NOT overwrite notice
        session.completeSelfCredentialUpdate(for: savedServer.id)
        session.handleSessionExpired(for: savedServer.id)
        if case .login(_, let notice) = session.route {
            XCTAssertEqual(notice, AuthSessionStore.credentialsUpdatedNotice)
        } else {
            XCTFail("Expected login route to keep credentialsUpdatedNotice, got \(session.route)")
        }
    }

    // MARK: - Connection Tests & Jellyfin Libraries

    func testConnectionTestEndpointsAndJellyfinLibraries() async throws {
        let apiClient = makeAPIClient()
        let methods = LockedRecorder<[String]>([])

        StubURLProtocol.setHandler { request in
            let url = request.url!
            let method = request.httpMethod ?? "GET"
            methods.withLock { $0.append("\(method) \(url.path)") }

            switch (method, url.path) {
            case ("POST", "/api/settings/test-aiostreams"):
                let body = StubURLProtocol.readBody(from: request)
                if body.contains("bad-addon") {
                    return StubURLProtocol.jsonResponse(
                        url: url,
                        status: 502,
                        body: #"{"ok":false,"hostHint":"bad-addon.example.com","error":"Upstream timeout"}"#
                    )
                }
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"ok":true,"addonName":"AIOStreams","version":"2.4.0","hostHint":"addon.example.com","resources":["stream"]}"#
                )
            case ("POST", "/api/settings/test-jellyfin"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"ok":true,"serverName":"Home Jellyfin","version":"10.10.3"}"#
                )
            case ("POST", "/api/settings/test-email"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"ok":true,"provider":"resend"}"#
                )
            case ("GET", "/api/jellyfin/libraries"), ("POST", "/api/jellyfin/libraries"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"libraries":[{"id":"lib-1","name":"Movies","collectionType":"movies","locations":["/data/movies"]}]}"#
                )
            default:
                return StubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
        }

        let okManifest = try await apiClient.testAIOStreamsManifest(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: TestManifestPayload(manifestUrl: nil)
        )
        XCTAssertTrue(okManifest.ok)
        XCTAssertEqual(okManifest.addonName, "AIOStreams")

        // Non-401 502 error from /test-aiostreams maps cleanly to failed ManifestTestResult
        let failedManifest = try await apiClient.testAIOStreamsManifest(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: TestManifestPayload(manifestUrl: "https://bad-addon.example.com/manifest.json")
        )
        XCTAssertFalse(failedManifest.ok)
        XCTAssertEqual(failedManifest.error, "Upstream timeout")

        let jfTest = try await apiClient.testJellyfin(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: TestJellyfinPayload(jellyfinUrl: nil, jellyfinApiKey: nil)
        )
        XCTAssertTrue(jfTest.ok)
        XCTAssertEqual(jfTest.serverName, "Home Jellyfin")

        let emailTest = try await apiClient.testEmail(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: SettingsPayloadBuilder.buildTestEmailPayload(
                TestEmailDraft(
                    to: "admin@example.com",
                    emailProvider: .resend,
                    emailFromAddress: "noreply@example.com",
                    emailFromName: "bro-watch",
                    resendApiKeyInput: "",
                    clearResendApiKey: false,
                    smtpHost: "",
                    smtpPort: 587,
                    smtpSecure: false,
                    smtpUser: "",
                    smtpPassInput: "",
                    clearSmtpPassword: false
                )
            )
        )
        XCTAssertTrue(emailTest.ok)
        XCTAssertEqual(emailTest.provider, .resend)

        // Saved credentials use GET; candidate overrides use POST
        let libsSaved = try await apiClient.fetchJellyfinLibraries(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            candidate: nil
        )
        XCTAssertEqual(libsSaved.libraries.count, 1)

        let libsCandidate = try await apiClient.fetchJellyfinLibraries(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            candidate: TestJellyfinPayload(jellyfinUrl: "http://jf:8096", jellyfinApiKey: "key-1")
        )
        XCTAssertEqual(libsCandidate.libraries.first?.name, "Movies")

        let recordedMethods = methods.snapshot
        XCTAssertTrue(recordedMethods.contains("GET /api/jellyfin/libraries"))
        XCTAssertTrue(recordedMethods.contains("POST /api/jellyfin/libraries"))
    }

    // MARK: - Outbox Filtering & Retry

    func testOutboxFilterQueryMappingAndRetry() async throws {
        XCTAssertEqual(OutboxFilterTab.allCases.first, .active)
        XCTAssertEqual(OutboxFilterTab.active.statusQuery, "pending,failed,dead")
        XCTAssertTrue(OutboxFilterTab.active.matches(.pending))
        XCTAssertTrue(OutboxFilterTab.active.matches(.failed))
        XCTAssertTrue(OutboxFilterTab.active.matches(.dead))
        XCTAssertFalse(OutboxFilterTab.active.matches(.completed))
        XCTAssertFalse(OutboxFilterTab.active.matches(.running))

        XCTAssertEqual(OutboxFilterTab.all.statusQuery, "pending,running,completed,failed,dead")
        XCTAssertEqual(OutboxFilterTab.pending.statusQuery, "pending")
        XCTAssertEqual(OutboxFilterTab.failed.statusQuery, "failed")
        XCTAssertEqual(OutboxFilterTab.dead.statusQuery, "dead")
        XCTAssertEqual(OutboxFilterTab.completed.statusQuery, "completed")
        XCTAssertEqual(OutboxFilterTab.running.statusQuery, "running")

        let apiClient = makeAPIClient()
        let lastStatusQuery = LockedRecorder<String?>(nil)

        StubURLProtocol.setHandler { request in
            let url = request.url!
            let method = request.httpMethod ?? "GET"
            switch (method, url.path) {
            case ("GET", "/api/outbox"):
                let statusValue = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "status" })?.value
                lastStatusQuery.withLock { $0 = statusValue }
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"jobs":[{"id":12,"eventType":"notification.email","dedupeKey":"digest:1","payload":{"count":2},"status":"dead","attempts":5,"maxAttempts":5,"nextRunAt":1700000100000,"lockedAt":null,"lastError":"SMTP connection refused","createdAt":1700000000000,"updatedAt":1700000090000},{"id":13,"eventType":"future.job","dedupeKey":null,"payload":null,"status":"future_state","attempts":0,"maxAttempts":3,"nextRunAt":1700000200000,"lockedAt":null,"lastError":null,"createdAt":1700000005000,"updatedAt":1700000005000}]}"#
                )
            case ("POST", "/api/outbox/12/retry"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"job":{"id":12,"eventType":"notification.email","dedupeKey":"digest:1","payload":{"count":2},"status":"pending","attempts":0,"maxAttempts":5,"nextRunAt":1700000500000,"lockedAt":null,"lastError":null,"createdAt":1700000000000,"updatedAt":1700000500000}}"#
                )
            case ("POST", "/api/outbox/99/retry"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 409,
                    body: #"{"error":"A pending job with the same dedupe key is already queued","pendingJobId":100}"#
                )
            default:
                return StubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
        }

        let activeListed = try await apiClient.fetchOutboxJobs(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            statusQuery: OutboxFilterTab.active.statusQuery
        )
        XCTAssertEqual(lastStatusQuery.snapshot, "pending,failed,dead")
        XCTAssertEqual(activeListed.jobs.count, 2)

        let listed = try await apiClient.fetchOutboxJobs(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            statusQuery: OutboxFilterTab.all.statusQuery
        )
        XCTAssertEqual(lastStatusQuery.snapshot, "pending,running,completed,failed,dead")
        XCTAssertEqual(listed.jobs.count, 2)
        XCTAssertTrue(listed.jobs[0].status.canRetry)
        XCTAssertEqual(listed.jobs[1].status, .unknown("future_state"))
        XCTAssertFalse(listed.jobs[1].status.canRetry)

        let retried = try await apiClient.retryOutboxJob(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            id: 12
        )
        XCTAssertEqual(retried.job.status, .pending)
        XCTAssertEqual(retried.job.attempts, 0)
        XCTAssertNil(retried.job.lastError)

        do {
            _ = try await apiClient.retryOutboxJob(
                baseURL: server.baseURL,
                token: "tok",
                serverID: server.id,
                id: 99
            )
            XCTFail("Expected 409 conflict error")
        } catch let error as APIError {
            if case .http(let status, let message, _, _, _) = error {
                XCTAssertEqual(status, 409)
                XCTAssertTrue(message.contains("same dedupe key"))
            } else {
                XCTFail("Expected HTTP 409 APIError, got \(error)")
            }
        }
    }

    func testUserEmailsDecodingSummaryAndWithCreditsPreservation() throws {
        let withEmailsJSON = #"{"users":[{"id":1,"username":"admin","role":"admin","createdAt":1700000000000,"updatedAt":1700000000000,"credits":null,"emails":[{"id":11,"email":"ops@example.com","label":"Ops","isDefault":true,"receiveAdminAlerts":true,"createdAt":1700000000000}]},{"id":2,"username":"alex","role":"user","createdAt":1700000001000,"updatedAt":1700000001000,"credits":null,"emails":[{"id":21,"email":"alex@example.com","label":"Personal","isDefault":true,"receiveAdminAlerts":false,"createdAt":1700000001000},{"id":22,"email":"alex.work@example.com","label":null,"isDefault":false,"receiveAdminAlerts":false,"createdAt":1700000002000}]},{"id":3,"username":"legacy","role":"user","createdAt":1700000003000,"updatedAt":1700000003000,"credits":null}]}"#

        let decoded = try JSONDecoder().decode(UsersListResponse.self, from: Data(withEmailsJSON.utf8))
        XCTAssertEqual(decoded.users.count, 3)

        let admin = decoded.users[0]
        XCTAssertEqual(admin.emails.count, 1)
        XCTAssertTrue(admin.emails[0].receiveAdminAlerts)
        XCTAssertEqual(
            UserAdminUtils.summarizeEmails(for: admin),
            UserEmailsSummary(primaryEmail: "ops@example.com", extraCount: 0, totalCount: 1)
        )

        let alex = decoded.users[1]
        XCTAssertEqual(alex.emails.count, 2)
        XCTAssertEqual(
            UserAdminUtils.summarizeEmails(for: alex),
            UserEmailsSummary(primaryEmail: "alex@example.com", extraCount: 1, totalCount: 2)
        )
        XCTAssertEqual(
            UserAdminUtils.formatEmailsForCopy(alex.emails),
            "alex@example.com, alex.work@example.com"
        )

        let updatedAlex = alex.withCredits(
            CreditSummaryDTO(
                enabled: true, unlimited: false, balance: 9, dailyAllowance: 10,
                dailyAllowanceOverride: 10, defaultDailyCredits: 5, serverTimezone: "UTC",
                lastRefillDay: "2026-12-25", nextRefillAt: nil
            )
        )
        XCTAssertEqual(updatedAlex.emails, alex.emails)

        // Backwards compatibility when server omits `emails`
        let legacy = decoded.users[2]
        XCTAssertTrue(legacy.emails.isEmpty)
        XCTAssertEqual(
            UserAdminUtils.summarizeEmails(for: legacy),
            UserEmailsSummary(primaryEmail: nil, extraCount: 0, totalCount: 0)
        )
    }
}
