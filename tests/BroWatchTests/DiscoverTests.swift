import CryptoKit
import Foundation
import UIKit
import XCTest
@testable import BroWatch

private final class CatalogStubURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let lock = NSLock()
    private nonisolated(unsafe) static var handler: Handler?

    static func setHandler(_ newHandler: Handler?) {
        lock.lock()
        handler = newHandler
        lock.unlock()
    }

    static func jsonResponse(
        url: URL,
        status: Int,
        headers: [String: String] = [:],
        body: String
    ) -> (HTTPURLResponse, Data) {
        var merged = ["Content-Type": "application/json"]
        for (k, v) in headers { merged[k] = v }
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: merged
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

private final class CatalogLockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { _value = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); defer { lock.unlock() }; _value = newValue }
    }
}

final class DiscoverTests: XCTestCase {
    override func tearDown() {
        CatalogStubURLProtocol.setHandler(nil)
        super.tearDown()
    }

    private func makeClient() -> BroWatchAPIClient {
        BroWatchAPIClient(protocolClasses: [CatalogStubURLProtocol.self])
    }

    // MARK: - DTO Decoding

    func testCatalogSearchCardAndMetaToleranceForMissingOptionalsAndSeason00() throws {
        let cardJSON = """
        {
          "imdbId": "tt0133093",
          "mediaType": "movie",
          "title": "The Matrix",
          "year": null,
          "posterUrl": null
        }
        """
        let card = try JSONDecoder().decode(CatalogSearchCard.self, from: Data(cardJSON.utf8))
        XCTAssertEqual(card.imdbId, "tt0133093")
        XCTAssertNil(card.year)
        XCTAssertNil(card.posterUrl)
        XCTAssertNil(card.overview)

        let metaJSON = """
        {
          "meta": {
            "imdbId": "tt0903747",
            "mediaType": "series",
            "title": "Breaking Bad",
            "year": "2008",
            "posterUrl": null,
            "backgroundUrl": null,
            "overview": "A chemistry teacher turns to cooking meth.",
            "genres": ["Crime", "Drama"],
            "imdbRating": "9.5",
            "runtime": "49 min",
            "status": "Ended",
            "country": "United States",
            "awards": "Won 16 Primetime Emmys",
            "cast": ["Bryan Cranston", "Aaron Paul"],
            "directors": ["Vince Gilligan"],
            "writers": ["Vince Gilligan"],
            "seasons": [
              {
                "season": 0,
                "label": "Specials",
                "isSpecials": true,
                "episodeCount": 1,
                "episodes": [
                  {
                    "stremioId": "tt0903747:0:1",
                    "season": 0,
                    "episode": 1,
                    "title": "Good Cop Bad Cop",
                    "overview": null,
                    "thumbnailUrl": null,
                    "released": null,
                    "isUnreleased": true
                  }
                ]
              },
              {
                "season": 2,
                "label": "Season 2",
                "isSpecials": false,
                "episodeCount": 1,
                "episodes": [
                  {
                    "stremioId": "tt0903747:2:1",
                    "season": 2,
                    "episode": 1,
                    "title": "Seven Thirty-Seven",
                    "overview": null,
                    "thumbnailUrl": null,
                    "released": "2009-03-08T00:00:00.000Z",
                    "isUnreleased": false
                  }
                ]
              },
              {
                "season": 1,
                "label": "Season 1",
                "isSpecials": false,
                "episodeCount": 1,
                "episodes": [
                  {
                    "stremioId": "tt0903747:1:1",
                    "season": 1,
                    "episode": 1,
                    "title": "Pilot",
                    "overview": null,
                    "thumbnailUrl": null,
                    "released": "2008-01-20T00:00:00.000Z",
                    "isUnreleased": false
                  }
                ]
              }
            ]
          }
        }
        """

        let metaResponse = try JSONDecoder().decode(CatalogMetaResponse.self, from: Data(metaJSON.utf8))
        let sorted = TitleCatalogUtils.sortedSeasons(metaResponse.meta.seasons ?? [])
        XCTAssertEqual(sorted.map(\.season), [1, 2, 0])
        XCTAssertTrue(sorted.last?.isSpecials == true)
        XCTAssertTrue(sorted.last?.episodes.first?.isUnreleased == true)

        let availabilityJSON = """
        {
          "imdbId": "tt0903747",
          "inLibrary": true,
          "movieAvailable": false,
          "episodes": [{"season": 1, "episode": 1}],
          "source": "future_source_v2"
        }
        """
        let availability = try JSONDecoder().decode(LibraryAvailabilityResult.self, from: Data(availabilityJSON.utf8))
        XCTAssertTrue(availability.inLibrary)
        XCTAssertEqual(availability.source, .unknown("future_source_v2"))
        XCTAssertEqual(availability.episodes, [AvailableEpisode(season: 1, episode: 1)])
    }

