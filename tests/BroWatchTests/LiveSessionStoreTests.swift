import Foundation
import SwiftUI
import XCTest
@testable import BroWatch

@MainActor
final class LiveSessionStoreTests: XCTestCase {
    private let server = ServerProfile(name: "Home", baseURL: "https://watch.example.com")
    private let adminUser = AuthUser(id: 1, username: "admin", role: .admin)
    private let standardUser = AuthUser(id: 2, username: "alex", role: .user)

    override func setUp() {
        super.setUp()
        LiveStoreTestURLProtocol.reset()
    }

    // MARK: - Role Channel Routing & Initial Snapshot

    func testRoleRoutingAndInitialSnapshotRefresh() async {
        configureDefaultSnapshotStubs(creditsEnabled: true, balance: 7, unreadCount: 3)
        let mockSSE = MockSSEStreamer()
        let apiClient = BroWatchAPIClient(protocolClasses: [LiveStoreTestURLProtocol.self])
        let store = LiveSessionStore(
            apiClient: apiClient,
            sseClient: mockSSE,
            sleep: { _ in }
        )

        let adminConnected = expectation(description: "admin connected")
        mockSSE.onStreamOpened = { path, continuation in
            if path == "/api/downloads/events" {
                continuation.yield(.connected)
                adminConnected.fulfill()
            }
        }

        store.sync(user: adminUser, server: server, token: "admin-tok")
        await fulfillment(of: [adminConnected], timeout: 2)
        await waitUntil { store.creditSummary != nil && store.unreadNotificationCount == 3 }

        XCTAssertEqual(mockSSE.openedPaths, ["/api/downloads/events"])
        XCTAssertEqual(store.connectionState, .connected)
        XCTAssertTrue(store.creditsEnabled)
        XCTAssertEqual(store.unreadNotificationCount, 3)

        // Switch to standard user -> routes to /api/requests/events
        let userConnected = expectation(description: "user connected")
        mockSSE.onStreamOpened = { path, continuation in
            if path == "/api/requests/events" {
                continuation.yield(.connected)
                userConnected.fulfill()
            }
        }

        store.sync(user: standardUser, server: server, token: "user-tok")
        await fulfillment(of: [userConnected], timeout: 2)
        XCTAssertEqual(mockSSE.openedPaths, ["/api/downloads/events", "/api/requests/events"])
        store.disconnect()
    }

    // MARK: - ScenePhase Background vs Inactive

    func testScenePhaseInactiveDoesNotPauseWhileBackgroundPausesAndResumesWithRefresh() async {
        configureDefaultSnapshotStubs(creditsEnabled: true, balance: 5, unreadCount: 1)
        let mockSSE = MockSSEStreamer()
        let apiClient = BroWatchAPIClient(protocolClasses: [LiveStoreTestURLProtocol.self])
        let store = LiveSessionStore(
            apiClient: apiClient,
            sseClient: mockSSE,
            sleep: { _ in }
        )

        var refresherCalls = 0
        _ = store.registerReconnectRefresher {
            refresherCalls += 1
        }

        let firstConnect = expectation(description: "first connect")
        mockSSE.onStreamOpened = { _, continuation in
            continuation.yield(.connected)
            firstConnect.fulfill()
        }

        store.sync(user: adminUser, server: server, token: "tok")
        await fulfillment(of: [firstConnect], timeout: 2)
        await waitUntil { refresherCalls == 1 }

        // .inactive must NOT disconnect or pause SSE
        store.handleScenePhase(.inactive)
        XCTAssertEqual(store.connectionState, .connected)
        XCTAssertEqual(mockSSE.openedPaths.count, 1)

        // .background pauses SSE cleanly
        store.handleScenePhase(.background)
        XCTAssertEqual(store.connectionState, .paused)

        // Returning to .active reconnects and refreshes snapshots + revisions
        let secondConnect = expectation(description: "second connect")
        mockSSE.onStreamOpened = { _, continuation in
            continuation.yield(.connected)
            secondConnect.fulfill()
        }
        let priorRequestsRev = store.requestsRevision
        let priorDownloadsRev = store.downloadsRevision
        let priorHistoryRev = store.downloadsHistoryRevision

        store.handleScenePhase(.active)
        await fulfillment(of: [secondConnect], timeout: 2)
        await waitUntil { refresherCalls == 2 && store.requestsRevision == priorRequestsRev + 1 }

        // Give any stray duplicate refresh a brief window to surface if present
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(refresherCalls, 2, "Foreground resume should refresh exactly once, not duplicate on .connected")
        XCTAssertEqual(mockSSE.openedPaths.count, 2)
        XCTAssertEqual(store.connectionState, .connected)
        XCTAssertEqual(store.requestsRevision, priorRequestsRev + 1)
        XCTAssertEqual(store.downloadsRevision, priorDownloadsRev + 1)
        XCTAssertEqual(store.downloadsHistoryRevision, priorHistoryRev + 1)
        store.disconnect()
    }

