import Foundation
import XCTest
@testable import BroWatch

@MainActor
final class RequestsTests: XCTestCase {
    private let server = ServerProfile(name: "Home", baseURL: "https://watch.example.com")
    private let adminUser = AuthUser(id: 1, username: "admin", role: .admin)
    private let standardUser = AuthUser(id: 2, username: "alex", role: .user)

    override func setUp() {
        super.setUp()
        RequestsTestURLProtocol.reset()
    }

    // MARK: - Filter Mapping & DTO Decoding

    func testFilterTabStatusQueryCountsAndMatching() {
        let counts = RequestStatusCounts(
            all: 14,
            pending: 3,
            active: 2,
            partialFailed: 4,
            completed: 3,
            declined: 2
        )

        XCTAssertNil(RequestFilterTab.all.statusQuery)
        XCTAssertEqual(RequestFilterTab.pending.statusQuery, "pending")
        XCTAssertEqual(RequestFilterTab.active.statusQuery, "downloading")
        XCTAssertEqual(RequestFilterTab.partialFailed.statusQuery, "partial,failed")
        XCTAssertEqual(RequestFilterTab.completed.statusQuery, "available")
        XCTAssertEqual(RequestFilterTab.declined.statusQuery, "declined,cancelled")

        XCTAssertEqual(RequestFilterTab.all.count(in: counts), 14)
        XCTAssertEqual(RequestFilterTab.pending.count(in: counts), 3)
        XCTAssertEqual(RequestFilterTab.active.count(in: counts), 2)
        XCTAssertEqual(RequestFilterTab.partialFailed.count(in: counts), 4)
        XCTAssertEqual(RequestFilterTab.completed.count(in: counts), 3)
        XCTAssertEqual(RequestFilterTab.declined.count(in: counts), 2)

        XCTAssertTrue(RequestFilterTab.partialFailed.matches(.partial))
        XCTAssertTrue(RequestFilterTab.partialFailed.matches(.failed))
        XCTAssertFalse(RequestFilterTab.partialFailed.matches(.pending))
        XCTAssertTrue(RequestFilterTab.declined.matches(.declined))
        XCTAssertTrue(RequestFilterTab.declined.matches(.cancelled))
        XCTAssertTrue(RequestFilterTab.completed.matches(.available))
        XCTAssertTrue(RequestFilterTab.active.matches(.downloading))
    }

    func testQueuingOnlyAndMixedSummaryCounts() {
        XCTAssertEqual(RequestItemStatus.queued.displayLabel, "Queuing")

        let queuedItem = RequestItemDTO(
            id: 1,
            requestId: 901,
            season: 1,
            episode: 1,
            episodeTitle: "Pilot",
            status: .queued,
            fulfillmentMethod: .download,
            fulfillmentNote: nil,
            declineReason: nil,
            resolvedBy: nil,
            resolvedAt: nil,
            progress: 0,
            createdAt: 100,
            updatedAt: 100,
            downloadId: 10
        )
        let queuedItem2 = RequestItemDTO(
            id: 2,
            requestId: 901,
            season: 1,
            episode: 2,
            episodeTitle: "Second",
            status: .queued,
            fulfillmentMethod: .download,
            fulfillmentNote: nil,
            declineReason: nil,
            resolvedBy: nil,
            resolvedAt: nil,
            progress: 0,
            createdAt: 100,
            updatedAt: 100,
            downloadId: 11
        )
        let downloadingItem = RequestItemDTO(
            id: 3,
            requestId: 902,
            season: 1,
            episode: 3,
            episodeTitle: "Third",
            status: .downloading,
            fulfillmentMethod: .download,
            fulfillmentNote: nil,
            declineReason: nil,
            resolvedBy: nil,
            resolvedAt: nil,
            progress: 40,
            createdAt: 100,
            updatedAt: 100,
            downloadId: 12
        )

        let countsAllQueued = RequestCounts(
            total: 2, available: 0, downloading: 2, pending: 0, failed: 0, declined: 0, cancelled: 0
        )
        let queuingReq = RequestDTO(
            id: 901,
            userId: 1,
            username: "admin",
            mediaType: .series,
            imdbId: "tt901",
            title: "Queuing Show",
            year: "2026",
            posterUrl: nil,
            note: nil,
            status: .downloading,
            origin: .direct,
            fulfilledAt: nil,
            fulfillmentMode: .download,
            fulfillmentNote: nil,
            declineReason: nil,
            version: 1,
            counts: countsAllQueued,
            progress: 0,
            items: [queuedItem, queuedItem2],
            notifyTargets: nil,
            createdAt: 100,
            updatedAt: 100,
            hasOverlap: false,
            overlappingRequests: nil,
            hidden: false
        )
        XCTAssertTrue(RequestUtils.isQueuingOnly(queuingReq))
        XCTAssertEqual(
            RequestUtils.formatSummaryCounts(queuingReq.counts, progress: queuingReq.progress, items: queuingReq.items),
            "2 Queuing"
        )

        let countsMixed = RequestCounts(
            total: 3, available: 0, downloading: 3, pending: 0, failed: 0, declined: 0, cancelled: 0
        )
        let mixedReq = RequestDTO(
            id: 902,
            userId: 1,
            username: "admin",
            mediaType: .series,
            imdbId: "tt902",
            title: "Mixed Show",
            year: "2026",
            posterUrl: nil,
            note: nil,
            status: .downloading,
            origin: .direct,
            fulfilledAt: nil,
            fulfillmentMode: .download,
            fulfillmentNote: nil,
            declineReason: nil,
            version: 1,
            counts: countsMixed,
            progress: 13,
            items: [downloadingItem, queuedItem, queuedItem2],
            notifyTargets: nil,
            createdAt: 100,
            updatedAt: 100,
            hasOverlap: false,
            overlappingRequests: nil,
            hidden: false
        )
        XCTAssertFalse(RequestUtils.isQueuingOnly(mixedReq))
        // Parent progress is diluted across all 3 items (13%), while Downloading reflects active item average (40%)
        XCTAssertEqual(
            RequestUtils.formatSummaryCounts(mixedReq.counts, progress: mixedReq.progress, items: mixedReq.items),
            "1 Downloading (40%) · 2 Queuing"
        )
    }

    func testRequestDTODecodingAndUnknownEnumTolerance() throws {
        let json = """
        {
          "requests": [
            {
              "id": 42,
              "userId": 2,
              "username": "alex",
              "mediaType": "series",
              "imdbId": "tt11280740",
              "title": "Severance",
              "year": "2022",
              "posterUrl": "https://images.example.com/severance.jpg",
              "note": "4K if possible",
              "status": "partial",
              "fulfillmentMode": "mixed",
              "fulfillmentNote": null,
              "declineReason": null,
              "version": 4,
              "counts": {
                "total": 2,
                "available": 1,
                "downloading": 0,
                "pending": 0,
                "failed": 0,
                "declined": 1,
                "cancelled": 0
              },
              "progress": 50,
              "items": [
                {
                  "id": 101,
                  "requestId": 42,
                  "season": 2,
                  "episode": 1,
                  "episodeTitle": "Hello, Ms. Cobel",
                  "status": "available",
                  "fulfillmentMethod": "external",
                  "fulfillmentNote": "Added manually",
                  "declineReason": null,
                  "resolvedBy": 1,
                  "resolvedAt": 1700000500000,
                  "progress": 100,
                  "createdAt": 1700000000000,
                  "updatedAt": 1700000500000,
                  "downloadId": null
                },
                {
                  "id": 102,
                  "requestId": 42,
                  "season": 2,
                  "episode": 2,
                  "episodeTitle": "Goodbye, Mrs. Selvig",
                  "status": "future_item_status",
                  "fulfillmentMethod": null,
                  "fulfillmentNote": null,
                  "declineReason": "Not aired yet",
                  "resolvedBy": 1,
                  "resolvedAt": 1700000600000,
                  "progress": 0,
                  "createdAt": 1700000000000,
                  "updatedAt": 1700000600000
                }
              ],
              "notifyTargets": [{ "channel": "email", "target": "alex@example.com" }],
              "createdAt": 1700000000000,
              "updatedAt": 1700000600000,
              "hasOverlap": true,
              "overlappingRequests": [
                {
                  "requestId": 40,
                  "userId": 3,
                  "username": "sam",
                  "status": "pending",
                  "overlappingItems": [{ "season": 2, "episode": 1 }]
                }
              ]
            }
          ],
          "pagination": { "page": 1, "pageSize": 20, "total": 1, "totalPages": 1 },
          "statusCounts": { "all": 1, "pending": 0, "active": 0, "partialFailed": 1, "completed": 0, "declined": 0 }
        }
        """

        let decoded = try JSONDecoder().decode(RequestsListResponse.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.requests.count, 1)
        let req = decoded.requests[0]
        XCTAssertEqual(req.id, 42)
        XCTAssertEqual(req.username, "alex")
        XCTAssertEqual(req.mediaType, .series)
        XCTAssertEqual(req.status, .partial)
        XCTAssertEqual(req.fulfillmentMode, .mixed)
        XCTAssertEqual(req.version, 4)
        XCTAssertEqual(req.hasOverlap, true)
        XCTAssertEqual(req.overlappingRequests?.count, 1)
        XCTAssertEqual(req.items[0].fulfillmentMethod, .external)
        XCTAssertEqual(req.items[1].status, .unknown("future_item_status"))
        XCTAssertEqual(RequestUtils.formatSummaryCounts(req.counts, progress: req.progress), "1/2 Fulfilled · 1 Rejected")
    }

    // MARK: - ID Deduplication & Pagination + SSE Page-1 Refresh

