import Foundation
import XCTest
@testable import BroWatch

@MainActor
final class DownloadsTests: XCTestCase {
    private let server = ServerProfile(name: "Home", baseURL: "https://watch.example.com")
    private let adminUser = AuthUser(id: 1, username: "admin", role: .admin)

    override func setUp() {
        super.setUp()
        DownloadsTestURLProtocol.reset()
    }

    // MARK: - Formatting, Percent & History Deduplication

    func testDownloadPercentSpeedETAAndTelemetryFormatting() {
        let downloading = makeDownload(
            id: 1,
            status: .downloading,
            downloadedBytes: 500_000_000,
            totalBytes: 2_000_000_000,
            speedBytes: 12_582_912, // 12.0 MB/s
            etaSeconds: 125
        )
        XCTAssertEqual(DownloadUtils.computePercent(for: downloading), 25)
        XCTAssertEqual(DownloadUtils.statusTelemetry(for: downloading), "12.0 MB/s · 2m 5s left")

        let fallbackExpected = makeDownload(
            id: 2,
            status: .queued,
            expectedBytes: 1_000,
            downloadedBytes: 250,
            totalBytes: 0,
            speedBytes: 0,
            etaSeconds: nil
        )
        XCTAssertEqual(DownloadUtils.computePercent(for: fallbackExpected), 25)
        XCTAssertEqual(DownloadStatus.queued.displayLabel, "Queuing")
        XCTAssertEqual(DownloadUtils.statusTelemetry(for: fallbackExpected), "Queuing…")

        let completed = makeDownload(id: 3, status: .completed, downloadedBytes: 0, totalBytes: 0)
        XCTAssertEqual(DownloadUtils.computePercent(for: completed), 100)

        let moving = makeDownload(id: 4, status: .moving)
        XCTAssertEqual(DownloadUtils.statusTelemetry(for: moving), "Moving atomically to library…")

        let validating = makeDownload(id: 5, status: .validating)
        XCTAssertEqual(DownloadUtils.statusTelemetry(for: validating), "Validating media container…")
    }

    func testHistoryPaginationDeduplicationByID() {
        let older = makeDownload(id: 10, status: .completed, createdAt: 1_700_000_100_000)
        let midOld = makeDownload(id: 11, status: .failed, errorMessage: "Old error", createdAt: 1_700_000_200_000)
        let midUpdated = makeDownload(id: 11, status: .completed, errorMessage: nil, createdAt: 1_700_000_200_000)
        let newest = makeDownload(id: 12, status: .cancelled, createdAt: 1_700_000_300_000)

        let merged = DownloadUtils.mergeHistoryPaginated(existing: [midOld, older], incoming: [newest, midUpdated])
        XCTAssertEqual(merged.map(\.id), [12, 11, 10])
        XCTAssertEqual(merged[1].status, .completed)
        XCTAssertNil(merged[1].errorMessage)
    }

    // MARK: - Dual Single vs Batch POST /api/downloads + Non-Retry / In-Flight Guard

    func testSingleAndBatchEnqueueEncodingDecodingAndNoIdempotencyHeader() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let recordedIdempotencyHeaders = DownloadsLockedBox<[String?]>([])
        let recordedHasItemsKey = DownloadsLockedBox<[Bool]>([])

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            recordedIdempotencyHeaders.mutate { $0.append(request.value(forHTTPHeaderField: "Idempotency-Key")) }
            let bodyData = Self.readBody(from: request)
            let jsonObj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let isBatch = jsonObj["items"] != nil
            recordedHasItemsKey.mutate { $0.append(isBatch) }