    // MARK: - Backoff & Non-Auth HTTP Errors vs 401 Session Expiration

    func testHttpStatusRetriesWithBackoffAndResetsOnReconnect() async {
        configureDefaultSnapshotStubs(creditsEnabled: true, balance: 5, unreadCount: 0)
        let mockSSE = MockSSEStreamer()
        let apiClient = BroWatchAPIClient(protocolClasses: [LiveStoreTestURLProtocol.self])
        let recordedDelays = LockedBox<[TimeInterval]>([])
        var expiredCalled = false

        let store = LiveSessionStore(
            apiClient: apiClient,
            sseClient: mockSSE,
            sleep: { delay in
                recordedDelays.mutate { $0.append(delay) }
            },
            onSessionExpired: { _ in
                expiredCalled = true
            }
        )

        var refresherCalls = 0
        _ = store.registerReconnectRefresher {
            refresherCalls += 1
        }

        let openCount = LockedBox(0)
        let thirdConnect = expectation(description: "reconnected on third attempt")
        mockSSE.onStreamOpened = { _, continuation in
            var current = 0
            openCount.mutate {
                $0 += 1
                current = $0
            }
            if current == 1 {
                continuation.finish(throwing: SSEError.httpStatus(502, "Bad Gateway"))
            } else if current == 2 {
                continuation.finish(throwing: SSEError.transport("Connection reset"))
            } else {
                continuation.yield(.connected)
                thirdConnect.fulfill()
            }
        }

        store.sync(user: standardUser, server: server, token: "tok")
        await fulfillment(of: [thirdConnect], timeout: 3)
        await waitUntil { store.connectionState == .connected && refresherCalls >= 2 && store.requestsRevision >= 1 }

        XCTAssertEqual(recordedDelays.value, [1.0, 2.0])
        XCTAssertFalse(expiredCalled)
        XCTAssertEqual(store.connectionState, .connected)
        XCTAssertGreaterThanOrEqual(refresherCalls, 2)
        XCTAssertGreaterThanOrEqual(store.requestsRevision, 1)
        XCTAssertGreaterThanOrEqual(store.creditsRevision, 1)
        XCTAssertGreaterThanOrEqual(store.notificationsRevision, 1)
        store.disconnect()
    }

    func testSSE401SessionExpiredStopsReconnectLoopAndNotifiesHandler() async {
        configureDefaultSnapshotStubs(creditsEnabled: false, balance: nil, unreadCount: 0)
        let mockSSE = MockSSEStreamer()
        let apiClient = BroWatchAPIClient(protocolClasses: [LiveStoreTestURLProtocol.self])
        let expiredExpectation = expectation(description: "session expired called")
        var expiredServerID: UUID?
        let sleepCalls = LockedBox(0)

        let store = LiveSessionStore(
            apiClient: apiClient,
            sseClient: mockSSE,
            sleep: { _ in sleepCalls.mutate { $0 += 1 } },
            onSessionExpired: { serverID in
                expiredServerID = serverID
                expiredExpectation.fulfill()
            }
        )

        mockSSE.onStreamOpened = { _, continuation in
            continuation.finish(throwing: SSEError.sessionExpired)
        }

        store.sync(user: standardUser, server: server, token: "expired-tok")
        await fulfillment(of: [expiredExpectation], timeout: 2)

        XCTAssertEqual(expiredServerID, server.id)
        XCTAssertEqual(store.connectionState, .disconnected)
        XCTAssertEqual(mockSSE.openedPaths.count, 1)
        XCTAssertEqual(sleepCalls.value, 0)
    }