    func testPaginatedMergeAndPageOneRefreshDeduplicateByID() {
        let req3 = Self.makeRequest(id: 3, title: "Third", status: .pending, createdAt: 300)
        let req2 = Self.makeRequest(id: 2, title: "Second", status: .pending, createdAt: 200)
        let req1 = Self.makeRequest(id: 1, title: "First", status: .pending, createdAt: 100)

        let page1 = [req3, req2]
        let req2Updated = Self.makeRequest(id: 2, title: "Second Updated", status: .pending, createdAt: 200, version: 2)
        let page2WithOverlap = [req2Updated, req1]

        let merged = RequestUtils.mergePaginated(existing: page1, incoming: page2WithOverlap)
        XCTAssertEqual(merged.map(\.id), [3, 2, 1])
        XCTAssertEqual(merged[1].title, "Second Updated")
        XCTAssertEqual(merged[1].version, 2)

        // New request #4 arrives on page-1 SSE refresh while user is on page 2
        let req4 = Self.makeRequest(id: 4, title: "Fourth", status: .pending, createdAt: 400)
        let afterRefresh = RequestUtils.mergePageOneRefresh(
            existing: merged,
            pageOne: [req4, req3],
            currentPage: 2,
            filter: .pending
        )
        XCTAssertEqual(afterRefresh.map(\.id), [4, 3, 2, 1])
    }

    // MARK: - Latest-Request-Wins Filter Switching

    func testLatestRequestWinsDiscardsStaleFilterResponse() async {
        let slowPendingStarted = expectation(description: "pending request started")
        let slowPendingGate = AsyncGate()
        let pendingDeliveredAfterCompleted = LockedBox(false)
        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: RequestsMockSSE(), sleep: { _ in })
        let store = RequestsStore(apiClient: apiClient)