            if isBatch {
                let batchRes = BatchDownloadResponse(downloads: [
                    Self.staticDownload(id: 101, title: "Severance", episodeKey: 1),
                    Self.staticDownload(id: 102, title: "Severance", episodeKey: 2),
                ])
                let data = try JSONEncoder().encode(batchRes)
                return (HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)!, data)
            } else {
                let singleRes = DownloadResponse(download: Self.staticDownload(id: 99, title: "Dune", episodeKey: -1))
                let data = try JSONEncoder().encode(singleRes)
                return (HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)!, data)
            }
        }

        let singlePayload = makeEnqueuePayload(title: "Dune")
        let singleRes = try await client.enqueueDownload(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: singlePayload
        )
        XCTAssertEqual(singleRes.download.id, 99)

        let batchRes = try await client.enqueueDownloadsBatch(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            items: [makeEnqueuePayload(title: "Severance", episode: 1), makeEnqueuePayload(title: "Severance", episode: 2)]
        )
        XCTAssertEqual(batchRes.downloads.map(\.id), [101, 102])
        XCTAssertEqual(recordedHasItemsKey.value, [false, true])
        XCTAssertEqual(recordedIdempotencyHeaders.value, [nil, nil])
    }

    func testDirectDownloadInFlightLockAndNoAutoRetryOnTimeout() async {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let store = DownloadsStore(apiClient: client)
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)

        let postCalls = DownloadsLockedBox<Int>(0)
        let firstCallEntered = expectation(description: "first enqueue started")
        let releaseFirstCall = DispatchSemaphore(value: 0)

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            if request.httpMethod == "POST", url.path == "/api/downloads" {
                let callNumber = postCalls.withValue { val -> Int in
                    val += 1
                    return val
                }

                if callNumber == 1 {
                    firstCallEntered.fulfill()
                    _ = releaseFirstCall.wait(timeout: .now() + 2)
                    throw URLError(.timedOut)
                }
            }
            return (
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(#"{"downloads":[]}"#.utf8)
            )
        }

        let payload = makeEnqueuePayload(title: "Dune")
        let firstTask = Task {
            try await store.enqueueDirectSingle(payload)
        }

        await fulfillment(of: [firstCallEntered], timeout: 2)
        XCTAssertTrue(store.isSubmittingEnqueue)

        // Concurrent second tap while in-flight must be rejected without issuing a second POST
        do {
            _ = try await store.enqueueDirectSingle(payload)
            XCTFail("Expected in-flight guard to reject concurrent submit")
        } catch let error as DownloadsSubmissionError {
            XCTAssertEqual(error, .alreadySubmitting)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        releaseFirstCall.signal()

        // First call times out -> must NOT auto-retry POST /api/downloads
        do {
            _ = try await firstTask.value
            XCTFail("Expected timeout failure")
        } catch {
            // expected
        }

        XCTAssertEqual(postCalls.value, 1)
        XCTAssertFalse(store.isSubmittingEnqueue)
    }

    // MARK: - Fulfill with Download Idempotency-Key + expectedVersion + 409 Discrimination

    func testFulfillIdempotencyKeyReuseOnTimeoutRegenerationOnEditAnd409Discrimination() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let capturedKeys = DownloadsLockedBox<[String?]>([])
        let attempt = DownloadsLockedBox<Int>(0)

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            capturedKeys.mutate { $0.append(request.value(forHTTPHeaderField: "Idempotency-Key")) }
            let currentAttempt = attempt.withValue { val -> Int in
                val += 1
                return val
            }

            switch currentAttempt {
            case 1:
                throw URLError(.timedOut)
            case 2:
                return (
                    HTTPURLResponse(url: url, statusCode: 409, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"error":"Idempotency key reused with different payload","code":"IDEMPOTENCY_CONFLICT"}"#.utf8)
                )
            case 3:
                return (
                    HTTPURLResponse(url: url, statusCode: 409, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"error":"Request version mismatch","code":"VERSION_CONFLICT"}"#.utf8)
                )
            default:
                return (
                    HTTPURLResponse(url: url, statusCode: 409, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"error":"Destination file already exists","code":"DESTINATION_EXISTS"}"#.utf8)
                )
            }
        }

        var tracker = FulfillDownloadIdempotencyTracker()
        let payloadA = FulfillRequestPayload(
            expectedVersion: 3,
            triggerJellyfinRefresh: true,
            dispositions: [
                FulfillDispositionPayload(
                    requestItemId: 10,
                    action: .download,
                    stream: FulfillStreamPayload(url: "https://cdn.example.com/a.mkv"),
                    destination: FulfillDestinationPayload(dir: "/media/movies", useJellyfinNaming: true, collisionPolicy: .error),
                    note: nil,
                    reason: nil
                )
            ]
        )

        // Attempt 1: timeout preserves key
        let key1 = tracker.key(for: 42, payload: payloadA)
        do {
            _ = try await client.fulfillRequestWithDownload(
                baseURL: server.baseURL,
                token: "tok",
                serverID: server.id,
                id: 42,
                payload: payloadA,
                idempotencyKey: key1
            )
            XCTFail("Expected timeout")
        } catch {
            tracker.finish(with: error)
        }

        // Attempt 2: identical retry reuses exact same key -> returns IDEMPOTENCY_CONFLICT
        let key2 = tracker.key(for: 42, payload: payloadA)
        XCTAssertEqual(key1, key2)
        do {
            _ = try await client.fulfillRequestWithDownload(
                baseURL: server.baseURL,
                token: "tok",
                serverID: server.id,
                id: 42,
                payload: payloadA,
                idempotencyKey: key2
            )
            XCTFail("Expected 409 IDEMPOTENCY_CONFLICT")
        } catch {
            let kind = FulfillConflictKind.classify(error)
            XCTAssertEqual(kind, .idempotencyConflict(message: "Idempotency key reused with different payload"))
            tracker.finish(with: error)
        }

        // Attempt 3: after IDEMPOTENCY_CONFLICT, key is regenerated -> VERSION_CONFLICT
        let key3 = tracker.key(for: 42, payload: payloadA)
        XCTAssertNotEqual(key2, key3)
        do {
            _ = try await client.fulfillRequestWithDownload(
                baseURL: server.baseURL,
                token: "tok",
                serverID: server.id,
                id: 42,
                payload: payloadA,
                idempotencyKey: key3
            )
            XCTFail("Expected 409 VERSION_CONFLICT")
        } catch {
            let kind = FulfillConflictKind.classify(error)
            XCTAssertEqual(kind, .versionConflict(message: "Request version mismatch"))
            tracker.finish(with: error)
        }

        // Attempt 4: payload edit generates a new key -> DESTINATION_EXISTS
        let payloadB = FulfillRequestPayload(
            expectedVersion: 4,
            triggerJellyfinRefresh: false,
            dispositions: payloadA.dispositions
        )
        let key4 = tracker.key(for: 42, payload: payloadB)
        XCTAssertNotEqual(key3, key4)
        do {
            _ = try await client.fulfillRequestWithDownload(
                baseURL: server.baseURL,
                token: "tok",
                serverID: server.id,
                id: 42,
                payload: payloadB,
                idempotencyKey: key4
            )
            XCTFail("Expected 409 DESTINATION_EXISTS")
        } catch {
            let kind = FulfillConflictKind.classify(error)
            XCTAssertEqual(kind, .destinationExists(message: "Destination file already exists"))
        }

        XCTAssertEqual(capturedKeys.value.count, 4)
        XCTAssertEqual(capturedKeys.value[0], capturedKeys.value[1])
        XCTAssertNotEqual(capturedKeys.value[1], capturedKeys.value[2])
    }

    // MARK: - SSE Progress Patching, Lifecycle Refresh & Badge Count

    func testSSEProgressPatchingLifecycleEventsAndActiveBadgeSync() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        let store = DownloadsStore(apiClient: client)

        let activeListBox = DownloadsLockedBox<[DownloadDTO]>([
            Self.staticDownload(id: 50, title: "Dune: Part Two", status: .queued, downloadedBytes: 0, totalBytes: 2_000_000_000)
        ])

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let statusParam = components?.queryItems?.first(where: { $0.name == "status" })?.value ?? ""

            if url.path == "/api/downloads" {
                let current = activeListBox.value

                let list = statusParam.contains("completed") ? [] : current
                let res = DownloadsListResponse(
                    downloads: list,
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: list.count, totalPages: 1)
                )
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
            }
            if url.path == "/api/credits/me" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"enabled":false,"unlimited":true,"balance":null,"dailyAllowance":null,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":null,"nextRefillAt":null,"entries":[],"pagination":{"page":1,"pageSize":1,"total":0,"totalPages":1}}"#.utf8))
            }
            if url.path == "/api/notifications" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"notifications":[],"unreadCount":0,"pagination":{"page":1,"pageSize":20,"total":0,"totalPages":1}}"#.utf8))
            }
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"ok":true}"#.utf8))
        }

        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        liveStore.sync(user: adminUser, server: server, token: "tok")
        try await Task.sleep(for: .milliseconds(50))
        await store.refreshActive(silent: false)

        XCTAssertEqual(store.activeDownloads.count, 1)
        XCTAssertEqual(liveStore.activeDownloadCount, 1)

        // Deliver SSE connected + download.progress event -> queued promotes to downloading, bytes/speed/eta patched, totalBytes kept if 0
        sse.yield(.connected)
        sse.yield(.event(SSEEvent(
            event: "download.progress",
            data: #"{"downloadId":50,"downloadedBytes":1000000000,"totalBytes":0,"speedBytes":10485760,"etaSeconds":95}"#,
            id: nil
        )))

        try await Task.sleep(for: .milliseconds(100))

        let patched = try XCTUnwrap(store.activeDownloads.first)
        XCTAssertEqual(patched.status, .downloading)
        XCTAssertEqual(patched.downloadedBytes, 1_000_000_000)
        XCTAssertEqual(patched.totalBytes, 2_000_000_000)
        XCTAssertEqual(patched.speedBytes, 10_485_760)
        XCTAssertEqual(patched.etaSeconds, 95)
        XCTAssertEqual(DownloadUtils.computePercent(for: patched), 50)

        // Lifecycle completion clears active list and drops LiveSessionStore.activeDownloadCount to 0
        activeListBox.set([])

        sse.yield(.event(SSEEvent(event: "download.completed", data: #"{"downloadId":50}"#, id: nil)))
        let completionDeadline = Date().addingTimeInterval(2)
        while Date() < completionDeadline && !store.activeDownloads.isEmpty {
            try? await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(store.activeDownloads.count, 0)
        XCTAssertEqual(liveStore.activeDownloadCount, 0)

        store.detach(from: liveStore)
        liveStore.disconnect()
    }

    func testDownloadsStoreCoalescesRapidSSELifecycleEvents() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        let store = DownloadsStore(apiClient: client, sseDebounceSeconds: 0.08)

        let activeRefreshCalls = DownloadsLockedBox<Int>(0)
        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            if url.path == "/api/downloads" {
                activeRefreshCalls.mutate { $0 += 1 }
                let data = try JSONEncoder().encode(DownloadsListResponse(downloads: [], pagination: nil))
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
            }
            if url.path == "/api/credits/me" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"enabled":false,"unlimited":true,"balance":null,"dailyAllowance":null,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":null,"nextRefillAt":null,"entries":[],"pagination":{"page":1,"pageSize":1,"total":0,"totalPages":1}}"#.utf8))
            }
            if url.path == "/api/requests" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"requests":[],"pagination":{"page":1,"pageSize":1,"total":0,"totalPages":1},"statusCounts":{"all":0,"pending":0,"active":0,"partialFailed":0,"completed":0,"declined":0}}"#.utf8))
            }
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"notifications":[],"unreadCount":0,"pagination":{"page":1,"pageSize":20,"total":0,"totalPages":1}}"#.utf8))
        }

        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        liveStore.sync(user: adminUser, server: server, token: "tok")
        sse.yield(.connected)
        try await Task.sleep(for: .milliseconds(30))

        let callsBefore = activeRefreshCalls.value
        for i in 1...5 {
            sse.yield(.event(SSEEvent(event: "download.queued", data: #"{"downloadId":\#(i)}"#, id: nil)))
        }

        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline && activeRefreshCalls.value == callsBefore {
            try? await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(120))

        XCTAssertEqual(activeRefreshCalls.value, callsBefore + 1, "Rapid download.queued burst must coalesce into one refresh")

        store.detach(from: liveStore)
        liveStore.disconnect()
    }

    func testPauseResumeCancelRetryAndDeleteDownloadMutations() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        let store = DownloadsStore(apiClient: client)

        let currentBox = DownloadsLockedBox<DownloadDTO>(
            Self.staticDownload(id: 77, title: "Interstellar", status: .downloading)
        )

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            switch (request.httpMethod, url.path) {
            case ("GET", "/api/downloads"):
                let dl = currentBox.value
                let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                let statusParam = components?.queryItems?.first(where: { $0.name == "status" })?.value ?? ""
                let match = statusParam.contains(dl.status.rawValue) ? [dl] : []
                let res = DownloadsListResponse(
                    downloads: match,
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: match.count, totalPages: 1)
                )
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
            case ("POST", "/api/downloads/77/pause"):
                let updated = currentBox.withValue { dl -> DownloadDTO in
                    dl.status = .paused
                    return dl
                }
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(DownloadResponse(download: updated)))
            case ("POST", "/api/downloads/77/resume"):
                let updated = currentBox.withValue { dl -> DownloadDTO in
                    dl.status = .downloading
                    return dl
                }
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(DownloadResponse(download: updated)))
            case ("POST", "/api/downloads/77/cancel"):
                let updated = currentBox.withValue { dl -> DownloadDTO in
                    dl.status = .cancelled
                    return dl
                }
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(DownloadResponse(download: updated)))
            case ("POST", "/api/downloads/77/retry"):
                let updated = currentBox.withValue { dl -> DownloadDTO in
                    dl.status = .queued
                    return dl
                }
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(DownloadResponse(download: updated)))
            case ("DELETE", "/api/downloads/77"):
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"ok":true}"#.utf8))
            default:
                return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data(#"{"error":"Not found"}"#.utf8))
            }
        }

        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        await store.refreshActive(silent: false)
        XCTAssertEqual(store.activeDownloads.first?.status, .downloading)

        let paused = await store.pauseDownload(id: 77)
        XCTAssertTrue(paused)
        XCTAssertEqual(store.activeDownloads.first?.status, .paused)

        let resumed = await store.resumeDownload(id: 77)
        XCTAssertTrue(resumed)
        XCTAssertEqual(store.activeDownloads.first?.status, .downloading)

        let cancelled = await store.cancelDownload(id: 77)
        XCTAssertTrue(cancelled)
        XCTAssertEqual(store.activeDownloads.count, 0)
        XCTAssertEqual(liveStore.activeDownloadCount, 0)
        XCTAssertEqual(store.historyDownloads.first?.status, .cancelled)

        let retried = await store.retryDownload(id: 77)
        XCTAssertTrue(retried)
        XCTAssertEqual(store.activeDownloads.first?.status, .queued)
        XCTAssertEqual(liveStore.activeDownloadCount, 1)

        // Cancel again then delete history entry
        _ = await store.cancelDownload(id: 77)
        let deleted = await store.deleteHistory(id: 77)
        XCTAssertTrue(deleted)
        XCTAssertTrue(store.historyDownloads.isEmpty)

        store.detach(from: liveStore)
    }

    // MARK: - H21 Parity Fixes (Sequence Guard, History Pruning, Pagination, SSE & Re-attach)

    func testRefreshActiveSequenceGuardPrunesHistoryAndPreventsStaleOverwrite() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        let store = DownloadsStore(apiClient: client)

        let activeCallCount = DownloadsLockedBox<Int>(0)
        let firstCallStarted = expectation(description: "slow first refreshActive started")
        let releaseFirstCall = DispatchSemaphore(value: 0)

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            let statusParam = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "status" })?.value ?? ""

            if url.path == "/api/downloads", statusParam.contains("completed") {
                let hist = [Self.staticDownload(id: 80, title: "Retried Movie", status: .failed)]
                let res = DownloadsListResponse(
                    downloads: hist,
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: 1, totalPages: 1)
                )
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
            }

            if url.path == "/api/downloads" {
                let n = activeCallCount.withValue { v -> Int in v += 1; return v }
                if n == 1 {
                    firstCallStarted.fulfill()
                    _ = releaseFirstCall.wait(timeout: .now() + 2)
                    // Stale response returns old state
                    let res = DownloadsListResponse(
                        downloads: [Self.staticDownload(id: 80, title: "Stale Title", status: .queued)],
                        pagination: nil
                    )
                    return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
                } else {
                    // Newer response returns #80 active (remotely retried)
                    let res = DownloadsListResponse(
                        downloads: [Self.staticDownload(id: 80, title: "Fresh Active Title", status: .downloading)],
                        pagination: nil
                    )
                    return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
                }
            }
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"ok":true}"#.utf8))
        }

        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        await store.refreshHistoryPageOne(silent: false)
        XCTAssertEqual(store.historyDownloads.map(\.id), [80])

        let slowTask = Task { await store.refreshActive(silent: false) }
        await fulfillment(of: [firstCallStarted], timeout: 2)

        // Newer refresh finishes before slow first refresh
        await store.refreshActive(silent: false)
        XCTAssertEqual(store.activeDownloads.first?.title, "Fresh Active Title")
        XCTAssertTrue(store.historyDownloads.isEmpty, "Active ID must be pruned from historyDownloads")

        // Release slow first refresh -> must be ignored due to activeRequestSeq
        releaseFirstCall.signal()
        await slowTask.value
        XCTAssertEqual(store.activeDownloads.first?.title, "Fresh Active Title")

        store.detach(from: liveStore)
    }

    func testSSEDownloadQueuedBumpsRequestsRevisionAndPrunesHistory() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        let store = DownloadsStore(apiClient: client, sseDebounceSeconds: 0.05)

        let isQueuedBox = DownloadsLockedBox<Bool>(false)

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            if url.path == "/api/downloads" {
                let statusParam = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "status" })?.value ?? ""
                let items: [DownloadDTO] = if statusParam.contains("completed") {
                    isQueuedBox.value ? [] : [Self.staticDownload(id: 88, title: "Failed Item", status: .failed)]
                } else {
                    isQueuedBox.value ? [Self.staticDownload(id: 88, title: "Failed Item", status: .queued)] : []
                }
                let res = DownloadsListResponse(
                    downloads: items,
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: items.count, totalPages: 1)
                )
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
            }
            if url.path == "/api/credits/me" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"enabled":false,"unlimited":true,"balance":null,"dailyAllowance":null,"dailyAllowanceOverride":null,"defaultDailyCredits":5,"serverTimezone":"UTC","lastRefillDay":null,"nextRefillAt":null,"entries":[],"pagination":{"page":1,"pageSize":1,"total":0,"totalPages":1}}"#.utf8))
            }
            if url.path == "/api/requests" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"requests":[],"pagination":{"page":1,"pageSize":1,"total":0,"totalPages":1},"statusCounts":{"all":0,"pending":0,"active":0,"partialFailed":0,"completed":0,"declined":0}}"#.utf8))
            }
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"notifications":[],"unreadCount":0,"pagination":{"page":1,"pageSize":20,"total":0,"totalPages":1}}"#.utf8))
        }

        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        liveStore.sync(user: adminUser, server: server, token: "tok")
        sse.yield(.connected)
        await store.refreshHistoryPageOne(silent: false)
        XCTAssertEqual(store.historyDownloads.map(\.id), [88])

        let revBefore = liveStore.requestsRevision
        isQueuedBox.set(true)
        sse.yield(.event(SSEEvent(event: "download.queued", data: #"{"downloadId":88}"#, id: nil)))
        try await Task.sleep(for: .milliseconds(120))

        XCTAssertGreaterThan(liveStore.requestsRevision, revBefore)
        XCTAssertFalse(store.historyDownloads.contains(where: { $0.id == 88 }))

        store.detach(from: liveStore)
        liveStore.disconnect()
    }

    func testRefreshAllReplacesHistoryPageOneAndDeleteRecomputesTotalPages() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        let store = DownloadsStore(apiClient: client, historyPageSize: 2)

        let pageOneItems = DownloadsLockedBox<[DownloadDTO]>([
            Self.staticDownload(id: 301, title: "Item 301", status: .completed, createdAt: 3000),
            Self.staticDownload(id: 302, title: "Item 302", status: .completed, createdAt: 2000),
        ])
        let pageTwoItems = DownloadsLockedBox<[DownloadDTO]>([
            Self.staticDownload(id: 303, title: "Item 303", status: .completed, createdAt: 1000),
        ])

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let statusParam = components?.queryItems?.first(where: { $0.name == "status" })?.value ?? ""
            let page = Int(components?.queryItems?.first(where: { $0.name == "page" })?.value ?? "1") ?? 1

            if request.httpMethod == "DELETE" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"ok":true}"#.utf8))
            }

            if url.path == "/api/downloads", statusParam.contains("completed") {
                let p1 = pageOneItems.value
                let p2 = pageTwoItems.value
                let total = p1.count + p2.count
                let totalPages = max(1, Int(ceil(Double(total) / 2.0)))
                let items = page == 1 ? p1 : p2
                let res = DownloadsListResponse(
                    downloads: items,
                    pagination: PaginationMeta(page: page, pageSize: 2, total: total, totalPages: totalPages)
                )
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
            }

            let res = DownloadsListResponse(downloads: [], pagination: nil)
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
        }

        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        await store.refreshHistoryPageOne(silent: false)
        XCTAssertEqual(store.historyPage, 1)
        XCTAssertEqual(store.historyTotalPages, 2)
        XCTAssertTrue(store.hasMoreHistory)

        await store.loadNextHistoryPage()
        XCTAssertEqual(store.historyPage, 2)
        XCTAssertEqual(store.historyDownloads.map(\.id), [301, 302, 303])

        // Delete item #303 -> total drops from 3 to 2 -> totalPages recomputes from 2 to 1 & historyPage clamps to 1
        let deleted = await store.deleteHistory(id: 303)
        XCTAssertTrue(deleted)
        XCTAssertEqual(store.historyTotal, 2)
        XCTAssertEqual(store.historyTotalPages, 1)
        XCTAssertEqual(store.historyPage, 1)
        XCTAssertFalse(store.hasMoreHistory)

        // Load page 2 again with 3 items, then simulate remote deletion of #301 on page 1 -> refreshAll() replaces cleanly
        pageTwoItems.set([Self.staticDownload(id: 304, title: "Item 304", status: .completed, createdAt: 900)])
        await store.refreshHistoryPageOne(silent: false)
        await store.loadNextHistoryPage()
        XCTAssertEqual(store.historyPage, 2)
        XCTAssertEqual(store.historyDownloads.map(\.id), [301, 302, 304])

        // Server removes #301 remotely; pull-to-refresh (refreshAll) resets to page 1 and drops stale #301
        pageOneItems.set([Self.staticDownload(id: 302, title: "Item 302", status: .completed, createdAt: 2000)])
        pageTwoItems.set([])
        await store.refreshAll()
        XCTAssertEqual(store.historyPage, 1)
        XCTAssertEqual(store.historyDownloads.map(\.id), [302])

        store.detach(from: liveStore)
    }

    func testSameSessionReattachPreservesStateWhileIdentitySwitchResets() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        let store = DownloadsStore(apiClient: client)

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            let res = DownloadsListResponse(
                downloads: [Self.staticDownload(id: 90, title: "Cached Active", status: .downloading)],
                pagination: nil
            )
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
        }

        store.attach(user: adminUser, server: server, token: "tok-1", liveStore: liveStore)
        await store.refreshActive(silent: false)
        XCTAssertEqual(store.activeDownloads.map(\.id), [90])

        // Same user & server with updated token must NOT wipe local activeDownloads
        store.attach(user: adminUser, server: server, token: "tok-2", liveStore: liveStore)
        XCTAssertEqual(store.activeDownloads.map(\.id), [90])

        // Switching to a different admin user MUST wipe local activeDownloads
        let otherAdmin = AuthUser(id: 99, username: "ops", role: .admin)
        store.attach(user: otherAdmin, server: server, token: "tok-3", liveStore: liveStore)
        XCTAssertTrue(store.activeDownloads.isEmpty)

        store.detach(from: liveStore)
    }

    func testDirectURLRetrySubmitsReplacementURLAndHeadersAndExternalClientEndpointsDecode() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        let store = DownloadsStore(apiClient: client)

        let capturedRetryBody = DownloadsLockedBox<[String: Any]>([:])
        let capturedPaths = DownloadsLockedBox<[String]>([])

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            capturedPaths.mutate { $0.append("\(request.httpMethod ?? "") \(url.path)") }
            let bodyData = Self.readBody(from: request)
            let jsonObj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]

            switch (request.httpMethod, url.path) {
            case ("POST", "/api/downloads/604/retry"):
                capturedRetryBody.set(jsonObj)
                let updated = DownloadDTO(
                    id: 604,
                    requestId: nil,
                    requestItemId: nil,
                    mediaType: .movie,
                    imdbId: "tt15239678",
                    title: "Dune: Part Two",
                    seasonKey: -1,
                    episodeKey: -1,
                    status: .queued,
                    aria2Gid: "gid-604",
                    sourceUrlRedacted: "https://fresh.example.com/***",
                    sourceFingerprint: nil,
                    destinationRoot: "/media/movies",
                    destinationBaseDir: "/media/movies",
                    destinationPath: "/media/movies/Dune.mp4",
                    stagingDir: "/media/movies/.incomplete",
                    collisionPolicy: .error,
                    jellyfinNaming: true,
                    expectedBytes: 5_000_000_000,
                    downloadedBytes: 0,
                    totalBytes: 5_000_000_000,
                    speedBytes: 0,
                    etaSeconds: nil,
                    errorMessage: nil,
                    createdBy: 1,
                    createdAt: 1_700_000_000_000,
                    updatedAt: 1_700_000_001_000,
                    completedAt: nil,
                    sourceProvider: .directUrl,
                    fileRole: .video
                )
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(DownloadResponse(download: updated)))
            case ("POST", "/api/openlist/list"):
                let res = OpenListListResponse(
                    path: "/quark",
                    parentPath: "/",
                    total: 1,
                    entries: [OpenListEntryDTO(name: "EP01.mp4", path: "/quark/EP01.mp4", isDir: false, sizeBytes: 1_000, extension: ".mp4", detectedRole: .video)]
                )
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
            case ("POST", "/api/external/map-episodes"):
                let res = MapEpisodesResponse(
                    mediaType: .series,
                    imdbId: "tt11280740",
                    seasonHint: 1,
                    episodeOffset: 0,
                    items: [MappedEpisodeItemDTO(id: "f1", filename: "EP01.mp4", sizeBytes: 1_000, extension: ".mp4", role: .video, season: 1, episode: 1, confidence: .high, action: .download)]
                )
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
            case ("POST", "/api/external/probe-urls"):
                let res = ProbeURLsResponse(results: [
                    ProbeURLItemResultDTO(id: "u1", ok: true, filename: "EP01.mp4", extension: ".mp4", sizeBytes: 2_000, contentType: "video/mp4", error: nil)
                ])
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
            case ("POST", "/api/external/subtitles"):
                let res = InstallExternalSubtitlesResponse(
                    results: [StandaloneExternalSubtitleItemResultDTO(status: .saved, season: 1, episode: 1, language: "zh-cn", extension: ".ass", matchedExistingVideo: true, finalPath: "/media/tv/Show.zh-cn.ass", filename: "Show.zh-cn.ass", code: nil, error: nil)],
                    warnings: []
                )
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(res))
            default:
                let empty = DownloadsListResponse(downloads: [], pagination: PaginationMeta(page: 1, pageSize: 20, total: 0, totalPages: 1))
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, try JSONEncoder().encode(empty))
            }
        }

        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        let retryPayload = RetryDownloadPayload(
            url: "https://fresh.example.com/Dune.mp4",
            headers: ["Referer": "https://origin.example.com"],
            skipRedirectResolve: true
        )
        let ok = await store.retryDownload(id: 604, payload: retryPayload)
        XCTAssertTrue(ok)
        XCTAssertEqual(capturedRetryBody.value["url"] as? String, "https://fresh.example.com/Dune.mp4")
        XCTAssertEqual(capturedRetryBody.value["skipRedirectResolve"] as? Bool, true)
        XCTAssertEqual((capturedRetryBody.value["headers"] as? [String: String])?["Referer"], "https://origin.example.com")
        XCTAssertEqual(store.feedbackMessage, "Re-queued Dune: Part Two with fresh URL.")

        let listRes = try await client.listOpenListDirectory(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: OpenListListPayload(path: "/quark", refresh: true, page: 1, perPage: 200)
        )
        XCTAssertEqual(listRes.entries.first?.path, "/quark/EP01.mp4")

        let mapRes = try await client.mapExternalEpisodes(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: MapEpisodesPayload(mediaType: .series, imdbId: "tt11280740", seasonHint: 1, episodeOffset: 0, files: [MapEpisodesFileInput(id: "f1", filename: "EP01.mp4")])
        )
        XCTAssertEqual(mapRes.items.first?.episode, 1)

        let probeRes = try await client.probeDirectUrls(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: ProbeURLsPayload(items: [ProbeURLItemInput(id: "u1", url: "https://cdn.example.com/dl/1")])
        )
        XCTAssertEqual(probeRes.results.first?.extension, ".mp4")

        let subRes = try await client.installExternalSubtitles(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: InstallExternalSubtitlesPayload(
                mediaType: .series,
                imdbId: "tt11280740",
                title: "Severance",
                destinationBaseDir: "/media/tv",
                items: [StandaloneExternalSubtitleItemPayload(season: 1, episode: 1, language: "zh-cn", extension: ".ass", sourceRef: .openlist(path: "/quark/EP01.chs.ass"))]
            )
        )
        XCTAssertEqual(subRes.results.first?.status, .saved)

        store.detach(from: liveStore)
    }

    // MARK: - Dynamic Provider Filter, Unfiltered Badge Invariant, Cross-Provider Guard & v0.4.0 Fallback (T05)

    func testDownloadsStoreProviderFilterPreservesUnfilteredBadgeQueriesHistoryAndGuardsUpserts() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        let store = DownloadsStore(apiClient: client, historyPageSize: 1)

        let capturedHistoryQueries = DownloadsLockedBox<[(provider: String?, page: Int)]>([])

        let activeAIO = Self.staticDownload(id: 901, title: "Active AIO", status: .downloading, createdAt: 5000, sourceProvider: .aiostreams)
        let activeOpenList = Self.staticDownload(id: 902, title: "Active OpenList", status: .downloading, createdAt: 4000, sourceProvider: .openlist)
        let historyAIO = Self.staticDownload(id: 903, title: "History AIO", status: .completed, createdAt: 3000, sourceProvider: .aiostreams)
        let historyDirect = Self.staticDownload(id: 904, title: "History Direct", status: .failed, createdAt: 2000, sourceProvider: .directUrl)
        let historyWebDAV = Self.staticDownload(id: 905, title: "History WebDAV", status: .failed, createdAt: 1000, sourceProvider: .unknown("webdav"))

        let providersResponse = ProvidersListResponse(
            providers: [
                FulfillmentProviderDTO(
                    id: "aiostreams",
                    displayName: "AIOStreams",
                    shortLabel: "AIOStreams",
                    description: "Streams",
                    icon: "sparkles",
                    accentToken: "cyan",
                    showBadge: true,
                    order: 10,
                    enabled: true,
                    configured: true,
                    uiKind: .streamSearch,
                    retryStrategy: .autoRefetchStream,
                    supportsTest: true
                ),
                FulfillmentProviderDTO(
                    id: "openlist",
                    displayName: "OpenList",
                    shortLabel: "OpenList",
                    description: "Cloud",
                    icon: "cloud",
                    accentToken: "teal",
                    showBadge: true,
                    order: 20,
                    enabled: true,
                    configured: true,
                    uiKind: .remoteBrowser,
                    retryStrategy: .autoResolveRef,
                    supportsTest: true
                ),
                FulfillmentProviderDTO(
                    id: "webdav",
                    displayName: "WebDAV NAS",
                    shortLabel: "WebDAV",
                    description: "NAS",
                    icon: "folder",
                    accentToken: "indigo",
                    showBadge: true,
                    order: 25,
                    enabled: true,
                    configured: true,
                    uiKind: .remoteBrowser,
                    retryStrategy: .autoResolveRef,
                    supportsTest: true
                ),
                FulfillmentProviderDTO(
                    id: "direct_url",
                    displayName: "Direct URLs",
                    shortLabel: "Direct URL",
                    description: "Direct",
                    icon: "link",
                    accentToken: "amber",
                    showBadge: true,
                    order: 30,
                    enabled: true,
                    configured: true,
                    uiKind: .urlPaste,
                    retryStrategy: .freshUrlRequired,
                    supportsTest: false
                ),
            ]
        )

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)

            switch (request.httpMethod, url.path) {
            case ("GET", "/api/providers"):
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    try JSONEncoder().encode(providersResponse)
                )
            case ("GET", "/api/downloads"):
                let statusParam = components?.queryItems?.first(where: { $0.name == "status" })?.value ?? ""
                let providerParam = components?.queryItems?.first(where: { $0.name == "sourceProvider" })?.value
                let page = Int(components?.queryItems?.first(where: { $0.name == "page" })?.value ?? "1") ?? 1
                if statusParam.contains("completed") {
                    capturedHistoryQueries.mutate { $0.append((provider: providerParam, page: page)) }
                    let allHistory = [historyAIO, historyDirect, historyWebDAV].filter { dl in
                        guard let providerParam else { return true }
                        return dl.sourceProvider.rawValue == providerParam
                    }
                    let total = allHistory.count
                    let totalPages = max(1, total)
                    let itemSlice: [DownloadDTO] = (page >= 1 && page <= allHistory.count) ? [allHistory[page - 1]] : []
                    let res = DownloadsListResponse(
                        downloads: itemSlice,
                        pagination: PaginationMeta(page: page, pageSize: 1, total: total, totalPages: totalPages)
                    )
                    return (
                        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                        try JSONEncoder().encode(res)
                    )
                } else {
                    let res = DownloadsListResponse(downloads: [activeAIO, activeOpenList], pagination: nil)
                    return (
                        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                        try JSONEncoder().encode(res)
                    )
                }
            case ("POST", "/api/downloads/901/cancel"):
                var cancelled = activeAIO
                cancelled.status = .cancelled
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    try JSONEncoder().encode(DownloadResponse(download: cancelled))
                )
            case ("POST", "/api/downloads/905/retry"):
                var retried = historyWebDAV
                retried.status = .queued
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    try JSONEncoder().encode(DownloadResponse(download: retried))
                )
            default:
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"ok":true}"#.utf8)
                )
            }
        }

        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        await store.loadProvidersIfNeeded()
        await store.refreshActive(silent: false)
        await store.refreshHistoryPageOne(silent: false)
        await store.loadNextHistoryPage()

        XCTAssertFalse(store.isLegacyFallbackMode)
        XCTAssertEqual(store.activeDownloads.count, 2)
        XCTAssertEqual(store.filteredActiveDownloads.count, 2)
        XCTAssertEqual(liveStore.activeDownloadCount, 2)
        XCTAssertEqual(store.historyPage, 2)
        XCTAssertEqual(store.historyTotal, 3)

        // Filter to direct_url -> Active filters to 0, but liveStore badge stays unfiltered at 2 (D11, V13)
        // History resets to page 1 with replace: true and queries sourceProvider=direct_url
        await store.setProviderFilter("direct_url")
        XCTAssertEqual(store.selectedProviderFilter, "direct_url")
        XCTAssertEqual(store.filteredActiveDownloads.count, 0)
        XCTAssertEqual(store.activeDownloads.count, 2)
        XCTAssertEqual(liveStore.activeDownloadCount, 2, "Tab-bar badge must stay bound to unfiltered active count")
        XCTAssertEqual(store.historyPage, 1)
        XCTAssertEqual(store.historyTotal, 1)
        XCTAssertEqual(store.historyDownloads.map(\.id), [904])
        XCTAssertEqual(capturedHistoryQueries.value.last?.provider, "direct_url")
        XCTAssertEqual(capturedHistoryQueries.value.last?.page, 1)

        // Cancelling an aiostreams active item while filtered to direct_url must NOT leak into historyDownloads (V13)
        let cancelled = await store.cancelDownload(id: 901)
        XCTAssertTrue(cancelled)
        XCTAssertEqual(store.historyDownloads.map(\.id), [904])
        XCTAssertEqual(liveStore.activeDownloadCount, 1)

        // Metadata-driven retry toast text for synthetic webdav provider (V16)
        let retried = await store.retryDownload(id: 905)
        XCTAssertTrue(retried)
        XCTAssertEqual(store.feedbackMessage, "Re-queued History WebDAV via WebDAV.")

        // Clearing filter back to All ("all" or nil) refreshes unfiltered History
        await store.setProviderFilter(nil)
        XCTAssertNil(store.selectedProviderFilter)
        XCTAssertEqual(store.historyTotal, 3)

        store.detach(from: liveStore)
    }

    func testDownloadsStoreLegacyV040FallbackDisablesHistoryProviderFilterWhileKeepingActiveFilter() async throws {
        let client = BroWatchAPIClient(protocolClasses: [DownloadsTestURLProtocol.self])
        let sse = DownloadsStubSSEClient()
        let liveStore = LiveSessionStore(apiClient: client, sseClient: sse)
        let store = DownloadsStore(apiClient: client, historyPageSize: 1)

        let historyQueries = DownloadsLockedBox<[String?]>([])
        let activeAIO = Self.staticDownload(id: 921, title: "Legacy Active AIO", status: .downloading, sourceProvider: .aiostreams)
        let activeOpenList = Self.staticDownload(id: 922, title: "Legacy Active OL", status: .downloading, sourceProvider: .openlist)
        let hist1 = Self.staticDownload(id: 923, title: "Legacy Hist 1", status: .completed, createdAt: 2000, sourceProvider: .aiostreams)
        let hist2 = Self.staticDownload(id: 924, title: "Legacy Hist 2", status: .completed, createdAt: 1000, sourceProvider: .openlist)

        DownloadsTestURLProtocol.handler = { request in
            let url = request.url!
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)

            switch (request.httpMethod, url.path) {
            case ("GET", "/api/providers"):
                return (
                    HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"error":"Not found"}"#.utf8)
                )
            case ("GET", "/api/settings"):
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"settings":{"hasAIOStreamsUrl":true,"cachedOnlyDefault":true,"jellyfinNamingEnabled":true,"jellyfinEnabled":false,"libraryRoots":[],"openlistEnabled":true,"openlistUrl":"http://openlist.local:5244","openlistDownloadMode":"proxy"}}"#.utf8)
                )
            case ("GET", "/api/downloads"):
                let statusParam = components?.queryItems?.first(where: { $0.name == "status" })?.value ?? ""
                let providerParam = components?.queryItems?.first(where: { $0.name == "sourceProvider" })?.value
                let page = Int(components?.queryItems?.first(where: { $0.name == "page" })?.value ?? "1") ?? 1
                if statusParam.contains("completed") {
                    historyQueries.mutate { $0.append(providerParam) }
                    let slice = page == 1 ? [hist1] : [hist2]
                    let res = DownloadsListResponse(
                        downloads: slice,
                        pagination: PaginationMeta(page: page, pageSize: 1, total: 2, totalPages: 2)
                    )
                    return (
                        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                        try JSONEncoder().encode(res)
                    )
                }
                let res = DownloadsListResponse(downloads: [activeAIO, activeOpenList], pagination: nil)
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    try JSONEncoder().encode(res)
                )
            default:
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"ok":true}"#.utf8)
                )
            }
        }

        store.attach(user: adminUser, server: server, token: "tok", liveStore: liveStore)
        await store.loadProvidersIfNeeded()
        await store.refreshActive(silent: false)
        await store.refreshHistoryPageOne(silent: false)

        XCTAssertTrue(store.isLegacyFallbackMode)
        XCTAssertEqual(store.providers.map(\.id), ["aiostreams", "openlist", "direct_url"])

        let historyFetchCountBefore = historyQueries.value.count
        await store.setProviderFilter("openlist")

        // Active filters client-side while badge stays unfiltered
        XCTAssertEqual(store.filteredActiveDownloads.map(\.id), [922])
        XCTAssertEqual(liveStore.activeDownloadCount, 2)
        // V12: History provider filter stays disabled in fallback mode (no extra refetch, sourceProvider stays nil, pagination intact)
        XCTAssertNil(store.effectiveHistoryProviderFilter)
        XCTAssertEqual(historyQueries.value.count, historyFetchCountBefore)
        XCTAssertTrue(store.hasMoreHistory)

        await store.loadNextHistoryPage()
        XCTAssertEqual(store.historyDownloads.map(\.id), [923, 924])
        XCTAssertTrue(historyQueries.value.allSatisfy { $0 == nil })

        store.detach(from: liveStore)
    }

    // MARK: - Helpers

    private func makeEnqueuePayload(title: String, episode: Int? = nil) -> EnqueueDownloadPayload {
        EnqueueDownloadPayload(
            requestId: nil,
            requestItemId: nil,
            mediaType: episode == nil ? .movie : .series,
            imdbId: "tt15239678",
            title: title,
            year: "2024",
            season: episode == nil ? nil : 1,
            episode: episode,
            episodeTitle: episode.map { "Episode \($0)" },
            sourceUrl: "https://cdn.example.com/\(title).mkv",
            sourceHeaders: nil,
            sourceFingerprint: nil,
            destinationBaseDir: "/media/movies",
            originalFilename: "\(title).mkv",
            extension: "mkv",
            useJellyfinNaming: true,
            smartNaming: nil,
            collisionPolicy: .error,
            expectedBytes: 1_000_000
        )
    }

    private func makeDownload(
        id: Int,
        status: DownloadStatus,
        expectedBytes: Int64? = 2_000_000_000,
        downloadedBytes: Int64 = 0,
        totalBytes: Int64 = 2_000_000_000,
        speedBytes: Int64 = 0,
        etaSeconds: Double? = nil,
        errorMessage: String? = nil,
        createdAt: Int64 = 1_700_000_000_000
    ) -> DownloadDTO {
        Self.staticDownload(
            id: id,
            title: "Movie \(id)",
            status: status,
            expectedBytes: expectedBytes,
            downloadedBytes: downloadedBytes,
            totalBytes: totalBytes,
            speedBytes: speedBytes,
            etaSeconds: etaSeconds,
            errorMessage: errorMessage,
            createdAt: createdAt
        )
    }

    nonisolated private static func staticDownload(
        id: Int,
        title: String,
        episodeKey: Int = -1,
        status: DownloadStatus = .queued,
        expectedBytes: Int64? = 2_000_000_000,
        downloadedBytes: Int64 = 0,
        totalBytes: Int64 = 2_000_000_000,
        speedBytes: Int64 = 0,
        etaSeconds: Double? = nil,
        errorMessage: String? = nil,
        createdAt: Int64 = 1_700_000_000_000,
        sourceProvider: DownloadSourceProvider = .aiostreams
    ) -> DownloadDTO {
        DownloadDTO(
            id: id,
            requestId: nil,
            requestItemId: nil,
            mediaType: episodeKey >= 0 ? .series : .movie,
            imdbId: "tt15239678",
            title: title,
            seasonKey: episodeKey >= 0 ? 1 : -1,
            episodeKey: episodeKey,
            status: status,
            aria2Gid: "gid-\(id)",
            sourceUrlRedacted: "https://cdn.example.com/***",
            sourceFingerprint: nil,
            destinationRoot: "/media/movies",
            destinationBaseDir: "/media/movies",
            destinationPath: "/media/movies/\(title).mkv",
            stagingDir: "/media/movies/.incomplete",
            collisionPolicy: .error,
            jellyfinNaming: true,
            expectedBytes: expectedBytes,
            downloadedBytes: downloadedBytes,
            totalBytes: totalBytes,
            speedBytes: speedBytes,
            etaSeconds: etaSeconds,
            errorMessage: errorMessage,
            createdBy: 1,
            createdAt: createdAt,
            updatedAt: createdAt,
            completedAt: status == .completed ? createdAt : nil,
            sourceProvider: sourceProvider
        )
    }

    nonisolated private static func readBody(from request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let count = stream.read(buffer, maxLength: bufferSize)
            if count > 0 { data.append(buffer, count: count) } else { break }
        }
        return data
    }
}

private final class DownloadsStubSSEClient: SSEStreaming, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncThrowingStream<SSEStreamMessage, Error>.Continuation?

    func stream(baseURL: String, path: String, token: String) -> AsyncThrowingStream<SSEStreamMessage, Error> {
        AsyncThrowingStream { continuation in
            self.lock.lock()
            self.continuation = continuation
            self.lock.unlock()
        }
    }

    func yield(_ message: SSEStreamMessage) {
        lock.lock()
        let cont = continuation
        lock.unlock()
        cont?.yield(message)
    }
}

private final class DownloadsLockedBox<Value>: @unchecked Sendable {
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

    func withValue<T>(_ transform: (inout Value) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return transform(&_value)
    }
}

private final class DownloadsTestURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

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
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