    // MARK: - Reducers, Deduplication, and Pluggable Slice Dispatch

    func testNotificationAndCreditReducersAndPluggableSliceDispatch() async {
        configureDefaultSnapshotStubs(creditsEnabled: true, balance: 5, unreadCount: 0)
        let mockSSE = MockSSEStreamer()
        let apiClient = BroWatchAPIClient(protocolClasses: [LiveStoreTestURLProtocol.self])
        let store = LiveSessionStore(
            apiClient: apiClient,
            sseClient: mockSSE,
            sleep: { _ in }
        )

        var sliceEvents: [SSEEvent] = []
        let sliceID = store.registerSliceHandler { event in
            sliceEvents.append(event)
        }

        let streamRef = LockedBox<AsyncThrowingStream<SSEStreamMessage, Error>.Continuation?>(nil)
        let connectedExp = expectation(description: "connected")
        mockSSE.onStreamOpened = { _, continuation in
            streamRef.set(continuation)
            continuation.yield(.connected)
            connectedExp.fulfill()
        }

        store.sync(user: adminUser, server: server, token: "tok")
        await fulfillment(of: [connectedExp], timeout: 2)
        await waitUntil { store.creditSummary != nil }

        // 1. notification.created for current user
        let createdPayload = """
        {"userId":1,"unreadCount":1,"notification":{"id":10,"userId":1,"category":"request_created","requestId":42,"title":"New Request","body":"Dune requested","metadata":{"imdbId":"tt1160419"},"readAt":null,"createdAt":1700000100000}}
        """
        streamRef.value?.yield(.event(SSEEvent(event: "notification.created", data: createdPayload, id: nil)))

        // Duplicate notification id 10 with updated title should deduplicate rather than duplicate
        let duplicatePayload = """
        {"userId":1,"unreadCount":1,"notification":{"id":10,"userId":1,"category":"request_created","requestId":42,"title":"New Request Updated","body":"Dune requested","metadata":{},"readAt":null,"createdAt":1700000100000}}
        """
        streamRef.value?.yield(.event(SSEEvent(event: "notification.created", data: duplicatePayload, id: nil)))

        // Notification for another user (userId: 99) must be ignored
        let otherUserPayload = """
        {"userId":99,"unreadCount":5,"notification":{"id":11,"userId":99,"category":"request_created","requestId":99,"title":"Other","body":"Ignore","metadata":{},"readAt":null,"createdAt":1700000200000}}
        """
        streamRef.value?.yield(.event(SSEEvent(event: "notification.created", data: otherUserPayload, id: nil)))

        // 2. notification.read
        let readPayload = """
        {"userId":1,"notificationId":10,"all":false,"readAt":1700000300000,"unreadCount":0}
        """
        streamRef.value?.yield(.event(SSEEvent(event: "notification.read", data: readPayload, id: nil)))

        // 3. credits.updated
        let creditsPayload = """
        {"userId":1,"creditSummary":{"enabled":true,"unlimited":false,"balance":3,"dailyAllowance":5,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":"2026-12-25","nextRefillAt":1798243200000}}
        """
        streamRef.value?.yield(.event(SSEEvent(event: "credits.updated", data: creditsPayload, id: nil)))

        // 4. request & download events bump revisions and flow to slice handlers
        streamRef.value?.yield(.event(SSEEvent(event: "request.updated", data: #"{"requestId":42}"#, id: nil)))
        streamRef.value?.yield(.event(SSEEvent(event: "download.progress", data: #"{"downloadId":5}"#, id: nil)))
        streamRef.value?.yield(.event(SSEEvent(event: "download.completed", data: #"{"downloadId":5}"#, id: nil)))

        await waitUntil { sliceEvents.count == 8 }

        XCTAssertEqual(store.notifications.count, 1)
        XCTAssertEqual(store.notifications[0].id, 10)
        XCTAssertEqual(store.notifications[0].title, "New Request Updated")
        XCTAssertEqual(store.notifications[0].readAt, 1700000300000)
        XCTAssertEqual(store.unreadNotificationCount, 0)
        XCTAssertEqual(store.creditSummary?.balance, 3)
        XCTAssertEqual(store.requestsRevision, 2)
        XCTAssertEqual(store.downloadsRevision, 2)
        XCTAssertEqual(store.downloadsHistoryRevision, 1)

        // Badge counter clamping
        store.setActiveDownloadCount(4)
        store.setPendingRequestCount(-3)
        XCTAssertEqual(store.activeDownloadCount, 4)
        XCTAssertEqual(store.pendingRequestCount, 0)

        // Unregister slice handler stops future delivery
        store.unregisterSliceHandler(sliceID)
        streamRef.value?.yield(.event(SSEEvent(event: "request.created", data: #"{"requestId":43}"#, id: nil)))
        await waitUntil { store.requestsRevision == 3 }
        XCTAssertEqual(sliceEvents.count, 8)

        store.disconnect()
    }

    func testCreditsConfigUpdatedAndNotificationReadAllAndDisconnectClearsData() async {
        configureDefaultSnapshotStubs(creditsEnabled: true, balance: 5, unreadCount: 2)
        let mockSSE = MockSSEStreamer()
        let apiClient = BroWatchAPIClient(protocolClasses: [LiveStoreTestURLProtocol.self])
        let store = LiveSessionStore(
            apiClient: apiClient,
            sseClient: mockSSE,
            sleep: { _ in }
        )

        let streamRef = LockedBox<AsyncThrowingStream<SSEStreamMessage, Error>.Continuation?>(nil)
        let connectedExp = expectation(description: "connected")
        mockSSE.onStreamOpened = { _, continuation in
            streamRef.set(continuation)
            continuation.yield(.connected)
            connectedExp.fulfill()
        }

        store.sync(user: standardUser, server: server, token: "tok")
        await fulfillment(of: [connectedExp], timeout: 2)
        await waitUntil { store.creditSummary != nil }
        XCTAssertTrue(store.creditsEnabled)

        // Seed two unread notifications then mark all read via SSE
        let n1 = """
        {"userId":2,"unreadCount":1,"notification":{"id":20,"userId":2,"category":"request_created","requestId":1,"title":"A","body":"B","metadata":{},"readAt":null,"createdAt":100}}
        """
        let n2 = """
        {"userId":2,"unreadCount":2,"notification":{"id":21,"userId":2,"category":"request_resolved","requestId":2,"title":"C","body":"D","metadata":{},"readAt":null,"createdAt":200}}
        """
        streamRef.value?.yield(.event(SSEEvent(event: "notification.created", data: n1, id: nil)))
        streamRef.value?.yield(.event(SSEEvent(event: "notification.created", data: n2, id: nil)))
        await waitUntil { store.notifications.count == 2 && store.unreadNotificationCount == 2 }

        let readAll = """
        {"userId":2,"notificationId":null,"all":true,"readAt":500,"unreadCount":0}
        """
        streamRef.value?.yield(.event(SSEEvent(event: "notification.read", data: readAll, id: nil)))
        await waitUntil { store.unreadNotificationCount == 0 && store.notifications.allSatisfy(\.isRead) }

        // credits.config_updated toggles enabled immediately and refreshes credits
        configureDefaultSnapshotStubs(creditsEnabled: false, balance: 5, unreadCount: 0)
        streamRef.value?.yield(.event(SSEEvent(event: "credits.config_updated", data: #"{"enabled":false}"#, id: nil)))
        await waitUntil { !store.creditsEnabled }
        XCTAssertFalse(store.creditsEnabled)

        // Disconnect clears cached state
        store.disconnect(clearData: true)
        XCTAssertNil(store.creditSummary)
        XCTAssertTrue(store.notifications.isEmpty)
        XCTAssertEqual(store.unreadNotificationCount, 0)
        XCTAssertEqual(store.connectionState, .disconnected)
    }

    func testApplyCreditSummaryWithBumpRevisionFalsePreventsSelfRefreshLoop() {
        let mockSSE = MockSSEStreamer()
        let apiClient = BroWatchAPIClient(protocolClasses: [LiveStoreTestURLProtocol.self])
        let store = LiveSessionStore(
            apiClient: apiClient,
            sseClient: mockSSE,
            sleep: { _ in }
        )

        let summary = CreditSummaryDTO(
            enabled: true, unlimited: false, balance: 4, dailyAllowance: 5,
            dailyAllowanceOverride: nil, defaultDailyCredits: 5,
            serverTimezone: "UTC", lastRefillDay: "2026-12-25", nextRefillAt: 1_798_243_200_000
        )

        let initialRev = store.creditsRevision
        store.applyCreditSummary(summary, bumpRevision: false)
        XCTAssertEqual(store.creditSummary, summary)
        XCTAssertEqual(store.creditsRevision, initialRev, "Sheet snapshot sync must not increment creditsRevision")

        store.applyCreditSummary(summary, bumpRevision: true)
        XCTAssertEqual(store.creditsRevision, initialRev + 1)
    }

    func testDownloadSSERefreshesRequestsForAdminOnlyAndEagerPendingCountAndCleanTeardown() async throws {
        let pendingCountBox = LockedBox(4)
        LiveStoreTestURLProtocol.handler = { request in
            let url = request.url!
            switch url.path {
            case "/api/credits/me":
                let body = #"{"enabled":true,"unlimited":true,"balance":null,"dailyAllowance":null,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":null,"nextRefillAt":null,"entries":[],"pagination":{"page":1,"pageSize":1,"total":0,"totalPages":1}}"#
                return Self.jsonResponse(url: url, status: 200, body: body)
            case "/api/notifications":
                let body = #"{"notifications":[{"id":77,"userId":1,"category":"request_created","requestId":12,"title":"Fresh","body":"Body","metadata":{},"readAt":null,"createdAt":900}],"unreadCount":1,"pagination":{"page":1,"pageSize":20,"total":1,"totalPages":1}}"#
                return Self.jsonResponse(url: url, status: 200, body: body)
            case "/api/requests":
                let pending = pendingCountBox.value
                let body = #"{"requests":[],"pagination":{"page":1,"pageSize":1,"total":\#(pending),"totalPages":1},"statusCounts":{"all":\#(pending),"pending":\#(pending),"active":0,"partialFailed":0,"completed":0,"declined":0}}"#
                return Self.jsonResponse(url: url, status: 200, body: body)
            default:
                return Self.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
        }

        let mockSSE = MockSSEStreamer()
        let apiClient = BroWatchAPIClient(protocolClasses: [LiveStoreTestURLProtocol.self])
        let store = LiveSessionStore(
            apiClient: apiClient,
            sseClient: mockSSE,
            pendingRequestsDebounceSeconds: 0.02,
            sleep: { _ in }
        )

        var sliceEventCount = 0
        var reconnectCallCount = 0
        _ = store.registerSliceHandler { _ in sliceEventCount += 1 }
        _ = store.registerReconnectRefresher { reconnectCallCount += 1 }

        let streamRef = LockedBox<AsyncThrowingStream<SSEStreamMessage, Error>.Continuation?>(nil)
        let adminConnected = expectation(description: "admin connected")
        mockSSE.onStreamOpened = { _, continuation in
            streamRef.set(continuation)
            continuation.yield(.connected)
            adminConnected.fulfill()
        }

        // H10: eager pendingRequestCount populated on initial sync
        store.sync(user: adminUser, server: server, token: "admin-tok")
        await fulfillment(of: [adminConnected], timeout: 2)
        await waitUntil { store.pendingRequestCount == 4 && reconnectCallCount == 1 }
        XCTAssertEqual(store.pendingRequestCount, 4)

        // H11: fetchNotificationsPageOne syncs liveStore.notifications & unreadNotificationCount
        let pageOne = try await store.fetchNotificationsPageOne()
        XCTAssertEqual(pageOne.unreadCount, 1)
        XCTAssertEqual(store.unreadNotificationCount, 1)
        XCTAssertEqual(store.notifications.map(\.id), [77])

        // H9: download.progress with requestId bumps requestsRevision; without requestId does not
        let revBefore = store.requestsRevision
        streamRef.value?.yield(.event(SSEEvent(event: "download.progress", data: #"{"downloadId":1}"#, id: nil)))
        streamRef.value?.yield(.event(SSEEvent(event: "download.progress", data: #"{"downloadId":1,"requestId":12}"#, id: nil)))
        streamRef.value?.yield(.event(SSEEvent(event: "download.queued", data: #"{"downloadId":2,"requestId":12}"#, id: nil)))
        pendingCountBox.set(2)
        streamRef.value?.yield(.event(SSEEvent(event: "download.failed", data: #"{"downloadId":2,"requestId":12}"#, id: nil)))
        await waitUntil { store.requestsRevision == revBefore + 3 && store.pendingRequestCount == 2 }
        XCTAssertEqual(store.requestsRevision, revBefore + 3)
        XCTAssertEqual(store.pendingRequestCount, 2)

        // M17: single-item notification.read records read event even for page 2+ item ID not in top 20
        let page2Read = #"{"userId":1,"notificationId":999,"all":false,"readAt":1700000999000,"unreadCount":1}"#
        streamRef.value?.yield(.event(SSEEvent(event: "notification.read", data: page2Read, id: nil)))
        await waitUntil { store.recentReadEvents.last?.notificationId == 999 }
        XCTAssertEqual(store.recentReadEvents.last?.readAt, 1_700_000_999_000)

        // H15: disconnect(clearData: true) clears sliceHandlers & reconnectRefreshers
        let sliceBeforeDisconnect = sliceEventCount
        store.disconnect(clearData: true)
        XCTAssertTrue(store.recentReadEvents.isEmpty)

        // Re-sync as non-admin user: old handlers must NOT fire, and download.* must be gated out
        let userConnected = expectation(description: "user connected")
        mockSSE.onStreamOpened = { _, continuation in
            streamRef.set(continuation)
            continuation.yield(.connected)
            userConnected.fulfill()
        }
        store.sync(user: standardUser, server: server, token: "user-tok")
        await fulfillment(of: [userConnected], timeout: 2)
        await waitUntil { store.connectionState == .connected }

        let userRevBefore = store.requestsRevision
        let userDownloadsRevBefore = store.downloadsRevision
        streamRef.value?.yield(.event(SSEEvent(event: "download.queued", data: #"{"downloadId":9,"requestId":12}"#, id: nil)))
        streamRef.value?.yield(.event(SSEEvent(event: "download.progress", data: #"{"downloadId":9,"requestId":12}"#, id: nil)))
        streamRef.value?.yield(.event(SSEEvent(event: "request.updated", data: #"{"requestId":12}"#, id: nil)))
        await waitUntil { store.requestsRevision == userRevBefore + 1 }
        try? await Task.sleep(for: .milliseconds(40))

        XCTAssertEqual(store.requestsRevision, userRevBefore + 1, "Non-admin should ignore download.* events")
        XCTAssertEqual(store.downloadsRevision, userDownloadsRevBefore, "Non-admin should ignore download.* events")
        XCTAssertEqual(sliceEventCount, sliceBeforeDisconnect, "Cleared slice handler must not fire after disconnect(clearData: true)")
        XCTAssertEqual(reconnectCallCount, 1, "Cleared reconnect refresher must not fire after disconnect(clearData: true)")

        // H15 re-attach invariant: RequestsStore & DownloadsStore must re-register after disconnect(clearData: true) even with identical context
        let requestsStore = RequestsStore(apiClient: apiClient, lifecycleDebounceSeconds: 0, progressThrottleSeconds: 0)
        let downloadsStore = DownloadsStore(apiClient: apiClient, sseDebounceSeconds: 0)
        requestsStore.attach(user: adminUser, server: server, token: "admin-tok", liveStore: store)
        downloadsStore.attach(user: adminUser, server: server, token: "admin-tok", liveStore: store)

        store.disconnect(clearData: true)
        XCTAssertFalse(store.isSliceHandlerRegistered(UUID()))

        let reattachedConnected = expectation(description: "reattached connected")
        mockSSE.onStreamOpened = { _, continuation in
            streamRef.set(continuation)
            continuation.yield(.connected)
            reattachedConnected.fulfill()
        }

        // Re-attach with the exact same context after disconnect(clearData: true)
        requestsStore.attach(user: adminUser, server: server, token: "admin-tok", liveStore: store)
        downloadsStore.attach(user: adminUser, server: server, token: "admin-tok", liveStore: store)
        store.sync(user: adminUser, server: server, token: "admin-tok")
        await fulfillment(of: [reattachedConnected], timeout: 2)
        await waitUntil { store.connectionState == .connected }

        let beforeReattachSSE = store.requestsRevision
        streamRef.value?.yield(.event(SSEEvent(event: "request.updated", data: #"{"requestId":42}"#, id: nil)))
        await waitUntil { store.requestsRevision == beforeReattachSSE + 1 }
        XCTAssertEqual(store.requestsRevision, beforeReattachSSE + 1)
        // Verify slice handler was re-registered (not silently skipped on identical context)
        let requestsReattachedHandlerCheck = expectation(description: "requests store refreshed after re-attach")
        requestsReattachedHandlerCheck.assertForOverFulfill = false
        let previousHandler = LiveStoreTestURLProtocol.handler
        LiveStoreTestURLProtocol.handler = { request in
            if request.url?.path == "/api/requests", request.url?.query?.contains("pageSize=20") == true {
                requestsReattachedHandlerCheck.fulfill()
                return Self.jsonResponse(
                    url: request.url!,
                    status: 200,
                    body: #"{"requests":[],"pagination":{"page":1,"pageSize":20,"total":0,"totalPages":1},"statusCounts":{"all":0,"pending":0,"active":0,"partialFailed":0,"completed":0,"declined":0}}"#
                )
            }
            return previousHandler?(request) ?? Self.jsonResponse(url: request.url!, status: 404, body: #"{"error":"Not found"}"#)
        }
        streamRef.value?.yield(.event(SSEEvent(event: "request.created", data: #"{"requestId":43}"#, id: nil)))
        await fulfillment(of: [requestsReattachedHandlerCheck], timeout: 2)

        requestsStore.detach(from: store)
        downloadsStore.detach(from: store)
        store.disconnect()
    }

    func testEmailConfigHydrationRefreshAllAndVisibilitySSE() async {
        let serverEmailEnabled = LockedBox(false)
        LiveStoreTestURLProtocol.handler = { request in
            let url = request.url!
            switch url.path {
            case "/api/auth/me":
                return Self.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":2,"username":"alex","role":"user"},"emailEnabled":\#(serverEmailEnabled.value)}"#
                )
            case "/api/credits/me":
                return Self.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"enabled":false,"unlimited":false,"balance":null,"dailyAllowance":null,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":null,"nextRefillAt":null,"entries":[],"pagination":{"page":1,"pageSize":1,"total":0,"totalPages":1}}"#
                )
            case "/api/notifications":
                return Self.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"notifications":[],"unreadCount":0,"pagination":{"page":1,"pageSize":20,"total":0,"totalPages":1}}"#
                )
            case "/api/requests":
                return Self.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"requests":[],"pagination":{"page":1,"pageSize":200,"total":0,"totalPages":1},"statusCounts":{"all":0,"pending":0,"active":0,"partialFailed":0,"completed":0,"declined":0},"hiddenCount":0}"#
                )
            default:
                return Self.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
        }

        let mockSSE = MockSSEStreamer()
        let apiClient = BroWatchAPIClient(protocolClasses: [LiveStoreTestURLProtocol.self])
        let store = LiveSessionStore(apiClient: apiClient, sseClient: mockSSE, sleep: { _ in })

        let streamRef = LockedBox<AsyncThrowingStream<SSEStreamMessage, Error>.Continuation?>(nil)
        let connectedExp = expectation(description: "connected")
        mockSSE.onStreamOpened = { _, continuation in
            streamRef.set(continuation)
            continuation.yield(.connected)
            connectedExp.fulfill()
        }

        // Hydrate from sync(..., emailEnabled: false)
        store.sync(user: standardUser, server: server, token: "user-tok", emailEnabled: false)
        await fulfillment(of: [connectedExp], timeout: 2)
        XCTAssertFalse(store.emailEnabled)

        // SSE email.config_updated flips emailEnabled live
        let initialRev = store.emailConfigRevision
        streamRef.value?.yield(.event(SSEEvent(event: "email.config_updated", data: #"{"enabled":true}"#, id: nil)))
        await waitUntil { store.emailEnabled == true && store.emailConfigRevision == initialRev + 1 }
        XCTAssertTrue(store.emailEnabled)

        // refreshAll() reconciles emailEnabled from GET /api/auth/me
        serverEmailEnabled.set(false)
        await store.refreshAll(triggerRevisions: false)
        XCTAssertFalse(store.emailEnabled)

        // request.visibility_updated ignores other users, bumps requestsRevision for current user
        let beforeVisRev = store.requestsRevision
        streamRef.value?.yield(.event(SSEEvent(
            event: "request.visibility_updated",
            data: #"{"userId":999,"requestId":41,"hidden":true,"hiddenCount":1}"#,
            id: nil
        )))
        try? await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(store.requestsRevision, beforeVisRev)

        streamRef.value?.yield(.event(SSEEvent(
            event: "request.visibility_updated",
            data: #"{"userId":2,"requestId":41,"hidden":true,"hiddenCount":1}"#,
            id: nil
        )))
        await waitUntil { store.requestsRevision == beforeVisRev + 1 }
        XCTAssertEqual(store.requestsRevision, beforeVisRev + 1)

        store.disconnect(clearData: true)
        XCTAssertTrue(store.emailEnabled)
    }

    // MARK: - Helpers

    private func configureDefaultSnapshotStubs(creditsEnabled: Bool, balance: Int?, unreadCount: Int) {
        let balanceJSON = balance.map(String.init) ?? "null"
        LiveStoreTestURLProtocol.handler = { request in
            let url = request.url!
            switch url.path {
            case "/api/credits/me":
                let body = """
                {"enabled":\(creditsEnabled),"unlimited":false,"balance":\(balanceJSON),"dailyAllowance":10,"dailyAllowanceOverride":null,"defaultDailyCredits":10,"serverTimezone":"UTC","lastRefillDay":"2026-12-25","nextRefillAt":1798243200000,"entries":[],"pagination":{"page":1,"pageSize":1,"total":0,"totalPages":1}}
                """
                return Self.jsonResponse(url: url, status: 200, body: body)
            case "/api/notifications":
                let body = """
                {"notifications":[],"unreadCount":\(unreadCount),"pagination":{"page":1,"pageSize":20,"total":0,"totalPages":1}}
                """
                return Self.jsonResponse(url: url, status: 200, body: body)
            default:
                return Self.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
        }
    }

    nonisolated private static func jsonResponse(url: URL, status: Int, body: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(body.utf8))
    }

    private func waitUntil(timeout: TimeInterval = 2.0, condition: @escaping () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(15))
        }
    }
}

private final class MockSSEStreamer: SSEStreaming, @unchecked Sendable {
    private let lock = NSLock()
    private var _openedPaths: [String] = []
    var onStreamOpened: (@Sendable (String, AsyncThrowingStream<SSEStreamMessage, Error>.Continuation) -> Void)?

    var openedPaths: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _openedPaths
    }

    func stream(baseURL: String, path: String, token: String) -> AsyncThrowingStream<SSEStreamMessage, Error> {
        lock.lock()
        _openedPaths.append(path)
        let handler = onStreamOpened
        lock.unlock()

        return AsyncThrowingStream { continuation in
            handler?(path, continuation)
        }
    }
}

private final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T

    init(_ value: T) {
        self._value = value
    }

    var value: T {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    func set(_ newValue: T) {
        lock.lock()
        _value = newValue
        lock.unlock()
    }

    func mutate(_ transform: (inout T) -> Void) {
        lock.lock()
        transform(&_value)
        lock.unlock()
    }
}

private final class LiveStoreTestURLProtocol: URLProtocol, @unchecked Sendable {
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

    static func reset() {
        handler = nil
    }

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
