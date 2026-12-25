import Foundation
import XCTest
@testable import BroWatch

final class NotificationAndCreditTests: XCTestCase {
    override func setUp() {
        super.setUp()
        TargetCRUDStubProtocol.reset()
    }

    // MARK: - Notification & Credit Deduplication / Formatting

    func testNotificationBadgeAndPaginatedDeduplication() {
        XCTAssertEqual(NotificationUtils.formatUnreadBadge(0), "")
        XCTAssertEqual(NotificationUtils.formatUnreadBadge(-4), "")
        XCTAssertEqual(NotificationUtils.formatUnreadBadge(9), "9")
        XCTAssertEqual(NotificationUtils.formatUnreadBadge(99), "99")
        XCTAssertEqual(NotificationUtils.formatUnreadBadge(142), "99+")

        let older = NotificationDTO(
            id: 1, userId: 2, category: .requestCreated, requestId: 10,
            title: "Old", body: "Body", metadata: [:], readAt: nil, createdAt: 100
        )
        let newer = NotificationDTO(
            id: 2, userId: 2, category: .requestResolved, requestId: 11,
            title: "New", body: "Body", metadata: [:], readAt: nil, createdAt: 200
        )
        let updatedOlder = NotificationDTO(
            id: 1, userId: 2, category: .requestCreated, requestId: 10,
            title: "Old Updated", body: "Body", metadata: [:], readAt: 250, createdAt: 100
        )

        let merged = NotificationUtils.mergePaginated(existing: [newer, older], incoming: [updatedOlder])
        XCTAssertEqual(merged.map(\.id), [2, 1])
        XCTAssertEqual(merged.last?.title, "Old Updated")
        XCTAssertEqual(merged.last?.readAt, 250)
    }