        RequestsTestURLProtocol.handler = { request in
            let status = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "status" })?.value

            if status == "pending" {
                slowPendingStarted.fulfill()
                slowPendingGate.waitBlocking(timeout: 3)
                pendingDeliveredAfterCompleted.set(true)
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: RequestsListResponse(
                        requests: [Self.makeRequest(id: 10, title: "Stale Pending", status: .pending, createdAt: 100)],
                        pagination: PaginationMeta(page: 1, pageSize: 20, total: 1, totalPages: 1),
                        statusCounts: RequestStatusCounts(all: 2, pending: 1, active: 0, partialFailed: 0, completed: 1, declined: 0)
                    )
                )
            }
            if status == "available" {
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: RequestsListResponse(
                        requests: [Self.makeRequest(id: 20, title: "Fresh Completed", status: .available, createdAt: 200)],
                        pagination: PaginationMeta(page: 1, pageSize: 20, total: 1, totalPages: 1),
                        statusCounts: RequestStatusCounts(all: 2, pending: 1, active: 0, partialFailed: 0, completed: 1, declined: 0)
                    )
                )
            }
            return Self.encodeResponse(
                url: request.url!,
                status: 200,
                value: RequestsListResponse(
                    requests: [],
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: 0, totalPages: 1),
                    statusCounts: .zero
                )
            )
        }

        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)

        let slowTask = Task {
            await store.selectFilter(.pending)
        }
        await fulfillment(of: [slowPendingStarted], timeout: 2)

        // Switch quickly to Completed before Pending responds
        await store.selectFilter(.completed)
        XCTAssertFalse(pendingDeliveredAfterCompleted.value, "Completed must finish while Pending is still in flight")
        XCTAssertEqual(store.activeFilter, .completed)
        XCTAssertEqual(store.requests.map(\.id), [20])

        // Release stale Pending response and confirm it does NOT overwrite Completed results
        slowPendingGate.open()
        await slowTask.value

        XCTAssertTrue(pendingDeliveredAfterCompleted.value)
        XCTAssertEqual(store.activeFilter, .completed)
        XCTAssertEqual(store.requests.map(\.id), [20])
        XCTAssertEqual(liveStore.pendingRequestCount, 1)
        store.detach(from: liveStore)
    }

    // MARK: - Idempotency-Key Reuse vs Regeneration & Omission on Reopen

    func testIdempotencyKeyReusedOnIdenticalRetryRegeneratedOnEditAndOmittedOnReopen() async {
        let recordedHeaders = LockedBox<[(path: String, key: String?, body: String)]>([])
        let fulfillAttempts = LockedBox(0)

        RequestsTestURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            let key = request.value(forHTTPHeaderField: "Idempotency-Key")
            let body = Self.readBody(request)
            recordedHeaders.mutate { $0.append((path: path, key: key, body: body)) }

            if path == "/api/requests/50/fulfill-external" {
                var attempt = 0
                fulfillAttempts.mutate {
                    $0 += 1
                    attempt = $0
                }
                if attempt == 1 {
                    throw URLError(.timedOut)
                }
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: RequestResponse(request: Self.makeRequest(id: 50, title: "Dune", status: .available, createdAt: 100, version: 3))
                )
            }
            if path == "/api/requests/50/decline" {
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: RequestResponse(request: Self.makeRequest(id: 50, title: "Dune", status: .declined, createdAt: 100, version: 4))
                )
            }
            if path == "/api/requests/50/reopen" {
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: RequestResponse(request: Self.makeRequest(id: 50, title: "Dune", status: .pending, createdAt: 100, version: 5))
                )
            }
            return Self.encodeResponse(
                url: request.url!,
                status: 200,
                value: RequestsListResponse(
                    requests: [],
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: 0, totalPages: 1),
                    statusCounts: .zero
                )
            )
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: RequestsMockSSE(), sleep: { _ in })
        let store = RequestsStore(apiClient: apiClient)
        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)

        let req = Self.makeRequest(id: 50, title: "Dune", status: .pending, createdAt: 100, version: 2)

        // 1. First fulfill-external attempt times out
        let firstResult = await store.fulfillExternal(request: req, itemIds: [501], note: "Uploaded", triggerJellyfinRefresh: true)
        if case .success = firstResult {
            XCTFail("Expected timeout failure on first attempt")
        }

        // 2. Identical retry MUST reuse the exact same Idempotency-Key
        let retryResult = await store.fulfillExternal(request: req, itemIds: [501], note: "Uploaded", triggerJellyfinRefresh: true)
        if case .failure(let err) = retryResult {
            XCTFail("Expected retry to succeed, got \(err)")
        }

        // 3. New submission (decline) MUST generate a fresh Idempotency-Key
        let declineReq = Self.makeRequest(id: 50, title: "Dune", status: .pending, createdAt: 100, version: 3)
        let declineResult = await store.declineRequest(request: declineReq, itemIds: [501], reason: "No playable sources")
        if case .failure(let err) = declineResult {
            XCTFail("Expected decline to succeed, got \(err)")
        }

        // 4. Reopen MUST send expectedVersion and MUST NOT attach Idempotency-Key
        let reopenReq = Self.makeRequest(id: 50, title: "Dune", status: .declined, createdAt: 100, version: 4)
        let reopenResult = await store.reopenRequest(request: reopenReq, itemIds: [501])
        if case .failure(let err) = reopenResult {
            XCTFail("Expected reopen to succeed, got \(err)")
        }

        let calls = recordedHeaders.value
        let fulfillCalls = calls.filter { $0.path == "/api/requests/50/fulfill-external" }
        XCTAssertEqual(fulfillCalls.count, 2)
        XCTAssertNotNil(fulfillCalls[0].key)
        XCTAssertEqual(fulfillCalls[0].key, fulfillCalls[1].key, "Identical timeout retry must reuse Idempotency-Key")
        XCTAssertTrue(fulfillCalls[0].body.contains(#""expectedVersion":2"#))

        let declineCalls = calls.filter { $0.path == "/api/requests/50/decline" }
        XCTAssertEqual(declineCalls.count, 1)
        XCTAssertNotNil(declineCalls[0].key)
        XCTAssertNotEqual(declineCalls[0].key, fulfillCalls[0].key)
        XCTAssertTrue(declineCalls[0].body.contains(#""expectedVersion":3"#))

        let reopenCalls = calls.filter { $0.path == "/api/requests/50/reopen" }
        XCTAssertEqual(reopenCalls.count, 1)
        XCTAssertNil(reopenCalls[0].key, "Reopen must omit Idempotency-Key")
        XCTAssertTrue(reopenCalls[0].body.contains(#""expectedVersion":4"#))

        store.detach(from: liveStore)
    }

    // MARK: - 409 Conflict Discrimination & Reload Recovery

    func test409VersionConflictReloadsDetailWhileIdempotencyConflictIsDistinct() async {
        let detailFetches = LockedBox(0)

        RequestsTestURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"

            if method == "POST" && path == "/api/requests/60/decline" {
                return Self.json(
                    url: request.url!,
                    status: 409,
                    body: #"{"error":"Request was modified concurrently; refresh and retry","code":"VERSION_CONFLICT"}"#
                )
            }
            if method == "POST" && path == "/api/requests/60/fulfill-external" {
                return Self.json(
                    url: request.url!,
                    status: 409,
                    body: #"{"error":"Idempotency-Key was already used with a different request payload","code":"IDEMPOTENCY_CONFLICT"}"#
                )
            }
            if method == "GET" && path == "/api/requests/60" {
                detailFetches.mutate { $0 += 1 }
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: RequestResponse(request: Self.makeRequest(id: 60, title: "Updated Title", status: .available, createdAt: 100, version: 9))
                )
            }
            return Self.encodeResponse(
                url: request.url!,
                status: 200,
                value: RequestsListResponse(
                    requests: [],
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: 0, totalPages: 1),
                    statusCounts: .zero
                )
            )
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: RequestsMockSSE(), sleep: { _ in })
        let store = RequestsStore(apiClient: apiClient)
        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)

        let staleReq = Self.makeRequest(id: 60, title: "Old Title", status: .pending, createdAt: 100, version: 2)

        // 1. VERSION_CONFLICT triggers GET /api/requests/60 reload and updates activeDetail
        let versionRes = await store.declineRequest(request: staleReq, itemIds: [601], reason: "No source")
        if case .failure(let failure) = versionRes {
            XCTAssertEqual(failure.conflictKind, .versionConflict(message: "Request was modified concurrently; refresh and retry"))
        } else {
            XCTFail("Expected version conflict failure")
        }
        XCTAssertEqual(detailFetches.value, 1)
        XCTAssertEqual(store.activeDetail?.version, 9)
        XCTAssertEqual(store.activeDetail?.title, "Updated Title")
        XCTAssertEqual(store.lastConflictKind, .versionConflict(message: "Request was modified concurrently; refresh and retry"))

        // 2. IDEMPOTENCY_CONFLICT is classified distinctly and does NOT confuse with stale-version reload
        let idempRes = await store.fulfillExternal(request: staleReq, itemIds: [601], note: "Test", triggerJellyfinRefresh: true)
        if case .failure(let failure) = idempRes {
            XCTAssertEqual(
                failure.conflictKind,
                .idempotencyConflict(message: "Idempotency-Key was already used with a different request payload")
            )
        } else {
            XCTFail("Expected idempotency conflict failure")
        }
        XCTAssertEqual(detailFetches.value, 1, "IDEMPOTENCY_CONFLICT should not be treated as a version-conflict reload")
        XCTAssertEqual(
            store.lastConflictKind,
            .idempotencyConflict(message: "Idempotency-Key was already used with a different request payload")
        )

        store.detach(from: liveStore)
    }

    // MARK: - User Cancel Credit Refund & Missing Deep-Link 404/403

    func testUserCancelRefreshesCreditsAndMissingDeepLinkSetsDismissibleBanner() async {
        let creditsRequests = LockedBox(0)

        RequestsTestURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"

            if method == "GET" && path == "/api/credits/me" {
                creditsRequests.mutate { $0 += 1 }
                let balance = creditsRequests.value >= 2 ? 5 : 4
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: MyCreditsResponse(
                        enabled: true,
                        unlimited: false,
                        balance: balance,
                        dailyAllowance: 5,
                        dailyAllowanceOverride: nil,
                        defaultDailyCredits: 5,
                        serverTimezone: "UTC",
                        lastRefillDay: "2026-12-25",
                        nextRefillAt: nil,
                        entries: [],
                        pagination: PaginationMeta(page: 1, pageSize: 1, total: 0, totalPages: 1)
                    )
                )
            }
            if method == "GET" && path == "/api/notifications" {
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: NotificationsListResponse(
                        notifications: [],
                        unreadCount: 0,
                        pagination: PaginationMeta(page: 1, pageSize: 20, total: 0, totalPages: 1)
                    )
                )
            }
            if method == "DELETE" && path == "/api/requests/77" {
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: RequestResponse(request: Self.makeRequest(id: 77, title: "Cancelled Movie", status: .cancelled, createdAt: 100, version: 2))
                )
            }
            if method == "GET" && path == "/api/requests/404" {
                return Self.json(url: request.url!, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            if method == "GET" && path == "/api/requests/403" {
                return Self.json(url: request.url!, status: 403, body: #"{"error":"You do not have access to this request","code":"FORBIDDEN"}"#)
            }
            return Self.encodeResponse(
                url: request.url!,
                status: 200,
                value: RequestsListResponse(
                    requests: [],
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: 0, totalPages: 1),
                    statusCounts: .zero
                )
            )
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let mockSSE = RequestsMockSSE()
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: mockSSE, sleep: { _ in })
        liveStore.sync(user: standardUser, server: server, token: "user-tok")
        try? await Task.sleep(for: .milliseconds(50))

        let store = RequestsStore(apiClient: apiClient)
        store.attach(user: standardUser, server: server, token: "user-tok", liveStore: liveStore)

        let cancelled = await store.cancelRequest(id: 77)
        XCTAssertTrue(cancelled)
        XCTAssertEqual(store.activeDetail?.status, .cancelled)
        XCTAssertGreaterThanOrEqual(creditsRequests.value, 2)
        XCTAssertEqual(liveStore.creditSummary?.balance, 5)

        // 404 deep link sets dismissible missing banner
        let missing404 = await store.resolveDeepLink(requestID: 404)
        XCTAssertNil(missing404)
        XCTAssertEqual(store.missingDeepLinkRequestID, 404)
        store.dismissMissingDeepLinkBanner()
        XCTAssertNil(store.missingDeepLinkRequestID)

        // 403 deep link sets dismissible missing banner
        let missing403 = await store.resolveDeepLink(requestID: 403)
        XCTAssertNil(missing403)
        XCTAssertEqual(store.missingDeepLinkRequestID, 403)

        store.detach(from: liveStore)
        liveStore.disconnect()
    }

    // MARK: - SSE Request Event Triggers Page-1 Refresh & Pending Count Update

    func testSSERequestCreatedTriggersPageOneRefreshAndPendingCount() async {
        let sseEmitted = LockedBox(false)

        RequestsTestURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if path == "/api/requests" {
                let requests = sseEmitted.value
                    ? [
                        Self.makeRequest(id: 91, title: "New SSE Request", status: .pending, createdAt: 200),
                        Self.makeRequest(id: 90, title: "Initial Request", status: .pending, createdAt: 100),
                    ]
                    : [Self.makeRequest(id: 90, title: "Initial Request", status: .pending, createdAt: 100)]
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: RequestsListResponse(
                        requests: requests,
                        pagination: PaginationMeta(page: 1, pageSize: 20, total: requests.count, totalPages: 1),
                        statusCounts: RequestStatusCounts(
                            all: requests.count,
                            pending: requests.count,
                            active: 0,
                            partialFailed: 0,
                            completed: 0,
                            declined: 0
                        )
                    )
                )
            }
            if path == "/api/credits/me" {
                return Self.encodeResponse(
                    url: request.url!,
                    status: 200,
                    value: MyCreditsResponse(
                        enabled: false, unlimited: true, balance: nil, dailyAllowance: nil,
                        dailyAllowanceOverride: nil, defaultDailyCredits: 5, serverTimezone: "UTC",
                        lastRefillDay: nil, nextRefillAt: nil, entries: [],
                        pagination: PaginationMeta(page: 1, pageSize: 1, total: 0, totalPages: 1)
                    )
                )
            }
            return Self.encodeResponse(
                url: request.url!,
                status: 200,
                value: NotificationsListResponse(
                    notifications: [], unreadCount: 0,
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: 0, totalPages: 1)
                )
            )
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let mockSSE = RequestsMockSSE()
        let streamRef = LockedBox<AsyncThrowingStream<SSEStreamMessage, Error>.Continuation?>(nil)
        let connected = expectation(description: "sse connected")
        mockSSE.onStreamOpened = { _, continuation in
            streamRef.set(continuation)
            continuation.yield(.connected)
            connected.fulfill()
        }

        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: mockSSE, sleep: { _ in })
        liveStore.sync(user: adminUser, server: server, token: "admin-tok")
        await fulfillment(of: [connected], timeout: 2)

        let store = RequestsStore(apiClient: apiClient)
        store.attach(user: adminUser, server: server, token: "admin-tok", liveStore: liveStore)
        await store.refreshPageOne()

        XCTAssertEqual(store.requests.map(\.id), [90])
        XCTAssertEqual(liveStore.pendingRequestCount, 1)

        sseEmitted.set(true)
        streamRef.value?.yield(.event(SSEEvent(
            event: "request.created",
            data: #"{"requestId":91,"title":"New SSE Request","mediaType":"movie"}"#,
            id: nil
        )))

        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline && store.requests.map(\.id) != [91, 90] {
            try? await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(store.requests.map(\.id), [91, 90])
        XCTAssertEqual(liveStore.pendingRequestCount, 2)

        store.detach(from: liveStore)
        liveStore.disconnect()
    }

    func testDownloadSSEEventsCoalesceAndRefreshRequestsListAndActiveDetail() async {
        let listFetchCount = LockedBox(0)
        let detailFetchCount = LockedBox(0)
        let currentProgress = LockedBox(0)

        RequestsTestURLProtocol.handler = { request in
            let url = request.url!
            let path = url.path
            let pageSize = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "pageSize" })?.value

            if path == "/api/requests" {
                if pageSize == "20" {
                    listFetchCount.mutate { $0 += 1 }
                }
                let req = Self.makeRequest(
                    id: 42,
                    title: "Dune",
                    status: currentProgress.value >= 100 ? .available : .downloading,
                    createdAt: 100,
                    version: max(1, currentProgress.value)
                )
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestsListResponse(
                        requests: [req],
                        pagination: PaginationMeta(page: 1, pageSize: 20, total: 1, totalPages: 1),
                        statusCounts: RequestStatusCounts(all: 1, pending: 0, active: 1, partialFailed: 0, completed: 0, declined: 0)
                    )
                )
            }
            if path == "/api/requests/42" {
                detailFetchCount.mutate { $0 += 1 }
                let req = Self.makeRequest(
                    id: 42,
                    title: "Dune",
                    status: currentProgress.value >= 100 ? .available : .downloading,
                    createdAt: 100,
                    version: max(1, currentProgress.value)
                )
                return Self.encodeResponse(url: url, status: 200, value: RequestResponse(request: req))
            }
            if path == "/api/credits/me" {
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: MyCreditsResponse(
                        enabled: false, unlimited: true, balance: nil, dailyAllowance: nil,
                        dailyAllowanceOverride: nil, defaultDailyCredits: 5, serverTimezone: "UTC",
                        lastRefillDay: nil, nextRefillAt: nil, entries: [],
                        pagination: PaginationMeta(page: 1, pageSize: 1, total: 0, totalPages: 1)
                    )
                )
            }
            return Self.encodeResponse(
                url: url,
                status: 200,
                value: NotificationsListResponse(
                    notifications: [], unreadCount: 0,
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: 0, totalPages: 1)
                )
            )
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let mockSSE = RequestsMockSSE()
        let streamRef = LockedBox<AsyncThrowingStream<SSEStreamMessage, Error>.Continuation?>(nil)
        let connected = expectation(description: "sse connected")
        mockSSE.onStreamOpened = { _, continuation in
            streamRef.set(continuation)
            continuation.yield(.connected)
            connected.fulfill()
        }

        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: mockSSE, sleep: { _ in })
        liveStore.sync(user: adminUser, server: server, token: "admin-tok")
        await fulfillment(of: [connected], timeout: 2)

        let store = RequestsStore(
            apiClient: apiClient,
            lifecycleDebounceSeconds: 0.08,
            progressThrottleSeconds: 0.15
        )
        store.attach(user: adminUser, server: server, token: "admin-tok", liveStore: liveStore)
        await store.refreshPageOne()
        await store.openDetail(id: 42)
        XCTAssertEqual(listFetchCount.value, 1)
        XCTAssertEqual(detailFetchCount.value, 1)

        // Burst of 3 download.queued/completed events should coalesce into 1 list + 1 detail refresh
        currentProgress.set(50)
        streamRef.value?.yield(.event(SSEEvent(event: "download.queued", data: #"{"downloadId":1,"requestId":42}"#, id: nil)))
        streamRef.value?.yield(.event(SSEEvent(event: "download.queued", data: #"{"downloadId":2,"requestId":42}"#, id: nil)))
        streamRef.value?.yield(.event(SSEEvent(event: "download.completed", data: #"{"downloadId":1,"requestId":42}"#, id: nil)))

        let deadline1 = Date().addingTimeInterval(2)
        while Date() < deadline1 && listFetchCount.value < 2 {
            try? await Task.sleep(for: .milliseconds(20))
        }
        try? await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(listFetchCount.value, 2, "Burst of lifecycle events must coalesce into a single list refresh")
        XCTAssertEqual(detailFetchCount.value, 2, "Burst of lifecycle events must coalesce into a single detail refresh")

        // Burst of download.progress events with requestId=42 throttles to 1 refresh
        currentProgress.set(100)
        for _ in 0..<5 {
            streamRef.value?.yield(.event(SSEEvent(event: "download.progress", data: #"{"downloadId":2,"requestId":42}"#, id: nil)))
        }

        let deadline2 = Date().addingTimeInterval(2)
        while Date() < deadline2 && store.activeDetail?.status != .available {
            try? await Task.sleep(for: .milliseconds(25))
        }
        try? await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(store.activeDetail?.status, .available)
        XCTAssertEqual(listFetchCount.value, 3, "Burst of download.progress events must throttle into a single refresh")

        // Observed manual requestsRevision bump refreshes RequestsStore
        liveStore.bumpRequestsRevision()
        store.handleObservedRequestsRevision(liveStore.requestsRevision)
        let deadline3 = Date().addingTimeInterval(2)
        while Date() < deadline3 && listFetchCount.value < 4 {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(listFetchCount.value, 4)

        store.detach(from: liveStore)
        liveStore.disconnect()
    }

    // MARK: - Idempotency Tracker Payload Edit & Eligibility / Timeline Helpers

    func testIdempotencyTrackerRegeneratesKeyOnPayloadEditAndNonTransientError() {
        var tracker = RequestMutationIdempotencyTracker()
        let sig1 = RequestMutationSignature(
            action: .fulfillExternal,
            requestId: 10,
            expectedVersion: 1,
            sortedItemIds: [1, 2],
            text: "Manual upload",
            triggerJellyfinRefresh: true
        )
        let key1 = tracker.key(for: sig1)
        // Transient timeout keeps key1
        tracker.finish(with: APIError.transport(.timedOut, message: "Timed out", isLocalNetworkLikely: false, isTLSError: false))
        XCTAssertEqual(tracker.key(for: sig1), key1)

        // Editing note regenerates a fresh key
        let sigEdited = RequestMutationSignature(
            action: .fulfillExternal,
            requestId: 10,
            expectedVersion: 1,
            sortedItemIds: [1, 2],
            text: "Edited note",
            triggerJellyfinRefresh: true
        )
        let key2 = tracker.key(for: sigEdited)
        XCTAssertNotEqual(key1, key2)

        // Non-transient 409 resets the key so a subsequent deliberate retry gets a new key
        tracker.finish(with: APIError.http(statusCode: 409, message: "Conflict", code: "IDEMPOTENCY_CONFLICT", retryAfterSeconds: nil))
        let key3 = tracker.key(for: sigEdited)
        XCTAssertNotEqual(key2, key3)
    }

    func testTimelineOwnershipCancelAndEligibilityHelpers() {
        let pendingReq = Self.makeRequest(id: 1, title: "Pending Movie", status: .pending, createdAt: 1_700_000_000_000)
        XCTAssertTrue(RequestUtils.canUserCancel(pendingReq, currentUser: standardUser))
        XCTAssertFalse(RequestUtils.canUserCancel(pendingReq, currentUser: AuthUser(id: 99, username: "other", role: .user)))
        XCTAssertFalse(RequestUtils.canUserCancel(pendingReq, currentUser: adminUser))
        XCTAssertTrue(RequestUtils.canAdminCancel(pendingReq))
        XCTAssertEqual(RequestUtils.externalEligibleItems(in: pendingReq).count, 1)
        XCTAssertEqual(RequestUtils.declineEligibleItems(in: pendingReq).count, 1)
        XCTAssertEqual(RequestUtils.reopenEligibleItems(in: pendingReq).count, 0)

        let declinedReq = Self.makeRequest(id: 2, title: "Declined Movie", status: .declined, createdAt: 1_700_000_000_000)
        XCTAssertFalse(RequestUtils.canUserCancel(declinedReq, currentUser: standardUser))
        XCTAssertFalse(RequestUtils.canAdminCancel(declinedReq))
        XCTAssertEqual(RequestUtils.reopenEligibleItems(in: declinedReq).count, 1)
        XCTAssertEqual(RequestUtils.externalEligibleItems(in: declinedReq).count, 1)
        XCTAssertEqual(RequestUtils.declineEligibleItems(in: declinedReq).count, 0)

        let timeline = RequestUtils.buildTimeline(for: declinedReq)
        XCTAssertEqual(timeline.map(\.kind), ["requested", "declined"])

        let overlap = RequestOverlapInfo(
            requestId: 39,
            userId: 3,
            username: "sam",
            status: .pending,
            overlappingItems: [RequestOverlapEpisode(season: 2, episode: 1)]
        )
        XCTAssertEqual(RequestUtils.formatOverlapSummary(overlap), "sam (#39, Pending) · S02E01")
    }

    // MARK: - Parity Fixes (H17, M1, M20, M21, L6, L7, L8)

    func testMergePageOneRefreshDropsGhostItemsWithinPageOneWindowAndReplaceResetsPage() async {
        let req4 = Self.makeRequest(id: 4, title: "Four", status: .pending, createdAt: 400)
        let req3 = Self.makeRequest(id: 3, title: "Three Ghost", status: .pending, createdAt: 300)
        let req2 = Self.makeRequest(id: 2, title: "Two", status: .pending, createdAt: 200)
        let req1 = Self.makeRequest(id: 1, title: "One Page2", status: .pending, createdAt: 100)

        // Existing list across pages 1 and 2 has [4, 3, 2, 1].
        // Server's fresh page 1 for .pending is [4, 2] because #3 transitioned to available.
        let merged = RequestUtils.mergePageOneRefresh(
            existing: [req4, req3, req2, req1],
            pageOne: [req4, req2],
            currentPage: 2,
            filter: .pending
        )
        XCTAssertEqual(merged.map(\.id), [4, 2, 1], "Ghost item #3 within page-1 window must be dropped while page-2 item #1 stays")

        // Empty fresh page 1 drops all stale entries cleanly
        let emptyMerged = RequestUtils.mergePageOneRefresh(
            existing: [req4, req3],
            pageOne: [],
            currentPage: 2,
            filter: .pending
        )
        XCTAssertTrue(emptyMerged.isEmpty)

        // Explicit pull-to-refresh (replace: true) resets currentPage back to 1
        RequestsTestURLProtocol.handler = { request in
            let url = request.url!
            let page = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "page" })?.value ?? "1"
            if page == "2" {
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestsListResponse(
                        requests: [req1],
                        pagination: PaginationMeta(page: 2, pageSize: 2, total: 3, totalPages: 2),
                        statusCounts: RequestStatusCounts(all: 3, pending: 3, active: 0, partialFailed: 0, completed: 0, declined: 0)
                    )
                )
            }
            return Self.encodeResponse(
                url: url,
                status: 200,
                value: RequestsListResponse(
                    requests: [req4, req2],
                    pagination: PaginationMeta(page: 1, pageSize: 2, total: 3, totalPages: 2),
                    statusCounts: RequestStatusCounts(all: 3, pending: 3, active: 0, partialFailed: 0, completed: 0, declined: 0)
                )
            )
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: RequestsMockSSE(), sleep: { _ in })
        let store = RequestsStore(apiClient: apiClient, pageSize: 2)
        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)

        await store.refreshPageOne(replace: true)
        await store.loadNextPage()
        XCTAssertEqual(store.currentPage, 2)
        XCTAssertEqual(store.requests.map(\.id), [4, 2, 1])

        await store.refreshPageOne(replace: true)
        XCTAssertEqual(store.currentPage, 1)
        XCTAssertEqual(store.requests.map(\.id), [4, 2])
        store.detach(from: liveStore)
    }

    func testLiveSessionStoreTracksRequestedAndActiveMovieImdbIDs() async {
        let pendingMovie = Self.makeRequest(id: 1, title: "Dune", status: .pending, createdAt: 100)
        let availableMovie = RequestDTO(
            id: 2, userId: 2, username: "alex", mediaType: .movie, imdbId: "tt0133093",
            title: "The Matrix", year: "1999", posterUrl: nil, note: nil, status: .available,
            fulfillmentMode: .download, fulfillmentNote: nil, declineReason: nil, version: 2,
            counts: RequestCounts(total: 1, available: 1, downloading: 0, pending: 0, failed: 0, declined: 0, cancelled: 0),
            progress: 100, items: [], notifyTargets: nil, createdAt: 90, updatedAt: 95,
            hasOverlap: false, overlappingRequests: nil
        )
        let cancelledMovie = RequestDTO(
            id: 3, userId: 2, username: "alex", mediaType: .movie, imdbId: "tt9999999",
            title: "Cancelled", year: "2020", posterUrl: nil, note: nil, status: .cancelled,
            fulfillmentMode: nil, fulfillmentNote: nil, declineReason: nil, version: 1,
            counts: RequestCounts(total: 1, available: 0, downloading: 0, pending: 0, failed: 0, declined: 0, cancelled: 1),
            progress: 0, items: [], notifyTargets: nil, createdAt: 80, updatedAt: 85,
            hasOverlap: false, overlappingRequests: nil
        )

        RequestsTestURLProtocol.handler = { request in
            let url = request.url!
            if url.path == "/api/requests" {
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestsListResponse(
                        requests: [pendingMovie, availableMovie, cancelledMovie],
                        pagination: PaginationMeta(page: 1, pageSize: 200, total: 3, totalPages: 1),
                        statusCounts: RequestStatusCounts(all: 3, pending: 1, active: 0, partialFailed: 0, completed: 1, declined: 1)
                    )
                )
            }
            if url.path == "/api/credits/me" {
                return Self.encodeResponse(
                    url: url, status: 200,
                    value: MyCreditsResponse(
                        enabled: false, unlimited: false, balance: nil, dailyAllowance: nil,
                        dailyAllowanceOverride: nil, defaultDailyCredits: 5, serverTimezone: "UTC",
                        lastRefillDay: nil, nextRefillAt: nil, entries: [],
                        pagination: PaginationMeta(page: 1, pageSize: 1, total: 0, totalPages: 1)
                    )
                )
            }
            return Self.encodeResponse(
                url: url, status: 200,
                value: NotificationsListResponse(
                    notifications: [], unreadCount: 0,
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: 0, totalPages: 1)
                )
            )
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: RequestsMockSSE(), sleep: { _ in })
        liveStore.sync(user: standardUser, server: server, token: "user-tok")
        await liveStore.refreshPendingRequestCount()

        XCTAssertTrue(liveStore.isImdbRequested(pendingMovie.imdbId))
        XCTAssertTrue(liveStore.hasActiveMovieRequest(imdbId: pendingMovie.imdbId))
        XCTAssertTrue(liveStore.isImdbRequested("tt0133093"))
        XCTAssertFalse(liveStore.hasActiveMovieRequest(imdbId: "tt0133093"))
        XCTAssertFalse(liveStore.isImdbRequested("tt9999999"))
        XCTAssertFalse(liveStore.hasActiveMovieRequest(imdbId: "tt9999999"))

        liveStore.recordCreatedRequest(
            CreatedRequestSummaryDTO(id: 99, mediaType: .movie, imdbId: "tt1234567", title: "Arrival", status: "pending", version: 1)
        )
        XCTAssertTrue(liveStore.isImdbRequested("tt1234567"))
        XCTAssertTrue(liveStore.hasActiveMovieRequest(imdbId: "tt1234567"))

        liveStore.disconnect(clearData: true)
        XCTAssertFalse(liveStore.isImdbRequested(pendingMovie.imdbId))
    }

    func testSameIdentityReattachPreservesListInFlightGuardBlocksOverlapAndDeepLinkSkipsRedundantFetch() async {
        let detailFetches = LockedBox(0)
        let mutationStarted = expectation(description: "first mutation started")
        let mutationGate = AsyncGate()

        RequestsTestURLProtocol.handler = { request in
            let url = request.url!
            let method = request.httpMethod ?? "GET"
            if method == "GET" && url.path == "/api/requests" {
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestsListResponse(
                        requests: [Self.makeRequest(id: 80, title: "Kept Item", status: .pending, createdAt: 100)],
                        pagination: PaginationMeta(page: 1, pageSize: 20, total: 1, totalPages: 1),
                        statusCounts: RequestStatusCounts(all: 1, pending: 1, active: 0, partialFailed: 0, completed: 0, declined: 0)
                    )
                )
            }
            if method == "GET" && url.path == "/api/requests/80" {
                detailFetches.mutate { $0 += 1 }
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestResponse(request: Self.makeRequest(id: 80, title: "Kept Item", status: .pending, createdAt: 100))
                )
            }
            if method == "POST" && url.path == "/api/requests/80/decline" {
                mutationStarted.fulfill()
                mutationGate.waitBlocking(timeout: 3)
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestResponse(request: Self.makeRequest(id: 80, title: "Kept Item", status: .declined, createdAt: 100, version: 2))
                )
            }
            return Self.encodeResponse(url: url, status: 404, value: OkResponse(ok: false))
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: RequestsMockSSE(), sleep: { _ in })
        let store = RequestsStore(apiClient: apiClient)
        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        await store.refreshPageOne(replace: true)
        XCTAssertEqual(store.requests.map(\.id), [80])

        // M20: liveStore.disconnect(clearData: true) clears handlers; same-identity re-attach preserves list state
        liveStore.disconnect(clearData: true)
        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        XCTAssertEqual(store.requests.map(\.id), [80], "Same-identity re-attach must preserve local list state")

        // L6: resolveDeepLink followed by openDetail skips redundant second GET /api/requests/80
        let resolved = await store.resolveDeepLink(requestID: 80)
        XCTAssertNotNil(resolved)
        XCTAssertEqual(detailFetches.value, 1)
        await store.openDetail(id: 80, initial: resolved)
        XCTAssertEqual(detailFetches.value, 1, "openDetail immediately after resolveDeepLink must not re-fetch")
        await store.openDetail(id: 80, initial: resolved, forceRefresh: true)
        XCTAssertEqual(detailFetches.value, 2, "Explicit forceRefresh must re-fetch")

        // M20: in-flight !isMutating guard rejects overlapping mutations
        let req = Self.makeRequest(id: 80, title: "Kept Item", status: .pending, createdAt: 100)
        let firstTask = Task {
            await store.declineRequest(request: req, itemIds: [801], reason: "First")
        }
        await fulfillment(of: [mutationStarted], timeout: 2)
        let overlapping = await store.fulfillExternal(request: req, itemIds: [801], note: "Overlap", triggerJellyfinRefresh: false)
        if case .failure(let failure) = overlapping {
            XCTAssertTrue(failure.message.localizedCaseInsensitiveContains("already in progress"))
        } else {
            XCTFail("Expected in-flight mutation guard to reject concurrent fulfillExternal")
        }
        mutationGate.open()
        _ = await firstTask.value

        // Different identity re-attach resets state cleanly
        store.attach(user: standardUser, server: server, token: "user-tok", liveStore: liveStore)
        XCTAssertTrue(store.requests.isEmpty)
        store.detach(from: liveStore)
    }

    func testInlineNotesSeriesFallbackClearIdempotencyBannerAndLocaleTimestamp() async {
        // M21: Single-item series falls back to item note/reason; multi-item non-declined series returns nil
        let singleItemSeries = RequestDTO(
            id: 1, userId: 2, username: "alex", mediaType: .series, imdbId: "tt11280740",
            title: "Severance", year: "2022", posterUrl: nil, note: "Prefer HDR", status: .available,
            fulfillmentMode: .external, fulfillmentNote: nil, declineReason: nil, version: 2,
            counts: RequestCounts(total: 1, available: 1, downloading: 0, pending: 0, failed: 0, declined: 0, cancelled: 0),
            progress: 100,
            items: [
                RequestItemDTO(
                    id: 10, requestId: 1, season: 2, episode: 1, episodeTitle: "Ep 1",
                    status: .available, fulfillmentMethod: .external, fulfillmentNote: "Uploaded to Jellyfin",
                    declineReason: nil, resolvedBy: 1, resolvedAt: 1_700_000_500_000,
                    progress: 100, createdAt: 1_700_000_000_000, updatedAt: 1_700_000_500_000, downloadId: nil
                ),
            ],
            notifyTargets: nil, createdAt: 1_700_000_000_000, updatedAt: 1_700_000_500_000,
            hasOverlap: false, overlappingRequests: nil
        )
        let singleNotes = RequestUtils.inlineNotes(for: singleItemSeries)
        XCTAssertEqual(singleNotes.fulfillmentNote, "Uploaded to Jellyfin")
        XCTAssertNil(singleNotes.declineReason)

        // L8: Locale-aware short timestamp formatting (12h en_US vs 24h en_GB)
        let epochMs: Int64 = 1_735_144_200_000 // 2024-12-25 16:30:00 UTC
        let sameYearNow = Date(timeIntervalSince1970: 1_735_100_000)
        let nextYearNow = Date(timeIntervalSince1970: 1_766_600_000)
        let utc = TimeZone(secondsFromGMT: 0)!
        let usSameYear = RequestUtils.formatShortTimestamp(epochMs, now: sameYearNow, locale: Locale(identifier: "en_US"), timeZone: utc)
        let gbSameYear = RequestUtils.formatShortTimestamp(epochMs, now: sameYearNow, locale: Locale(identifier: "en_GB"), timeZone: utc)
        let gbDiffYear = RequestUtils.formatShortTimestamp(epochMs, now: nextYearNow, locale: Locale(identifier: "en_GB"), timeZone: utc)
        XCTAssertTrue(usSameYear.contains("4:30"))
        XCTAssertTrue(gbSameYear.contains("16:30"))
        XCTAssertTrue(gbDiffYear.contains("2024"))

        // L7: clearIdempotencyConflictBanner clears IDEMPOTENCY_CONFLICT without clearing VERSION_CONFLICT
        RequestsTestURLProtocol.handler = { request in
            let url = request.url!
            if url.path.hasSuffix("/fulfill-external") {
                return Self.json(
                    url: url,
                    status: 409,
                    body: #"{"error":"Key already used","code":"IDEMPOTENCY_CONFLICT"}"#
                )
            }
            return Self.encodeResponse(url: url, status: 200, value: RequestResponse(request: singleItemSeries))
        }
        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: RequestsMockSSE(), sleep: { _ in })
        let store = RequestsStore(apiClient: apiClient)
        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)

        _ = await store.fulfillExternal(request: singleItemSeries, itemIds: [10], note: nil, triggerJellyfinRefresh: false)
        XCTAssertNotNil(store.conflictBanner)
        store.clearIdempotencyConflictBanner()
        XCTAssertNil(store.conflictBanner)
        XCTAssertNil(store.lastConflictKind)

        await store.handleExternalVersionConflict(requestID: 1, message: "Stale version")
        XCTAssertNotNil(store.conflictBanner)
        store.clearIdempotencyConflictBanner()
        XCTAssertNotNil(store.conflictBanner, "clearIdempotencyConflictBanner must preserve non-idempotency conflict banners")
        store.detach(from: liveStore)
    }

    func testCanHideEligibilityFollowsD01CountsRule() {
        let finishedMovie = Self.makeRequest(id: 1, title: "Done", status: .available, createdAt: 100)
        XCTAssertTrue(RequestUtils.canHide(finishedMovie))

        let declinedMovie = Self.makeRequest(id: 2, title: "Declined", status: .declined, createdAt: 100)
        XCTAssertTrue(RequestUtils.canHide(declinedMovie))

        let pendingMovie = Self.makeRequest(id: 3, title: "Pending", status: .pending, createdAt: 100)
        XCTAssertFalse(RequestUtils.canHide(pendingMovie))

        let downloadingMovie = Self.makeRequest(id: 4, title: "Downloading", status: .downloading, createdAt: 100)
        XCTAssertFalse(RequestUtils.canHide(downloadingMovie))

        let partialWithPending = RequestDTO(
            id: 5, userId: 2, username: "alex", mediaType: .series, imdbId: "tt1",
            title: "Partial Pending", year: "2024", posterUrl: nil, note: nil, status: .partial,
            fulfillmentMode: nil, fulfillmentNote: nil, declineReason: nil, version: 1,
            counts: RequestCounts(total: 2, available: 1, downloading: 0, pending: 1, failed: 0, declined: 0, cancelled: 0),
            progress: 50, items: [], notifyTargets: nil, createdAt: 100, updatedAt: 100,
            hasOverlap: false, overlappingRequests: nil
        )
        XCTAssertFalse(RequestUtils.canHide(partialWithPending), "Partial requests with pending items must not be hideable (D01)")

        let partialFinished = RequestDTO(
            id: 6, userId: 2, username: "alex", mediaType: .series, imdbId: "tt2",
            title: "Partial Finished", year: "2024", posterUrl: nil, note: nil, status: .partial,
            fulfillmentMode: .external, fulfillmentNote: nil, declineReason: nil, version: 1,
            counts: RequestCounts(total: 2, available: 1, downloading: 0, pending: 0, failed: 0, declined: 1, cancelled: 0),
            progress: 50, items: [], notifyTargets: nil, createdAt: 100, updatedAt: 100,
            hasOverlap: false, overlappingRequests: nil
        )
        XCTAssertTrue(RequestUtils.canHide(partialFinished))
    }

    func testHideRestoreUndoHiddenModeBypassingStatusFiltersDeepLinkGuardAndSSE() async {
        let hiddenIDs = LockedBox<[Int]>([])
        let recordedQueries = LockedBox<[String]>([])
        let req1 = Self.makeRequest(id: 101, title: "Arrival", status: .available, createdAt: 100)
        let req2 = Self.makeRequest(id: 102, title: "Dune", status: .available, createdAt: 500)
        let req3 = Self.makeRequest(id: 103, title: "Pending Film", status: .pending, createdAt: 900)
        let all = [req3, req2, req1]

        RequestsTestURLProtocol.handler = { request in
            let url = request.url!
            let method = request.httpMethod ?? "GET"
            if method == "GET" && url.path == "/api/requests" {
                recordedQueries.mutate { $0.append(url.query ?? "") }
                let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                let visibility = queryItems?.first(where: { $0.name == "visibility" })?.value ?? "active"
                let status = queryItems?.first(where: { $0.name == "status" })?.value
                let hiddenOrder = hiddenIDs.value
                let hiddenSet = Set(hiddenOrder)
                let visible = all.filter { !hiddenSet.contains($0.id) }.map { $0.withHidden(false) }

                let list: [RequestDTO]
                if visibility == "hidden" {
                    // Server orders hidden list by hidden_at DESC (req1 hidden after req2 -> [req1, req2], even though req2 has newer createdAt!)
                    let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.withHidden(true)) })
                    list = hiddenOrder.compactMap { byID[$0] }
                } else if let status {
                    let allowed = Set(status.split(separator: ",").map(String.init))
                    list = visible.filter { allowed.contains($0.status.rawValue) }
                } else {
                    list = visible
                }

                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestsListResponse(
                        requests: list,
                        pagination: PaginationMeta(page: 1, pageSize: 20, total: list.count, totalPages: 1),
                        statusCounts: RequestStatusCounts(
                            all: visible.count,
                            pending: visible.filter { $0.status == .pending }.count,
                            active: 0,
                            partialFailed: 0,
                            completed: visible.filter { $0.status == .available }.count,
                            declined: 0
                        ),
                        hiddenCount: hiddenOrder.count
                    )
                )
            }
            if method == "GET" && url.path.hasPrefix("/api/requests/") {
                let id = Int(url.path.replacingOccurrences(of: "/api/requests/", with: "")) ?? -1
                if let match = all.first(where: { $0.id == id }) {
                    let isHidden = hiddenIDs.value.contains(id)
                    return Self.encodeResponse(url: url, status: 200, value: RequestResponse(request: match.withHidden(isHidden)))
                }
            }
            if method == "POST" && url.path.hasSuffix("/hide") {
                let id = Int(url.path.replacingOccurrences(of: "/api/requests/", with: "").replacingOccurrences(of: "/hide", with: "")) ?? -1
                hiddenIDs.mutate { arr in
                    arr.removeAll { $0 == id }
                    arr.insert(id, at: 0)
                }
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestVisibilityResponse(requestId: id, hidden: true, hiddenCount: hiddenIDs.value.count)
                )
            }
            if method == "DELETE" && url.path.hasSuffix("/hide") {
                let id = Int(url.path.replacingOccurrences(of: "/api/requests/", with: "").replacingOccurrences(of: "/hide", with: "")) ?? -1
                hiddenIDs.mutate { $0.removeAll { $0 == id } }
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestVisibilityResponse(requestId: id, hidden: false, hiddenCount: hiddenIDs.value.count)
                )
            }
            return Self.json(url: url, status: 404, body: #"{"error":"Not found"}"#)
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let mockSSE = RequestsMockSSE()
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: mockSSE, sleep: { _ in })
        let store = RequestsStore(apiClient: apiClient, lifecycleDebounceSeconds: 0.01)
        store.attach(user: standardUser, server: server, token: "tok", liveStore: liveStore)

        // Start in Completed filter
        await store.selectFilter(.completed)
        XCTAssertEqual(store.requests.map(\.id), [102, 101])
        XCTAssertEqual(store.hiddenCount, 0)

        // Hide req2 (newer createdAt), then hide req1 (older createdAt)
        let hid2 = await store.hideRequest(req2)
        XCTAssertTrue(hid2)
        XCTAssertEqual(store.hiddenCount, 1)
        XCTAssertEqual(store.undoAction?.requestId, 102)
        XCTAssertEqual(store.requests.map(\.id), [101])

        // Deep-linking a hidden request opens detail without leaking it back into active list
        let deepLinked = await store.resolveDeepLink(requestID: 102)
        XCTAssertEqual(deepLinked?.id, 102)
        XCTAssertEqual(deepLinked?.hidden, true)
        XCTAssertEqual(store.requests.map(\.id), [101], "Hidden deep-linked item must NEVER inject into active list")
        store.closeDetail()

        let hid1 = await store.hideRequest(req1)
        XCTAssertTrue(hid1)
        XCTAssertEqual(store.hiddenCount, 2)
        XCTAssertTrue(store.requests.isEmpty)

        // Switch to Hidden mode -> bypasses top status filter (no status= query) and preserves server hidden_at DESC order ([101, 102])
        recordedQueries.mutate { $0.removeAll() }
        await store.setVisibility(.hidden)
        XCTAssertEqual(store.visibility, .hidden)
        XCTAssertEqual(store.requests.map(\.id), [101, 102], "Hidden list must preserve server hidden_at DESC order")
        XCTAssertTrue(recordedQueries.value.last?.contains("visibility=hidden") == true)
        XCTAssertFalse(recordedQueries.value.last?.contains("status=") == true, "Hidden mode must omit status query parameter")

        // Restore req1, then restore req2 -> empty hidden list auto-returns to .active
        let restored1 = await store.unhideRequest(req1)
        XCTAssertTrue(restored1)
        XCTAssertEqual(store.visibility, .hidden)
        XCTAssertEqual(store.hiddenCount, 1)

        let restored2 = await store.unhideRequest(req2)
        XCTAssertTrue(restored2)
        XCTAssertEqual(store.hiddenCount, 0)
        XCTAssertEqual(store.visibility, .active, "Restoring the last hidden request must auto-return to active view")
        XCTAssertEqual(store.requests.map(\.id), [102, 101])

        // Hide req1 again and undo it
        _ = await store.hideRequest(req1)
        XCTAssertEqual(store.hiddenCount, 1)
        let undone = await store.performUndo()
        XCTAssertTrue(undone)
        XCTAssertEqual(store.hiddenCount, 0)
        XCTAssertNil(store.undoAction)
        XCTAssertEqual(store.requests.map(\.id), [102, 101])

        // Hide eligibility guard blocks pending requests client-side
        let blockedPending = await store.hideRequest(req3)
        XCTAssertFalse(blockedPending)

        store.detach(from: liveStore)
    }

    func testServerOrderPreservedAcrossPaginationGhostFreeRefreshInPlaceUpsertAndBulkSSE() async {
        let alpha = Self.makeRequest(id: 1, title: "Alpha", status: .available, createdAt: 100)
        let bravo = Self.makeRequest(id: 2, title: "Bravo", status: .available, createdAt: 300)
        let charlie = Self.makeRequest(id: 3, title: "Charlie", status: .available, createdAt: 200)
        let delta = Self.makeRequest(id: 4, title: "Delta", status: .available, createdAt: 400)
        let unseen = Self.makeRequest(id: 99, title: "Zulu", status: .available, createdAt: 999)
        let serverItems = LockedBox<[RequestDTO]>([alpha, bravo, charlie, delta])

        RequestsTestURLProtocol.handler = { request in
            let url = request.url!
            if url.path == "/api/requests/99" {
                return Self.encodeResponse(url: url, status: 200, value: RequestResponse(request: unseen))
            }
            if url.path == "/api/requests/2" {
                let updatedBravo = Self.makeRequest(id: 2, title: "Bravo", status: .available, createdAt: 300, version: 2)
                return Self.encodeResponse(url: url, status: 200, value: RequestResponse(request: updatedBravo))
            }
            if url.path == "/api/requests" {
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                let page = Int(items?.first(where: { $0.name == "page" })?.value ?? "1") ?? 1
                let pageSize = Int(items?.first(where: { $0.name == "pageSize" })?.value ?? "2") ?? 2
                let all = serverItems.value
                let start = (page - 1) * pageSize
                let slice: [RequestDTO] = start < all.count ? Array(all[start..<min(all.count, start + pageSize)]) : []
                let totalPages = max(1, Int(ceil(Double(all.count) / Double(pageSize))))
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestsListResponse(
                        requests: slice,
                        pagination: PaginationMeta(page: page, pageSize: pageSize, total: all.count, totalPages: totalPages),
                        statusCounts: RequestStatusCounts(all: all.count, pending: 0, active: 0, partialFailed: 0, completed: all.count, declined: 0),
                        hiddenCount: 0
                    )
                )
            }
            return Self.json(url: url, status: 404, body: #"{"error":"Not found"}"#)
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let mockSSE = RequestsMockSSE()
        let sseContinuation = LockedBox<AsyncThrowingStream<SSEStreamMessage, Error>.Continuation?>(nil)
        mockSSE.onStreamOpened = { _, continuation in
            sseContinuation.set(continuation)
            continuation.yield(.connected)
        }
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: mockSSE, sleep: { _ in })
        let store = RequestsStore(apiClient: apiClient, pageSize: 2, lifecycleDebounceSeconds: 5.0)
        liveStore.sync(user: adminUser, server: server, token: "tok")
        let connectDeadline = Date().addingTimeInterval(2)
        while sseContinuation.value == nil && Date() < connectDeadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)

        // 1. Page 1 + Page 2 preserve exact server order (Alpha, Bravo, Charlie, Delta), never re-sorting by createdAt DESC.
        await store.refreshPageOne(replace: true)
        XCTAssertEqual(store.requests.map(\.id), [1, 2], "Page 1 must preserve server sort order")
        await store.loadNextPage()
        XCTAssertEqual(store.requests.map(\.id), [1, 2, 3, 4], "Pagination must preserve server sort order")

        // 2. Unseen deep-linked item must not be appended out of order; existing item updates in place without reordering.
        _ = await store.resolveDeepLink(requestID: 99)
        XCTAssertEqual(store.requests.map(\.id), [1, 2, 3, 4], "Unseen deep-linked request must not be appended out of order")
        _ = await store.resolveDeepLink(requestID: 2)
        XCTAssertEqual(store.requests.map(\.id), [1, 2, 3, 4], "In-place upsert must preserve server order")
        XCTAssertEqual(store.requests[1].version, 2)

        // 3. Vanished page-1 item (Alpha) must not ghost when silently refreshing while currentPage > 1.
        serverItems.set([bravo, charlie, delta])
        await store.refreshPageOne(silent: true)
        XCTAssertEqual(store.requests.map(\.id), [2, 3, 4], "Silent refresh with currentPage > 1 must drop vanished page-1 item without ghosting")

        // 4. Bulk SSE request.visibility_updated removes all requestIds immediately.
        sseContinuation.value?.yield(.event(SSEEvent(
            event: "request.visibility_updated",
            data: #"{"userId":1,"requestId":2,"requestIds":[2,3],"hidden":true,"hiddenCount":2}"#,
            id: nil
        )))
        let waitDeadline = Date().addingTimeInterval(2)
        while store.hiddenCount != 2 && Date() < waitDeadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(store.hiddenCount, 2)
        XCTAssertEqual(store.requests.map(\.id), [4], "Bulk SSE visibility_updated must remove every ID in requestIds")

        store.detach(from: liveStore)
        liveStore.disconnect()
    }

    func testRequestOriginAndFulfilledAtDecodingDefaultsAndPreservation() throws {
        let json = """
        {
          "requests": [
            {
              "id": 70,
              "userId": 1,
              "username": "admin",
              "mediaType": "movie",
              "imdbId": "tt15239678",
              "title": "Dune: Part Two",
              "year": "2024",
              "posterUrl": "https://example.com/dune.jpg",
              "note": null,
              "status": "available",
              "origin": "direct",
              "fulfilledAt": 1700000900000,
              "fulfillmentMode": "download",
              "fulfillmentNote": null,
              "declineReason": null,
              "version": 2,
              "counts": { "total": 1, "available": 1, "downloading": 0, "pending": 0, "failed": 0, "declined": 0, "cancelled": 0 },
              "progress": 100,
              "items": [],
              "createdAt": 1700000000000,
              "updatedAt": 1700000500000
            },
            {
              "id": 71,
              "userId": 2,
              "username": "alex",
              "mediaType": "movie",
              "imdbId": "tt0133093",
              "title": "The Matrix",
              "year": "1999",
              "posterUrl": null,
              "note": null,
              "status": "pending",
              "fulfillmentMode": null,
              "fulfillmentNote": null,
              "declineReason": null,
              "version": 1,
              "counts": { "total": 1, "available": 0, "downloading": 0, "pending": 1, "failed": 0, "declined": 0, "cancelled": 0 },
              "progress": 0,
              "items": [],
              "createdAt": 1700000000000,
              "updatedAt": 1700000000000
            },
            {
              "id": 72,
              "userId": 2,
              "username": "alex",
              "mediaType": "movie",
              "imdbId": "tt2543164",
              "title": "Arrival",
              "year": "2016",
              "posterUrl": null,
              "note": null,
              "status": "pending",
              "origin": "future_origin",
              "fulfilledAt": null,
              "fulfillmentMode": null,
              "fulfillmentNote": null,
              "declineReason": null,
              "version": 1,
              "counts": { "total": 1, "available": 0, "downloading": 0, "pending": 1, "failed": 0, "declined": 0, "cancelled": 0 },
              "progress": 0,
              "items": [],
              "createdAt": 1700000000000,
              "updatedAt": 1700000000000
            }
          ]
        }
        """

        let decoded = try JSONDecoder().decode(RequestsListResponse.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.requests.count, 3)

        let direct = decoded.requests[0]
        XCTAssertEqual(direct.origin, .direct)
        XCTAssertEqual(direct.fulfilledAt, 1_700_000_900_000)
        let hiddenDirect = direct.withHidden(true)
        XCTAssertEqual(hiddenDirect.origin, .direct)
        XCTAssertEqual(hiddenDirect.fulfilledAt, 1_700_000_900_000)
        XCTAssertEqual(RequestUtils.buildTimeline(for: direct).last?.epochMs, 1_700_000_900_000)

        let legacy = decoded.requests[1]
        XCTAssertEqual(legacy.origin, .request)
        XCTAssertNil(legacy.fulfilledAt)

        let future = decoded.requests[2]
        XCTAssertEqual(future.origin, .unknown("future_origin"))
        XCTAssertNil(future.fulfilledAt)
    }

    func testSortOptionsVisibilityGuardsAndStoreSortBehavior() async {
        XCTAssertEqual(
            RequestSortBy.availableOptions(isAdmin: false, visibility: .active),
            [.createdAt, .fulfilledAt, .updatedAt, .title, .status]
        )
        XCTAssertEqual(
            RequestSortBy.availableOptions(isAdmin: true, visibility: .active),
            [.createdAt, .fulfilledAt, .updatedAt, .title, .status, .username]
        )
        XCTAssertEqual(
            RequestSortBy.availableOptions(isAdmin: false, visibility: .hidden),
            [.createdAt, .fulfilledAt, .updatedAt, .title, .status, .hiddenAt]
        )
        XCTAssertEqual(
            RequestSortBy.availableOptions(isAdmin: true, visibility: .hidden),
            [.createdAt, .fulfilledAt, .updatedAt, .title, .status, .username, .hiddenAt]
        )

        let recordedQueries = LockedBox<[String]>([])
        let req = Self.makeRequest(id: 1, title: "Alpha", status: .available, createdAt: 100)

        RequestsTestURLProtocol.handler = { request in
            let url = request.url!
            recordedQueries.mutate { $0.append(url.query ?? "") }
            return Self.encodeResponse(
                url: url,
                status: 200,
                value: RequestsListResponse(
                    requests: [req],
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: 1, totalPages: 1),
                    statusCounts: RequestStatusCounts(all: 1, pending: 0, active: 0, partialFailed: 0, completed: 1, declined: 0),
                    hiddenCount: 1
                )
            )
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: RequestsMockSSE(), sleep: { _ in })
        let store = RequestsStore(apiClient: apiClient)
        store.attach(user: standardUser, server: server, token: "tok", liveStore: liveStore)

        // Default is createdAt DESC on active
        await store.loadInitialIfNeeded()
        XCTAssertEqual(store.sortBy, .createdAt)
        XCTAssertEqual(store.sortDir, .desc)
        XCTAssertTrue(recordedQueries.value.last?.contains("sortBy=createdAt") == true)
        XCTAssertTrue(recordedQueries.value.last?.contains("sortDir=desc") == true)

        // Non-admin cannot switch to username sort
        await store.setSort(by: .username)
        XCTAssertEqual(store.sortBy, .createdAt)

        // Active view rejects hiddenAt sort
        await store.setSort(by: .hiddenAt)
        XCTAssertEqual(store.sortBy, .createdAt)

        // Switch to title ASC
        await store.setSort(by: .title, dir: .asc)
        XCTAssertEqual(store.sortBy, .title)
        XCTAssertEqual(store.sortDir, .asc)
        XCTAssertTrue(recordedQueries.value.last?.contains("sortBy=title") == true)
        XCTAssertTrue(recordedQueries.value.last?.contains("sortDir=asc") == true)

        // Hidden view allows hiddenAt; returning to Active auto-resets hiddenAt -> createdAt
        await store.setVisibility(.hidden)
        await store.setSort(by: .hiddenAt, dir: .desc)
        XCTAssertEqual(store.sortBy, .hiddenAt)
        await store.setVisibility(.active)
        XCTAssertEqual(store.sortBy, .createdAt, "Leaving Hidden view must reset hiddenAt sort to createdAt")

        store.detach(from: liveStore)
    }

    func testBulkHideAndUnhideSelectionStateSkippedFeedbackUndoAndAutoReturn() async {
        let reqFinishedA = Self.makeRequest(id: 201, title: "Alpha", status: .available, createdAt: 100)
        let reqFinishedB = Self.makeRequest(id: 202, title: "Bravo", status: .declined, createdAt: 200)
        let reqPending = Self.makeRequest(id: 203, title: "Charlie Pending", status: .pending, createdAt: 300)
        let reqBecameActive = Self.makeRequest(id: 204, title: "Delta Race", status: .available, createdAt: 400)
        let all = [reqFinishedA, reqFinishedB, reqPending, reqBecameActive]
        let hiddenIDs = LockedBox<Set<Int>>([])
        let recordedCalls = LockedBox<[(method: String, path: String, body: String)]>([])

        RequestsTestURLProtocol.handler = { request in
            let url = request.url!
            let method = request.httpMethod ?? "GET"
            let body = Self.readBody(request)
            recordedCalls.mutate { $0.append((method: method, path: url.path, body: body)) }

            if method == "GET" && url.path == "/api/requests" {
                let visibility = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "visibility" })?.value ?? "active"
                let hidden = hiddenIDs.value
                let list: [RequestDTO] = visibility == "hidden"
                    ? all.filter { hidden.contains($0.id) }.map { $0.withHidden(true) }
                    : all.filter { !hidden.contains($0.id) }.map { $0.withHidden(false) }
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: RequestsListResponse(
                        requests: list,
                        pagination: PaginationMeta(page: 1, pageSize: 20, total: list.count, totalPages: 1),
                        statusCounts: RequestStatusCounts(all: list.count, pending: 1, active: 0, partialFailed: 0, completed: 2, declined: 1),
                        hiddenCount: hidden.count
                    )
                )
            }
            if method == "POST" && url.path == "/api/requests/bulk-hide" {
                let obj = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]) ?? [:]
                let ids = (obj["requestIds"] as? [Int]) ?? []
                // Simulate #204 transitioning back to active mid-flight -> server skips #204
                var hid: [Int] = []
                var skipped: [Int] = []
                for id in ids {
                    if id == 204 {
                        skipped.append(id)
                    } else {
                        hiddenIDs.mutate { _ = $0.insert(id) }
                        hid.append(id)
                    }
                }
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: BulkHideResponse(hiddenIds: hid, skippedIds: skipped, hiddenCount: hiddenIDs.value.count)
                )
            }
            if method == "POST" && url.path == "/api/requests/bulk-unhide" {
                let obj = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]) ?? [:]
                let ids = (obj["requestIds"] as? [Int]) ?? []
                var restored: [Int] = []
                for id in ids {
                    hiddenIDs.mutate {
                        if $0.remove(id) != nil {
                            restored.append(id)
                        }
                    }
                }
                return Self.encodeResponse(
                    url: url,
                    status: 200,
                    value: BulkUnhideResponse(unhiddenIds: restored, hiddenCount: hiddenIDs.value.count)
                )
            }
            return Self.json(url: url, status: 404, body: #"{"error":"Not found"}"#)
        }

        let apiClient = BroWatchAPIClient(protocolClasses: [RequestsTestURLProtocol.self])
        let liveStore = LiveSessionStore(apiClient: apiClient, sseClient: RequestsMockSSE(), sleep: { _ in })
        let store = RequestsStore(apiClient: apiClient)
        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        await store.loadInitialIfNeeded()

        // Active selection guards non-hideable pending item #203
        store.setSelecting(true)
        XCTAssertFalse(store.isSelectable(reqPending))
        store.toggleSelection(for: reqPending)
        XCTAssertTrue(store.selectedRequestIDs.isEmpty)

        store.selectAllLoaded()
        XCTAssertEqual(store.selectedRequestIDs, Set([201, 202, 204]))
        XCTAssertTrue(store.allSelectableLoadedAreSelected)

        // Bulk hide hides 201 & 202, skips 204, exits selection mode, surfaces skipped count + bulk undo
        let hid = await store.bulkHideSelected()
        XCTAssertTrue(hid)
        XCTAssertFalse(store.isSelecting)
        XCTAssertTrue(store.selectedRequestIDs.isEmpty)
        XCTAssertEqual(store.hiddenCount, 2)
        XCTAssertEqual(store.requests.map(\.id), [203, 204])
        XCTAssertTrue(store.feedbackBanner?.contains("Hid 2 requests") == true)
        XCTAssertTrue(store.feedbackBanner?.contains("1 skipped") == true)
        XCTAssertEqual(store.undoAction?.requestIds, [201, 202])

        // Undo calls POST /api/requests/bulk-unhide and restores both
        let undone = await store.performUndo()
        XCTAssertTrue(undone)
        XCTAssertEqual(store.hiddenCount, 0)
        XCTAssertEqual(store.requests.map(\.id), [201, 202, 203, 204])
        XCTAssertTrue(recordedCalls.value.contains { $0.method == "POST" && $0.path == "/api/requests/bulk-unhide" })

        // Hide 201 & 202 again, switch to Hidden view, Select All, Bulk Restore -> auto-returns to Active
        store.setSelecting(true)
        store.toggleSelection(for: reqFinishedA)
        store.toggleSelection(for: reqFinishedB)
        _ = await store.bulkHideSelected()
        XCTAssertEqual(store.hiddenCount, 2)

        await store.setVisibility(.hidden)
        XCTAssertEqual(store.requests.map(\.id), [201, 202])
        store.setSelecting(true)
        store.selectAllLoaded()
        XCTAssertEqual(store.selectedRequestIDs, Set([201, 202]))

        let restored = await store.bulkUnhideSelected()
        XCTAssertTrue(restored)
        XCTAssertEqual(store.hiddenCount, 0)
        XCTAssertEqual(store.visibility, .active, "Bulk restoring all hidden items must auto-return to Active view")
        XCTAssertEqual(store.requests.map(\.id), [201, 202, 203, 204])
        XCTAssertTrue(store.feedbackBanner?.contains("Restored 2 requests") == true)

        store.detach(from: liveStore)
    }

    // MARK: - Helpers

    nonisolated private static func makeRequest(
        id: Int,
        title: String,
        status: RequestStatus,
        createdAt: Int64,
        version: Int = 1
    ) -> RequestDTO {
        let itemStatus: RequestItemStatus = switch status {
        case .pending: .pending
        case .downloading: .downloading
        case .available: .available
        case .failed: .failed
        case .declined: .declined
        case .cancelled: .cancelled
        case .partial, .unknown: .pending
        }
        return RequestDTO(
            id: id,
            userId: 2,
            username: "alex",
            mediaType: .movie,
            imdbId: "tt1160419",
            title: title,
            year: "2024",
            posterUrl: nil,
            note: nil,
            status: status,
            fulfillmentMode: status == .available ? .external : nil,
            fulfillmentNote: nil,
            declineReason: nil,
            version: version,
            counts: RequestCounts(
                total: 1,
                available: status == .available ? 1 : 0,
                downloading: status == .downloading ? 1 : 0,
                pending: status == .pending ? 1 : 0,
                failed: status == .failed ? 1 : 0,
                declined: status == .declined ? 1 : 0,
                cancelled: status == .cancelled ? 1 : 0
            ),
            progress: status == .available ? 100 : 0,
            items: [
                RequestItemDTO(
                    id: id * 10 + 1,
                    requestId: id,
                    season: -1,
                    episode: -1,
                    episodeTitle: nil,
                    status: itemStatus,
                    fulfillmentMethod: status == .available ? .external : nil,
                    fulfillmentNote: nil,
                    declineReason: nil,
                    resolvedBy: nil,
                    resolvedAt: nil,
                    progress: status == .available ? 100 : 0,
                    createdAt: createdAt,
                    updatedAt: createdAt,
                    downloadId: nil
                )
            ],
            notifyTargets: nil,
            createdAt: createdAt,
            updatedAt: createdAt,
            hasOverlap: false,
            overlappingRequests: nil
        )
    }

    nonisolated private static func readBody(_ request: URLRequest) -> String {
        if let body = request.httpBody, let text = String(data: body, encoding: .utf8) {
            return text
        }
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            return String(data: data, encoding: .utf8) ?? ""
        }
        return ""
    }

    nonisolated private static func encodeResponse<T: Encodable>(url: URL, status: Int, value: T) -> (HTTPURLResponse, Data) {
        let data = (try? JSONEncoder().encode(value)) ?? Data("{}".utf8)
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, data)
    }

    nonisolated private static func json(url: URL, status: Int, body: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(body.utf8))
    }
}

