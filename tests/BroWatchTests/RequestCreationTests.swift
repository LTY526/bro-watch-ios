import Foundation
import XCTest
@testable import BroWatch

private final class RequestCreateStubURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let lock = NSLock()
    private nonisolated(unsafe) static var handler: Handler?

    static func setHandler(_ newHandler: Handler?) {
        lock.lock()
        handler = newHandler
        lock.unlock()
    }

    static func jsonResponse(url: URL, status: Int, body: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(body.utf8))
    }

    static func readBody(from request: URLRequest) -> String {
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

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let current = Self.handler
        Self.lock.unlock()

        guard let current else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try current(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class RequestLockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { _value = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); defer { lock.unlock() }; _value = newValue }
    }
}

final class RequestCreationTests: XCTestCase {
    override func tearDown() {
        RequestCreateStubURLProtocol.setHandler(nil)
        super.tearDown()
    }

    private func makeClient() -> BroWatchAPIClient {
        BroWatchAPIClient(protocolClasses: [RequestCreateStubURLProtocol.self])
    }

    // MARK: - Credit Cost Preview & Blocking Guard

    func testCreditBlockingRespectsEnabledUnlimitedAndBalanceRules() {
        XCTAssertFalse(RequestCostCalculator.isRequestBlockedByCredits(nil))

        let disabledZero = CreditSummaryDTO(
            enabled: false, unlimited: false, balance: 0, dailyAllowance: 5,
            dailyAllowanceOverride: nil, defaultDailyCredits: 5, serverTimezone: "UTC",
            lastRefillDay: nil, nextRefillAt: nil
        )
        XCTAssertFalse(RequestCostCalculator.isRequestBlockedByCredits(disabledZero))

        let adminUnlimited = CreditSummaryDTO(
            enabled: true, unlimited: true, balance: nil, dailyAllowance: nil,
            dailyAllowanceOverride: nil, defaultDailyCredits: 5, serverTimezone: "UTC",
            lastRefillDay: nil, nextRefillAt: nil
        )
        XCTAssertFalse(RequestCostCalculator.isRequestBlockedByCredits(adminUnlimited))

        let userZero = CreditSummaryDTO(
            enabled: true, unlimited: false, balance: 0, dailyAllowance: 5,
            dailyAllowanceOverride: nil, defaultDailyCredits: 5, serverTimezone: "UTC",
            lastRefillDay: "2026-12-25", nextRefillAt: 1_800_000_000_000
        )
        XCTAssertTrue(RequestCostCalculator.isRequestBlockedByCredits(userZero))

        let userWithCredits = CreditSummaryDTO(
            enabled: true, unlimited: false, balance: 2, dailyAllowance: 5,
            dailyAllowanceOverride: nil, defaultDailyCredits: 5, serverTimezone: "UTC",
            lastRefillDay: "2026-12-25", nextRefillAt: 1_800_000_000_000
        )
        XCTAssertFalse(RequestCostCalculator.isRequestBlockedByCredits(userWithCredits))
    }

    // MARK: - Series Scope Selection, Ordering & Bounds