    func testCreditLedgerDeduplicationAndUnknownEnumTolerance() throws {
        let json = """
        {
          "enabled": true,
          "unlimited": false,
          "balance": 4,
          "dailyAllowance": 5,
          "dailyAllowanceOverride": null,
          "defaultDailyCredits": 5,
          "serverTimezone": "UTC",
          "lastRefillDay": "2026-12-25",
          "nextRefillAt": 1798243200000,
          "entries": [
            {
              "id": 10,
              "userId": 2,
              "delta": -1,
              "balanceAfter": 4,
              "reason": "future_reason_v2",
              "requestId": 42,
              "actorUserId": null,
              "actorUsername": null,
              "note": "Dune",
              "createdAt": 1700000000000
            }
          ],
          "pagination": { "page": 1, "pageSize": 20, "total": 1, "totalPages": 1 }
        }
        """

        let decoded = try JSONDecoder().decode(MyCreditsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(CreditUtils.formatBalancePill(decoded.summary), "4 / 5")
        XCTAssertEqual(decoded.entries.count, 1)
        XCTAssertEqual(decoded.entries[0].reason, .unknown("future_reason_v2"))
        XCTAssertEqual(CreditUtils.formatDelta(3), "+3")
        XCTAssertEqual(CreditUtils.formatDelta(-1), "-1")

        let secondEntry = CreditLedgerEntryDTO(
            id: 11, userId: 2, delta: 5, balanceAfter: 5,
            reason: .dailyRefill, requestId: nil, actorUserId: nil,
            actorUsername: nil, note: nil, createdAt: 1700000500000
        )
        let merged = CreditUtils.mergeLedgerEntries(existing: decoded.entries, incoming: [secondEntry, decoded.entries[0]])
        XCTAssertEqual(merged.map(\.id), [11, 10])

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let targetMs = Int64(now.addingTimeInterval(2 * 3600 + 15 * 60).timeIntervalSince1970 * 1000)
        let countdown = CreditUtils.formatRefillCountdown(
            nextRefillAt: targetMs,
            serverTimezone: "UTC",
            now: now,
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: TimeZone(secondsFromGMT: 0)!
        )
        XCTAssertTrue(countdown.hasPrefix("In 2h 15m · "), "Unexpected countdown: \(countdown)")
        XCTAssertTrue(countdown.contains("Nov 15"), "Expected abbreviated date in refill countdown: \(countdown)")
        XCTAssertTrue(countdown.contains("(UTC midnight)"), "Unexpected timezone note: \(countdown)")
        XCTAssertEqual(CreditUtils.formatRefillCountdown(nextRefillAt: nil, serverTimezone: "UTC", now: now), "Next daily reset")
    }

    func testNotificationNavigationFallbackAndFullTimestamp() {
        // Request ID > 0 always navigates to request detail
        XCTAssertEqual(
            NotificationUtils.resolveNavigation(category: .downloadFailed, requestId: 42, isAdmin: true),
            .requestDetail(42)
        )
        XCTAssertEqual(
            NotificationUtils.resolveNavigation(category: .requestResolved, requestId: 42, isAdmin: false),
            .requestDetail(42)
        )
        // Admin download_failed without requestId goes to Downloads
        XCTAssertEqual(
            NotificationUtils.resolveNavigation(category: .downloadFailed, requestId: nil, isAdmin: true),
            .downloads
        )
        // Non-admin or non-downloadFailed without valid requestId falls back to Requests list
        XCTAssertEqual(
            NotificationUtils.resolveNavigation(category: .downloadFailed, requestId: nil, isAdmin: false),
            .requestsList
        )
        XCTAssertEqual(
            NotificationUtils.resolveNavigation(category: .requestResolved, requestId: nil, isAdmin: false),
            .requestsList
        )
        XCTAssertEqual(
            NotificationUtils.resolveNavigation(category: .requestCreated, requestId: 0, isAdmin: true),
            .requestsList
        )

        XCTAssertEqual(NotificationUtils.formatFullTimestamp(epochMs: 0), "")
        XCTAssertFalse(NotificationUtils.formatFullTimestamp(epochMs: 1_700_000_000_000).isEmpty)
    }

    func testCreditDepletionPaginationAndInsufficientCreditsHelper() {
        let depleted = CreditSummaryDTO(
            enabled: true, unlimited: false, balance: 0, dailyAllowance: 5,
            dailyAllowanceOverride: nil, defaultDailyCredits: 5,
            serverTimezone: "UTC", lastRefillDay: "2026-12-25", nextRefillAt: 1_798_243_200_000
        )
        let adminUnlimited = CreditSummaryDTO(
            enabled: true, unlimited: true, balance: 0, dailyAllowance: nil,
            dailyAllowanceOverride: nil, defaultDailyCredits: 5,
            serverTimezone: "UTC", lastRefillDay: nil, nextRefillAt: nil
        )
        let healthy = CreditSummaryDTO(
            enabled: true, unlimited: false, balance: 2, dailyAllowance: 5,
            dailyAllowanceOverride: 8, defaultDailyCredits: 5,
            serverTimezone: "UTC", lastRefillDay: "2026-12-25", nextRefillAt: 1_798_243_200_000
        )

        XCTAssertTrue(CreditUtils.isBalanceDepleted(depleted))
        XCTAssertFalse(CreditUtils.isBalanceDepleted(adminUnlimited))
        XCTAssertFalse(CreditUtils.isBalanceDepleted(healthy))

        // H13: resolvedCurrentPage preserves page 2+ on non-replace SSE refresh and clamps to totalPages
        XCTAssertEqual(CreditUtils.resolvedCurrentPage(existingPage: 3, responsePage: 1, totalPages: 5, replace: false), 3)
        XCTAssertEqual(CreditUtils.resolvedCurrentPage(existingPage: 4, responsePage: 1, totalPages: 2, replace: false), 2)
        XCTAssertEqual(CreditUtils.resolvedCurrentPage(existingPage: 3, responsePage: 1, totalPages: 5, replace: true), 1)

        // H14: parseInsufficientCreditsError + detail formatting
        let err = APIError.http(
            statusCode: 409,
            message: "Insufficient request credits",
            code: "INSUFFICIENT_CREDITS",
            retryAfterSeconds: nil,
            details: APIErrorDetails(balance: 0, required: 1, dailyAllowance: 5, nextRefillAt: 1_798_243_200_000)
        )
        let parsed = CreditUtils.parseInsufficientCreditsError(err)
        XCTAssertEqual(parsed?.balance, 0)
        XCTAssertEqual(parsed?.required, 1)
        XCTAssertEqual(parsed?.dailyAllowance, 5)
        XCTAssertEqual(parsed?.nextRefillAt, 1_798_243_200_000)

        if let parsed {
            let formatted = CreditUtils.formatInsufficientCreditsDetail(
                parsed,
                serverTimezone: "UTC",
                now: Date(timeIntervalSince1970: 1_798_236_000)
            )
            XCTAssertTrue(formatted.contains("Balance: 0 / 5 (requires 1)"))
            XCTAssertTrue(formatted.contains("Next refill:"))
            XCTAssertFalse(formatted.contains(".."), "Should not produce double periods")
        }

        // Trailing period in server message & nil/0 nextRefillAt formatting edge cases
        let dottedInfo = InsufficientCreditsInfo(
            message: "No credits left.",
            balance: 0,
            required: 1,
            dailyAllowance: 5,
            nextRefillAt: nil
        )
        let dottedFormatted = CreditUtils.formatInsufficientCreditsDetail(dottedInfo, serverTimezone: "UTC")
        XCTAssertEqual(dottedFormatted, "No credits left. Balance: 0 / 5 (requires 1).")

        let unrelated = APIError.http(statusCode: 409, message: "Other", code: "VERSION_CONFLICT", retryAfterSeconds: nil)
        XCTAssertNil(CreditUtils.parseInsufficientCreditsError(unrelated))
    }

    // MARK: - Email Target Validation & Non-Admin Payload Hygiene

    func testEmailTargetValidationRespectsMaxPerChannelAndDuplicates() {
        let existing = (1...4).map { idx in
            NotificationTargetDTO(
                id: idx, userId: 2, channel: "email", target: "user\(idx)@example.com",
                label: nil, isDefault: false, receiveAdminAlerts: false, createdAt: 1, updatedAt: 1
            )
        }

        // Duplicate (case-insensitive)
        if case .failure(let error) = NotificationUtils.validateEmailTargetInput("USER2@example.com", existingTargets: existing, maxPerChannel: 5) {
            XCTAssertEqual(error, .duplicate)
        } else {
            XCTFail("Expected duplicate error")
        }

        // Valid 5th target
        if case .success(let normalized) = NotificationUtils.validateEmailTargetInput("  Fresh@Example.com ", existingTargets: existing, maxPerChannel: 5) {
            XCTAssertEqual(normalized, "fresh@example.com")
        } else {
            XCTFail("Expected valid email")
        }

        // Limit reached at 5
        let atLimit = existing + [
            NotificationTargetDTO(
                id: 5, userId: 2, channel: "email", target: "user5@example.com",
                label: nil, isDefault: false, receiveAdminAlerts: false, createdAt: 1, updatedAt: 1
            )
        ]
        if case .failure(let error) = NotificationUtils.validateEmailTargetInput("sixth@example.com", existingTargets: atLimit, maxPerChannel: 5) {
            XCTAssertEqual(error, .limitReached(5))
        } else {
            XCTFail("Expected limitReached error")
        }
    }

    func testNonAdminCreateAndUpdatePayloadsOmitReceiveAdminAlertsAndSupportExplicitLabelClear() throws {
        let userCreate = CreateNotificationTargetPayload.email(
            target: "alex@example.com",
            label: "Personal",
            isDefault: true,
            receiveAdminAlerts: true,
            isAdmin: false
        )
        let createObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(userCreate)) as? [String: Any]
        )
        XCTAssertNil(createObject["receiveAdminAlerts"], "Non-admin must omit receiveAdminAlerts to avoid server 403")
        XCTAssertEqual(createObject["target"] as? String, "alex@example.com")
        XCTAssertEqual(createObject["isDefault"] as? Bool, true)