// MARK: - Test Doubles

private final class RequestsTestURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let lock = NSLock()
    private nonisolated(unsafe) static var _handler: Handler?

    static var handler: Handler? {
        get { lock.lock(); defer { lock.unlock() }; return _handler }
        set { lock.lock(); _handler = newValue; lock.unlock() }
    }

    static func reset() {
        handler = nil
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let req = request
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let (response, data) = try handler(req)
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                self.client?.urlProtocol(self, didLoad: data)
                self.client?.urlProtocolDidFinishLoading(self)
            } catch {
                self.client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {}
}

private final class RequestsMockSSE: SSEStreaming, @unchecked Sendable {
    private let lock = NSLock()
    private nonisolated(unsafe) var _onStreamOpened: ((String, AsyncThrowingStream<SSEStreamMessage, Error>.Continuation) -> Void)?

    var onStreamOpened: ((String, AsyncThrowingStream<SSEStreamMessage, Error>.Continuation) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onStreamOpened }
        set { lock.lock(); _onStreamOpened = newValue; lock.unlock() }
    }

    func stream(baseURL: String, path: String, token: String) -> AsyncThrowingStream<SSEStreamMessage, Error> {
        AsyncThrowingStream { continuation in
            self.onStreamOpened?(path, continuation)
        }
    }
}

private final class AsyncGate: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    func waitBlocking(timeout: TimeInterval) {
        _ = semaphore.wait(timeout: .now() + timeout)
    }

    func open() {
        semaphore.signal()
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private nonisolated(unsafe) var _value: Value

    init(_ value: Value) {
        self._value = value
    }

    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    func set(_ newValue: Value) {
        lock.lock()
        _value = newValue
        lock.unlock()
    }

    func mutate(_ transform: (inout Value) -> Void) {
        lock.lock()
        transform(&_value)
        lock.unlock()
    }
}