    func testSeriesScopeSelectionExcludesLibrarySortsSpecialsLastAndEnforces500Cap() {
        let seasons: [CatalogSeasonDTO] = [
            CatalogSeasonDTO(
                season: 0, label: "Specials", isSpecials: true, episodeCount: 1,
                episodes: [
                    CatalogEpisodeDTO(stremioId: "tt1:0:1", season: 0, episode: 1, title: "Special 1", overview: nil, thumbnailUrl: nil, released: nil, isUnreleased: false),
                ]
            ),
            CatalogSeasonDTO(
                season: 2, label: "Season 2", isSpecials: false, episodeCount: 2,
                episodes: [
                    CatalogEpisodeDTO(stremioId: "tt1:2:1", season: 2, episode: 1, title: "S2E1", overview: nil, thumbnailUrl: nil, released: nil, isUnreleased: false),
                    CatalogEpisodeDTO(stremioId: "tt1:2:2", season: 2, episode: 2, title: "S2E2", overview: nil, thumbnailUrl: nil, released: nil, isUnreleased: true),
                ]
            ),
            CatalogSeasonDTO(
                season: 1, label: "Season 1", isSpecials: false, episodeCount: 2,
                episodes: [
                    CatalogEpisodeDTO(stremioId: "tt1:1:1", season: 1, episode: 1, title: "Pilot", overview: nil, thumbnailUrl: nil, released: nil, isUnreleased: false),
                    CatalogEpisodeDTO(stremioId: "tt1:1:2", season: 1, episode: 2, title: "Second", overview: nil, thumbnailUrl: nil, released: nil, isUnreleased: false),
                ]
            ),
        ]

        let inLibrary: Set<EpisodeKey> = [EpisodeKey(season: 1, episode: 1)]

        // Entire Series selects non-library episodes from regular seasons (> 0) sorted ascending
        let entire = RequestScopeSelector.selectedEpisodes(
            mode: .entireSeries,
            seasons: seasons,
            inLibrary: inLibrary,
            selectedSeasons: [],
            selectedEpisodeKeys: []
        )
        XCTAssertEqual(entire.map { "\($0.season):\($0.episode)" }, ["1:2", "2:1", "2:2"])

        // Entire Series falls back to Season 00 only if no regular seasons exist
        let specialsOnly = RequestScopeSelector.selectedEpisodes(
            mode: .entireSeries,
            seasons: [seasons[0]],
            inLibrary: [],
            selectedSeasons: [],
            selectedEpisodeKeys: []
        )
        XCTAssertEqual(specialsOnly.map { "\($0.season):\($0.episode)" }, ["0:1"])

        // Whole Seasons includes Season 00 last when selected, skipping in-library items
        let whole = RequestScopeSelector.selectedEpisodes(
            mode: .wholeSeasons,
            seasons: seasons,
            inLibrary: inLibrary,
            selectedSeasons: [0, 1],
            selectedEpisodeKeys: []
        )
        XCTAssertEqual(whole.map { "\($0.season):\($0.episode)" }, ["1:2", "0:1"])

        // Default whole season picks first season with an eligible non-library episode
        let defaultSeason = RequestScopeSelector.defaultSelectedSeasons(
            seasons: seasons,
            inLibrary: [EpisodeKey(season: 1, episode: 1), EpisodeKey(season: 1, episode: 2)]
        )
        XCTAssertEqual(defaultSeason, [2])

        // Individual Episodes ignores any in-library key and places Season 00 last
        let individual = RequestScopeSelector.selectedEpisodes(
            mode: .individualEpisodes,
            seasons: seasons,
            inLibrary: inLibrary,
            selectedSeasons: [],
            selectedEpisodeKeys: [
                EpisodeKey(season: 0, episode: 1),
                EpisodeKey(season: 1, episode: 1),
                EpisodeKey(season: 2, episode: 2),
            ]
        )
        XCTAssertEqual(individual.map { "\($0.season):\($0.episode)" }, ["2:2", "0:1"])

        // 0-episode and >500-episode validation errors
        XCTAssertNotNil(RequestScopeSelector.validationError(selectedCount: 0, mode: .entireSeries))
        XCTAssertNotNil(RequestScopeSelector.validationError(selectedCount: 501, mode: .entireSeries))
        XCTAssertNil(RequestScopeSelector.validationError(selectedCount: 500, mode: .entireSeries))
    }

    // MARK: - Email Target Selection & Payload Construction