        let adminCreate = CreateNotificationTargetPayload.email(
            target: "ops@example.com",
            label: nil,
            isDefault: false,
            receiveAdminAlerts: true,
            isAdmin: true
        )
        let adminObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(adminCreate)) as? [String: Any]
        )
        XCTAssertEqual(adminObject["receiveAdminAlerts"] as? Bool, true)

        // Explicit label clear emits JSON null, while non-admin omits receiveAdminAlerts
        let clearLabelUpdate = UpdateNotificationTargetPayload.make(
            label: .clear,
            isDefault: nil,
            receiveAdminAlerts: true,
            isAdmin: false
        )
        let updateObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(clearLabelUpdate)) as? [String: Any]
        )
        XCTAssertTrue(updateObject.keys.contains("label"))
        XCTAssertTrue(updateObject["label"] is NSNull)
        XCTAssertNil(updateObject["receiveAdminAlerts"])
        XCTAssertNil(updateObject["isDefault"])
    }

    func testNotificationTargetCRUDAPIMethods() async throws {
        let capturedMethods = LockedArray<String>()
        TargetCRUDStubProtocol.handler = { request in
            let method = request.httpMethod ?? "GET"
            let path = request.url?.path ?? ""
            capturedMethods.append("\(method) \(path)")

            switch (method, path) {
            case ("GET", "/api/me/notification-targets"):
                return Self.json(url: request.url!, status: 200, body: #"{"targets":[],"maxPerChannel":5}"#)
            case ("POST", "/api/me/notification-targets"):
                return Self.json(
                    url: request.url!,
                    status: 201,
                    body: #"{"target":{"id":9,"userId":1,"channel":"email","target":"ops@example.com","label":"Ops","isDefault":true,"receiveAdminAlerts":true,"createdAt":100,"updatedAt":100}}"#
                )
            case ("PATCH", "/api/me/notification-targets/9"):
                return Self.json(
                    url: request.url!,
                    status: 200,
                    body: #"{"target":{"id":9,"userId":1,"channel":"email","target":"ops@example.com","label":null,"isDefault":false,"receiveAdminAlerts":true,"createdAt":100,"updatedAt":200}}"#
                )
            case ("DELETE", "/api/me/notification-targets/9"):
                return Self.json(url: request.url!, status: 200, body: #"{"deleted":true,"id":9}"#)
            default:
                return Self.json(url: request.url!, status: 404, body: #"{"error":"Not found"}"#)
            }
        }

        let client = BroWatchAPIClient(protocolClasses: [TargetCRUDStubProtocol.self])
        let serverID = UUID()

        let list = try await client.fetchNotificationTargets(
            baseURL: "https://watch.example.com", token: "tok", serverID: serverID, channel: "email"
        )
        XCTAssertEqual(list.maxPerChannel, 5)
        XCTAssertTrue(list.targets.isEmpty)

        let created = try await client.createNotificationTarget(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            payload: .email(target: "ops@example.com", label: "Ops", isDefault: true, receiveAdminAlerts: true, isAdmin: true)
        )
        XCTAssertEqual(created.target.id, 9)

        let updated = try await client.updateNotificationTarget(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            id: 9,
            payload: .make(label: .clear, isDefault: false, receiveAdminAlerts: nil, isAdmin: true)
        )
        XCTAssertNil(updated.target.label)
        XCTAssertFalse(updated.target.isDefault)

        let deleted = try await client.deleteNotificationTarget(
            baseURL: "https://watch.example.com", token: "tok", serverID: serverID, id: 9
        )
        XCTAssertTrue(deleted.deleted)
        XCTAssertEqual(deleted.id, 9)

        XCTAssertEqual(capturedMethods.items, [
            "GET /api/me/notification-targets",
            "POST /api/me/notification-targets",
            "PATCH /api/me/notification-targets/9",
            "DELETE /api/me/notification-targets/9",
        ])
    }

    private static func json(url: URL, status: Int, body: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(body.utf8))
    }
}

private final class LockedArray<T>: @unchecked Sendable {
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

private final class TargetCRUDStubProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var _handler: (@Sendable (URLRequest) -> (HTTPURLResponse, Data))?

    static var handler: (@Sendable (URLRequest) -> (HTTPURLResponse, Data))? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _handler
        }
        set {
            lock.lock()
            _handler = newValue
            lock.unlock()
        }
    }

    static func reset() { handler = nil }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        let (response, data) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