    // MARK: - Shelf Ordering, Customization & Validation

    func testShelfOrderingToggleAddRemoveAndValidationRules() {
        let defaults: [UserCatalogShelf] = [
            UserCatalogShelf(id: "default-movie-top", mediaType: .movie, catalogId: .top, genre: nil, label: nil, enabled: true),
            UserCatalogShelf(id: "default-series-top", mediaType: .series, catalogId: .top, genre: nil, label: nil, enabled: true),
            UserCatalogShelf(id: "default-movie-year", mediaType: .movie, catalogId: .year, genre: "current", label: nil, enabled: false),
        ]

        // Title resolution
        XCTAssertEqual(CatalogShelfUtils.resolveShelfTitle(defaults[0]), "Popular Movies")
        XCTAssertEqual(CatalogShelfUtils.resolveShelfTitle(defaults[1]), "Popular TV Series")
        XCTAssertEqual(CatalogShelfUtils.resolveShelfTitle(defaults[2], resolvedYear: "2026"), "New Movies (2026)")
        XCTAssertEqual(
            CatalogShelfUtils.resolveShelfTitle(
                UserCatalogShelf(id: "custom-1", mediaType: .movie, catalogId: .imdbRating, genre: "Sci-Fi", label: nil, enabled: true)
            ),
            "Top Rated Sci-Fi Movies"
        )
        XCTAssertEqual(
            CatalogShelfUtils.resolveShelfTitle(
                UserCatalogShelf(id: "custom-2", mediaType: .movie, catalogId: .top, genre: "Action", label: "Weekend Picks", enabled: true)
            ),
            "Weekend Picks"
        )

        // Toggle & reorder preserve existing default-* IDs
        let toggled = CatalogShelfUtils.toggleShelfEnabled(defaults, id: "default-movie-year")
        XCTAssertTrue(toggled[2].enabled)
        let reordered = CatalogShelfUtils.reorderShelf(toggled, fromIndex: 2, toIndex: 0)
        XCTAssertEqual(reordered.map(\.id), ["default-movie-year", "default-movie-top", "default-series-top"])

        // Add custom shelf generates custom-* ID and prevents duplicate tuples
        let addResult = CatalogShelfUtils.addCustomShelf(
            to: reordered,
            mediaType: .movie,
            catalogId: .top,
            genre: "Sci-Fi",
            label: "Sci-Fi Gems"
        )
        guard case .success(let withAdded, let added) = addResult else {
            return XCTFail("Expected custom shelf to be added")
        }
        XCTAssertTrue(added.id.hasPrefix("custom-"))
        XCTAssertEqual(withAdded.count, 4)
        // Existing default IDs preserved
        XCTAssertEqual(withAdded[1].id, "default-movie-top")

        // Duplicate tuple rejected
        let dupResult = CatalogShelfUtils.addCustomShelf(
            to: withAdded,
            mediaType: .movie,
            catalogId: .top,
            genre: "sci-fi",
            label: "Another Label"
        )
        if case .failure(let error) = dupResult {
            XCTAssertEqual(error, .duplicateShelf)
        } else {
            XCTFail("Expected duplicate shelf failure")
        }

        // Year catalog requires valid year or current
        let invalidYear = CatalogShelfUtils.addCustomShelf(
            to: withAdded,
            mediaType: .series,
            catalogId: .year,
            genre: "1700",
            label: nil
        )
        if case .failure(let error) = invalidYear {
            XCTAssertEqual(error, .invalidGenre)
        } else {
            XCTFail("Expected invalid year genre failure")
        }

        // Max 12 shelves enforced
        var fullShelves = withAdded
        var idx = 0
        while fullShelves.count < CatalogShelfUtils.maxShelves {
            let res = CatalogShelfUtils.addCustomShelf(
                to: fullShelves,
                mediaType: .series,
                catalogId: .imdbRating,
                genre: "Genre\(idx)",
                label: nil
            )
            guard case .success(let next, _) = res else {
                return XCTFail("Unexpected failure filling shelves at \(idx)")
            }
            fullShelves = next
            idx += 1
        }
        let overflow = CatalogShelfUtils.addCustomShelf(
            to: fullShelves,
            mediaType: .movie,
            catalogId: .top,
            genre: "Overflow",
            label: nil
        )
        if case .failure(let error) = overflow {
            XCTAssertEqual(error, .maxShelvesReached(12))
        } else {
            XCTFail("Expected max shelves failure")
        }

        // Remove down to min 1 shelf
        let oneLeft = CatalogShelfUtils.removeShelf(
            [defaults[0]],
            id: "default-movie-top"
        )
        XCTAssertEqual(oneLeft.count, 1)
    }