    func testEmailTargetDefaultSelectionAndPayloadConstruction() throws {
        let targets = [
            NotificationTargetDTO(
                id: 1, userId: 2, channel: "email", target: "primary@example.com",
                label: "Primary", isDefault: true, receiveAdminAlerts: false, createdAt: 1, updatedAt: 1
            ),
            NotificationTargetDTO(
                id: 2, userId: 2, channel: "email", target: "work@example.com",
                label: "Work", isDefault: false, receiveAdminAlerts: false, createdAt: 2, updatedAt: 2
            ),
        ]

        let initial = RequestNotificationSelectionUtils.computeInitialSelection(from: targets)
        XCTAssertTrue(initial.enabled)
        XCTAssertEqual(initial.selectedEmails, ["primary@example.com"])

        let notifyWhenOff = RequestNotificationSelectionUtils.buildNotifyTargets(
            enabled: false,
            selectedEmails: ["primary@example.com"],
            savedTargets: targets
        )
        XCTAssertNil(notifyWhenOff)

        let notifyWhenOn = RequestNotificationSelectionUtils.buildNotifyTargets(
            enabled: true,
            selectedEmails: ["PRIMARY@example.com", "work@example.com"],
            savedTargets: targets
        )
        XCTAssertEqual(
            notifyWhenOn,
            [
                CreateRequestNotifyTargetPayload(channel: "email", target: "primary@example.com"),
                CreateRequestNotifyTargetPayload(channel: "email", target: "work@example.com"),
            ]
        )

        // Movie payload omits episodes; series payload includes episodes
        let moviePayload = CreateRequestPayload.movie(
            imdbId: "tt15239678",
            title: "Dune: Part Two",
            year: "2024",
            posterUrl: "https://example.com/dune.jpg",
            note: "  Prefer 4K  ",
            notifyTargets: notifyWhenOn
        )
        let movieJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(moviePayload)) as! [String: Any]
        XCTAssertEqual(movieJSON["mediaType"] as? String, "movie")
        XCTAssertEqual(movieJSON["note"] as? String, "Prefer 4K")
        XCTAssertNil(movieJSON["episodes"])
        XCTAssertEqual((movieJSON["notifyTargets"] as? [[String: Any]])?.count, 2)
    }

    // MARK: - Idempotency-Key Reuse on Identical Timeout Retry vs Regeneration

    func testIdempotencyCoordinatorReusesKeyOnIdenticalRetryAndRegeneratesOnChangeOrCompletion() throws {
        var coordinator = RequestIdempotencyCoordinator()

        let payloadA = CreateRequestPayload.movie(
            imdbId: "tt15239678",
            title: "Dune: Part Two",
            year: "2024",
            posterUrl: nil,
            note: "4K",
            notifyTargets: nil
        )
        let key1 = coordinator.keyForSubmission(of: payloadA)
        XCTAssertTrue(key1.hasPrefix("req-"))

        // Retry after transport/timeout error with identical payload -> exact same key
        coordinator.recordFailure(.transport(.timedOut, message: "Timed out", isLocalNetworkLikely: false, isTLSError: false))
        let retryKey = coordinator.keyForSubmission(of: payloadA)
        XCTAssertEqual(retryKey, key1)

        // Payload edited -> fresh key generated
        let payloadB = CreateRequestPayload.movie(
            imdbId: "tt15239678",
            title: "Dune: Part Two",
            year: "2024",
            posterUrl: nil,
            note: "1080p",
            notifyTargets: nil
        )
        let editedKey = coordinator.keyForSubmission(of: payloadB)
        XCTAssertNotEqual(editedKey, key1)

        // Server 409 IDEMPOTENCY_CONFLICT clears cached key so next submit uses a fresh key
        coordinator.recordFailure(.http(statusCode: 409, message: "Conflict", code: "IDEMPOTENCY_CONFLICT", retryAfterSeconds: nil))
        let afterConflictKey = coordinator.keyForSubmission(of: payloadB)
        XCTAssertNotEqual(afterConflictKey, editedKey)

        // Successful completion clears cached key so next new submission uses a fresh key
        coordinator.recordSuccess()
        let nextNewKey = coordinator.keyForSubmission(of: payloadB)
        XCTAssertNotEqual(nextNewKey, afterConflictKey)
    }

    // MARK: - POST /api/requests Wire Contract & Post-Submit Response Decoding

    func testCreateRequestEndpointSendsIdempotencyKeyAndDecodesNullAndPopulatedResponses() async throws {
        let client = makeClient()
        let seenKeys = RequestLockedBox<[String]>([])
        let attempt = RequestLockedBox<Int>(0)

        RequestCreateStubURLProtocol.setHandler { request in
            attempt.value += 1
            if let key = request.value(forHTTPHeaderField: "Idempotency-Key") {
                seenKeys.value.append(key)
            }
            if attempt.value == 1 {
                throw URLError(.timedOut)
            }
            if attempt.value == 2 {
                // Populated request with extra server RequestDTO fields
                return RequestCreateStubURLProtocol.jsonResponse(
                    url: request.url!,
                    status: 201,
                    body: """
                    {
                      "request": {
                        "id": 77,
                        "userId": 2,
                        "mediaType": "movie",
                        "imdbId": "tt15239678",
                        "title": "Dune: Part Two",
                        "status": "pending",
                        "version": 1,
                        "progress": 0,
                        "extraServerField": "ignored"
                      },
                      "addedCount": 1,
                      "skippedDuplicateCount": 0,
                      "skippedLibraryCount": 0,
                      "creditSummary": {
                        "enabled": true,
                        "unlimited": false,
                        "balance": 3,
                        "dailyAllowance": 5,
                        "dailyAllowanceOverride": null,
                        "defaultDailyCredits": 5,
                        "serverTimezone": "UTC",
                        "lastRefillDay": "2026-12-25",
                        "nextRefillAt": 1800000000000
                      }
                    }
                    """
                )
            }
            // All skipped -> request is null
            return RequestCreateStubURLProtocol.jsonResponse(
                url: request.url!,
                status: 200,
                body: """
                {
                  "request": null,
                  "addedCount": 0,
                  "skippedDuplicateCount": 2,
                  "skippedLibraryCount": 1,
                  "creditSummary": {
                    "enabled": true,
                    "unlimited": false,
                    "balance": 3,
                    "dailyAllowance": 5,
                    "dailyAllowanceOverride": null,
                    "defaultDailyCredits": 5,
                    "serverTimezone": "UTC",
                    "lastRefillDay": "2026-12-25",
                    "nextRefillAt": 1800000000000
                  }
                }
                """
            )
        }

        let payload = CreateRequestPayload.movie(
            imdbId: "tt15239678",
            title: "Dune: Part Two",
            year: "2024",
            posterUrl: nil,
            note: nil,
            notifyTargets: nil
        )
        var coordinator = RequestIdempotencyCoordinator()
        let key1 = coordinator.keyForSubmission(of: payload)
        do {
            _ = try await client.createRequest(
                baseURL: "https://watch.example.com",
                token: "tok",
                serverID: UUID(),
                payload: payload,
                idempotencyKey: key1
            )
            XCTFail("Expected timeout on first attempt")
        } catch let error as APIError {
            coordinator.recordFailure(error)
        }

        // Retry with reused key
        let retryKey = coordinator.keyForSubmission(of: payload)
        XCTAssertEqual(retryKey, key1)
        let created = try await client.createRequest(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: UUID(),
            payload: payload,
            idempotencyKey: retryKey
        )
        coordinator.recordSuccess()
        XCTAssertEqual(created.request?.id, 77)
        XCTAssertEqual(created.addedCount, 1)
        XCTAssertEqual(created.creditSummary?.balance, 3)

        // Next submission uses a new key and decodes request: null cleanly
        let key3 = coordinator.keyForSubmission(of: payload)
        XCTAssertNotEqual(key3, key1)
        let skipped = try await client.createRequest(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: UUID(),
            payload: payload,
            idempotencyKey: key3
        )
        XCTAssertNil(skipped.request)
        XCTAssertEqual(skipped.addedCount, 0)
        XCTAssertEqual(skipped.skippedDuplicateCount, 2)
        XCTAssertEqual(skipped.skippedLibraryCount, 1)
        XCTAssertEqual(
            RequestCostCalculator.formatDedupeSummary(skipped),
            "Added 0 new requests (2 already requested, 1 already in Jellyfin)"
        )

        XCTAssertEqual(seenKeys.value.count, 3)
        XCTAssertEqual(seenKeys.value[0], seenKeys.value[1])
        XCTAssertNotEqual(seenKeys.value[1], seenKeys.value[2])
    }

    // MARK: - Empty Series & Specials-Only Summary (H2, L12)

    func testEmptySeriesValidationAndSpecialsOnlySummaryCalculation() {
        let emptyMeta = CatalogMetaDTO(
            imdbId: "tt9999999",
            mediaType: .series,
            title: "Upcoming Series",
            year: "2027",
            posterUrl: nil,
            backgroundUrl: nil,
            overview: nil,
            genres: [],
            imdbRating: nil,
            runtime: nil,
            status: nil,
            country: nil,
            awards: nil,
            cast: [],
            directors: [],
            writers: [],
            seasons: [
                CatalogSeasonDTO(season: 1, label: "Season 1", isSpecials: false, episodeCount: 0, episodes: []),
            ]
        )

        XCTAssertEqual(emptyMeta.totalEpisodeCount, 0)
        XCTAssertFalse(emptyMeta.hasEpisodes)
        XCTAssertEqual(
            RequestScopeSelector.validationError(
                selectedCount: 0,
                totalEpisodeCount: emptyMeta.totalEpisodeCount,
                mode: .entireSeries
            ),
            "No episodes are available for this series."
        )

        // Specials-only series summary accurately counts skipped in-library specials and flags fallback
        let specialsOnlySeasons = [
            CatalogSeasonDTO(
                season: 0,
                label: "Specials",
                isSpecials: true,
                episodeCount: 2,
                episodes: [
                    CatalogEpisodeDTO(stremioId: "tt1:0:1", season: 0, episode: 1, title: "Special 1", overview: nil, thumbnailUrl: nil, released: "2025-01-01", isUnreleased: false),
                    CatalogEpisodeDTO(stremioId: "tt1:0:2", season: 0, episode: 2, title: "Special 2", overview: nil, thumbnailUrl: nil, released: "2025-02-01", isUnreleased: true),
                ]
            )
        ]
        let summary = RequestScopeSelector.entireSeriesSummary(
            seasons: specialsOnlySeasons,
            inLibrary: [EpisodeKey(season: 0, episode: 1)]
        )
        XCTAssertTrue(summary.usesSpecialsFallback)
        XCTAssertEqual(summary.totalCandidateEpisodes, 2)
        XCTAssertEqual(summary.skippedInLibraryCount, 1)
        XCTAssertEqual(summary.missingCount, 1)
    }

    func testEffectiveNotifyTargetsOmitsNotifyTargetsWhenEmailDisabled() throws {
        let targets = [
            NotificationTargetDTO(
                id: 1, userId: 2, channel: "email", target: "alex@example.com",
                label: "Primary", isDefault: true, receiveAdminAlerts: false, createdAt: 1, updatedAt: 1
            ),
        ]

        let whenDisabled = RequestNotificationSelectionUtils.effectiveNotifyTargets(
            emailEnabled: false,
            notifyByEmail: true,
            selectedEmails: ["alex@example.com"],
            savedTargets: targets
        )
        XCTAssertNil(whenDisabled)

        let whenEnabled = RequestNotificationSelectionUtils.effectiveNotifyTargets(
            emailEnabled: true,
            notifyByEmail: true,
            selectedEmails: ["alex@example.com"],
            savedTargets: targets
        )
        XCTAssertEqual(whenEnabled?.count, 1)

        let payload = CreateRequestPayload.movie(
            imdbId: "tt15239678",
            title: "Dune: Part Two",
            year: "2024",
            posterUrl: nil,
            note: nil,
            notifyTargets: whenDisabled
        )
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as! [String: Any]
        XCTAssertNil(json["notifyTargets"], "Disabled email must omit notifyTargets from request payload")
    }
}