    func testBrowsePaginationDeduplicatesByImdbId() {
        let first = [
            CatalogSearchCard(imdbId: "tt1", mediaType: .movie, title: "One", year: "2024", posterUrl: nil, overview: nil),
            CatalogSearchCard(imdbId: "tt2", mediaType: .movie, title: "Two", year: "2024", posterUrl: nil, overview: nil),
        ]
        let incoming = [
            CatalogSearchCard(imdbId: "tt2", mediaType: .movie, title: "Two Dup", year: "2024", posterUrl: nil, overview: nil),
            CatalogSearchCard(imdbId: "tt3", mediaType: .movie, title: "Three", year: "2025", posterUrl: nil, overview: nil),
        ]
        let merged = CatalogShelfUtils.mergeBrowseItems(existing: first, incoming: incoming)
        XCTAssertEqual(merged.items.map(\.imdbId), ["tt1", "tt2", "tt3"])
        XCTAssertEqual(merged.addedCount, 1)
    }

    // MARK: - Search State Persistence, Min Length, Person Banner & Latest-Request-Wins

    @MainActor
    func testDiscoverStoreSearchPersistencePersonBannerAndLatestRequestWins() async throws {
        let client = makeClient()
        let server = ServerProfile(id: UUID(), name: "Home", baseURL: "https://watch.example.com")
        let store = DiscoverStore(apiClient: client, server: server, token: "tok", searchDebounceNanoseconds: 10_000_000)

        let searchCount = CatalogLockedBox<Int>(0)
        CatalogStubURLProtocol.setHandler { request in
            let url = request.url!
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            let q = components.queryItems?.first(where: { $0.name == "q" })?.value ?? ""
            let type = components.queryItems?.first(where: { $0.name == "type" })?.value ?? "all"

            if url.path == "/api/catalog/search" {
                searchCount.value += 1
                if q == "slow" {
                    // Simulate slower first response arriving after faster second response
                    Thread.sleep(forTimeInterval: 0.15)
                }
                let body = """
                {
                  "query": "\(q)",
                  "type": "\(type)",
                  "results": [
                    { "imdbId": "tt-\(q)-\(type)", "mediaType": "movie", "title": "Result \(q)", "year": "2024", "posterUrl": null }
                  ]
                }
                """
                return CatalogStubURLProtocol.jsonResponse(url: url, status: 200, body: body)
            }
            if url.path.hasPrefix("/api/library/availability/") {
                return CatalogStubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"imdbId":"tt-fast-movie","inLibrary":false,"movieAvailable":false,"episodes":[],"source":"jellyfin"}"#
                )
            }
            return CatalogStubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
        }

        // Single-character typed query does not auto-search via debounce
        store.updateSearchQuery("d")
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(searchCount.value, 0)

        // Explicit submit allows 1-character query
        await store.submitSearchNow()
        XCTAssertEqual(store.searchResults.map(\.imdbId), ["tt-d-all"])

        // Latest-request-wins: start "slow" then supersede with "fast" + movie filter
        store.searchQuery = "slow"
        let slowTask = Task { await store.submitSearchNow() }
        try await Task.sleep(for: .milliseconds(20))
        store.searchQuery = "fast"
        store.setTypeFilter(.movie)
        await store.submitSearchNow()
        await slowTask.value

        XCTAssertEqual(store.searchQuery, "fast")
        XCTAssertEqual(store.typeFilter, .movie)
        XCTAssertEqual(store.searchResults.map(\.imdbId), ["tt-fast-movie"])

        // Person search sets activePerson and clears when query diverges
        store.searchForPerson("Denis Villeneuve")
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(store.activePerson, "Denis Villeneuve")
        XCTAssertEqual(store.searchQuery, "Denis Villeneuve")
        XCTAssertEqual(store.typeFilter, .all)

        store.updateSearchQuery("Dune")
        XCTAssertNil(store.activePerson)
    }

    // MARK: - ArtworkImageCache

    func testArtworkImageCacheUsesCookielessSessionCachesMemoryAndDiskAndHandlesInvalidURL() async throws {
        let config = ArtworkImageCache.makeSessionConfiguration()
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertEqual(config.httpCookieAcceptPolicy, .never)

        // Generate a real 2x2 PNG image
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2))
        let pngData = renderer.pngData { ctx in
            UIColor.cyan.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }

        let fetchCount = CatalogLockedBox<Int>(0)
        CatalogStubURLProtocol.setHandler { request in
            fetchCount.value += 1
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "image/png"]
            )!
            return (response, pngData)
        }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("artwork-cache-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = ArtworkImageCache(
            diskDirectory: tempDir,
            maxDiskBytes: 1_000_000,
            protocolClasses: [CatalogStubURLProtocol.self]
        )

        // Invalid / non-HTTP URL returns nil without hitting network
        let invalid = await cache.image(for: "ftp://example.com/poster.png")
        XCTAssertNil(invalid)
        XCTAssertEqual(fetchCount.value, 0)

        let urlString = "https://images.example.com/poster-1.png"
        let firstLoad = await cache.image(for: urlString)
        XCTAssertNotNil(firstLoad)
        XCTAssertEqual(fetchCount.value, 1)

        // Memory cache hit avoids network
        let secondLoad = await cache.image(for: urlString)
        XCTAssertNotNil(secondLoad)
        XCTAssertEqual(fetchCount.value, 1)

        // Clear memory only -> disk cache hit avoids network
        await cache.clearMemoryCache()
        let diskLoad = await cache.image(for: urlString)
        XCTAssertNotNil(diskLoad)
        XCTAssertEqual(fetchCount.value, 1)
    }

    // MARK: - BroWatchAPIClient+Catalog URL & Header Verification

    func testCatalogAPIClientMethodsConstructExpectedPathsQueryItemsAndHeaders() async throws {
        let client = makeClient()
        let serverID = UUID()
        let seenRequests = CatalogLockedBox<[(method: String, path: String, query: String, auth: String?)]>([])

        CatalogStubURLProtocol.setHandler { request in
            let url = request.url!
            seenRequests.value.append((
                method: request.httpMethod ?? "GET",
                path: url.path,
                query: url.query ?? "",
                auth: request.value(forHTTPHeaderField: "Authorization")
            ))

            switch (request.httpMethod ?? "GET", url.path) {
            case ("GET", "/api/catalog/preferences"), ("PUT", "/api/catalog/preferences"), ("DELETE", "/api/catalog/preferences"):
                return CatalogStubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"preferences":{"shelves":[{"id":"default-movie-top","mediaType":"movie","catalogId":"top","genre":null,"label":null,"enabled":true}],"isDefault":true,"updatedAt":null}}"#
                )
            case ("GET", "/api/catalog/discover/manifest"):
                return CatalogStubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"catalogs":[{"mediaType":"movie","catalogId":"top","name":"Popular","requiresGenre":false,"genres":["Action","Sci-Fi"],"supportsSkip":true}]}"#
                )
            case ("GET", "/api/catalog/discover/browse"):
                return CatalogStubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"type":"movie","catalogId":"top","genre":"Sci-Fi","skip":20,"items":[],"hasMore":false}"#
                )
            case ("GET", "/api/catalog/meta/movie/tt15239678"):
                return CatalogStubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"meta":{"imdbId":"tt15239678","mediaType":"movie","title":"Dune: Part Two","year":"2024","posterUrl":null,"backgroundUrl":null,"overview":null,"genres":[],"imdbRating":"8.5","runtime":"166 min","status":null,"country":null,"awards":null,"cast":[],"directors":[],"writers":[]}}"#
                )
            default:
                return CatalogStubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
        }

        let prefs = try await client.fetchCatalogPreferences(baseURL: "https://watch.example.com", token: "secret-tok", serverID: serverID)
        XCTAssertEqual(prefs.preferences.shelves.count, 1)

        _ = try await client.saveCatalogPreferences(
            baseURL: "https://watch.example.com",
            token: "secret-tok",
            serverID: serverID,
            shelves: prefs.preferences.shelves
        )
        _ = try await client.resetCatalogPreferences(baseURL: "https://watch.example.com", token: "secret-tok", serverID: serverID)
        let manifest = try await client.fetchDiscoverManifest(baseURL: "https://watch.example.com", token: "secret-tok", serverID: serverID)
        XCTAssertEqual(manifest.catalogs.first?.genres, ["Action", "Sci-Fi"])

        let browse = try await client.browseDiscoverCatalog(
            baseURL: "https://watch.example.com",
            token: "secret-tok",
            serverID: serverID,
            mediaType: .movie,
            catalogId: .top,
            genre: "Sci-Fi",
            skip: 20
        )
        XCTAssertEqual(browse.skip, 20)

        let meta = try await client.fetchTitleMeta(
            baseURL: "https://watch.example.com",
            token: "secret-tok",
            serverID: serverID,
            mediaType: .movie,
            imdbId: "tt15239678"
        )
        XCTAssertEqual(meta.meta.title, "Dune: Part Two")

        let calls = seenRequests.value
        XCTAssertEqual(calls.count, 6)
        XCTAssertTrue(calls.allSatisfy { $0.auth == "Bearer secret-tok" })
        XCTAssertTrue(calls[4].query.contains("type=movie"))
        XCTAssertTrue(calls[4].query.contains("catalogId=top"))
        XCTAssertTrue(calls[4].query.contains("genre=Sci-Fi"))
        XCTAssertTrue(calls[4].query.contains("skip=20"))
    }
}
