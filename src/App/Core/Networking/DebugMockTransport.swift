#if DEBUG
import Foundation

final class DebugMockURLProtocol: URLProtocol, @unchecked Sendable {
    private struct MockState {
        var scenario: String = ""
        var unreadNotificationIDs: Set<Int> = [101]
        var targets: [NotificationTargetDTO] = []
        var nextTargetID: Int = 500
        var requests: [RequestDTO] = []
        var shelves: [UserCatalogShelf] = MockState.defaultShelves
        var creditBalance: Int = 4

        static let defaultShelves: [UserCatalogShelf] = [
            UserCatalogShelf(id: "default-movie-top", mediaType: .movie, catalogId: .top, genre: nil, label: nil, enabled: true),
            UserCatalogShelf(id: "default-series-top", mediaType: .series, catalogId: .top, genre: nil, label: nil, enabled: true),
        ]
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var state = MockState()

    static func configure(scenario: String) {
        lock.lock()
        state = MockState(
            scenario: scenario,
            unreadNotificationIDs: [101],
            targets: [
                NotificationTargetDTO(
                    id: 1,
                    userId: scenario == "admin" ? 1 : 2,
                    channel: "email",
                    target: scenario == "admin" ? "admin@example.com" : "alex@example.com",
                    label: "Primary",
                    isDefault: true,
                    receiveAdminAlerts: scenario == "admin",
                    createdAt: 1_700_000_000_000,
                    updatedAt: 1_700_000_000_000
                )
            ],
            nextTargetID: 500,
            requests: Self.initialRequests(isAdmin: scenario == "admin"),
            shelves: MockState.defaultShelves,
            creditBalance: 4
        )
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        if url.path == "/api/downloads/events" || url.path == "/api/requests/events" {
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/event-stream; charset=utf-8"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(": connected\n\n".utf8))
            // Keep SSE stream open until stopLoading() so UI tests stay cleanly connected.
            return
        }

        let (response, data) = Self.respond(for: request, url: url)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func respond(for request: URLRequest, url: URL) -> (HTTPURLResponse, Data) {
        lock.lock()
        defer { lock.unlock() }

        let scenario = state.scenario
        let method = request.httpMethod ?? "GET"

        switch (method, url.path) {
        case ("GET", "/api/info"):
            if url.host == "legacy.example.com" {
                return json(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
            return json(
                url: url,
                status: 200,
                body: #"{"app":"bro-watch","version":"0.2.0","apiVersion":1}"#
            )

        case ("GET", "/api/health"):
            return json(url: url, status: 200, body: #"{"ok":true}"#)

        case ("GET", "/api/auth/status"):
            let needsSetup = scenario == "setup"
            return json(url: url, status: 200, body: #"{"needsSetup":\#(needsSetup)}"#)

        case ("POST", "/api/auth/login"):
            let body = readBody(from: request)
            if body.contains(#""password":"wrong""#) {
                return json(url: url, status: 401, body: #"{"error":"Invalid username or password"}"#)
            }
            if scenario == "admin" || body.contains(#""username":"admin""#) {
                return json(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":1,"username":"admin","role":"admin"},"token":"mock-admin-token","expiresAt":1800000000000}"#
                )
            }
            return json(
                url: url,
                status: 200,
                body: #"{"user":{"id":2,"username":"alex","role":"user"},"token":"mock-user-token","expiresAt":1800000000000}"#
            )

        case ("POST", "/api/auth/setup"):
            return json(
                url: url,
                status: 201,
                body: #"{"user":{"id":1,"username":"admin","role":"admin"},"token":"mock-setup-token","expiresAt":1800000000000}"#
            )

        case ("POST", "/api/auth/logout"):
            return json(url: url, status: 200, body: #"{"ok":true}"#)

        case ("GET", "/api/credits/me"):
            let isAdmin = scenario == "admin"
            let nextRefill = Int64(Date().addingTimeInterval(3 * 3600).timeIntervalSince1970 * 1000)
            let response = MyCreditsResponse(
                enabled: true,
                unlimited: isAdmin,
                balance: isAdmin ? nil : 4,
                dailyAllowance: isAdmin ? nil : 5,
                dailyAllowanceOverride: nil,
                defaultDailyCredits: 5,
                serverTimezone: "UTC",
                lastRefillDay: isAdmin ? nil : "2026-12-25",
                nextRefillAt: isAdmin ? nil : nextRefill,
                entries: [
                    CreditLedgerEntryDTO(
                        id: 2, userId: isAdmin ? 1 : 2, delta: -1, balanceAfter: 4,
                        reason: .requestSpend, requestId: 42, actorUserId: nil,
                        actorUsername: nil, note: "Dune: Part Two", createdAt: 1_700_000_200_000
                    ),
                    CreditLedgerEntryDTO(
                        id: 1, userId: isAdmin ? 1 : 2, delta: 5, balanceAfter: 5,
                        reason: .dailyRefill, requestId: nil, actorUserId: nil,
                        actorUsername: nil, note: nil, createdAt: 1_700_000_000_000
                    ),
                ],
                pagination: PaginationMeta(page: 1, pageSize: 20, total: 2, totalPages: 1)
            )
            return encodeJSON(url: url, status: 200, value: response)

        case ("GET", "/api/notifications"):
            let userId = scenario == "admin" ? 1 : 2
            let firstReadAt: Int64? = state.unreadNotificationIDs.contains(101) ? nil : 1_700_000_500_000
            let list = NotificationsListResponse(
                notifications: [
                    NotificationDTO(
                        id: 101,
                        userId: userId,
                        category: .requestResolved,
                        requestId: 42,
                        title: "Dune: Part Two is available",
                        body: "Your movie request has been fulfilled.",
                        metadata: [:],
                        readAt: firstReadAt,
                        createdAt: 1_700_000_400_000
                    ),
                    NotificationDTO(
                        id: 100,
                        userId: userId,
                        category: .requestCreated,
                        requestId: 41,
                        title: "Request submitted",
                        body: "Severance Season 2 queued for review.",
                        metadata: [:],
                        readAt: 1_700_000_100_000,
                        createdAt: 1_700_000_050_000
                    ),
                ],
                unreadCount: state.unreadNotificationIDs.count,
                pagination: PaginationMeta(page: 1, pageSize: 20, total: 2, totalPages: 1)
            )
            return encodeJSON(url: url, status: 200, value: list)

        case ("POST", "/api/notifications/read-all"):
            let marked = state.unreadNotificationIDs.count
            state.unreadNotificationIDs.removeAll()
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            return encodeJSON(
                url: url,
                status: 200,
                value: MarkAllNotificationsReadResponse(markedCount: marked, unreadCount: 0, readAt: nowMs)
            )

        case ("POST", let path) where path.hasPrefix("/api/notifications/") && path.hasSuffix("/read"):
            let idPart = path
                .replacingOccurrences(of: "/api/notifications/", with: "")
                .replacingOccurrences(of: "/read", with: "")
            let id = Int(idPart) ?? 101
            state.unreadNotificationIDs.remove(id)
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let updated = NotificationDTO(
                id: id,
                userId: scenario == "admin" ? 1 : 2,
                category: .requestResolved,
                requestId: 42,
                title: "Dune: Part Two is available",
                body: "Your movie request has been fulfilled.",
                metadata: [:],
                readAt: nowMs,
                createdAt: 1_700_000_400_000
            )
            return encodeJSON(
                url: url,
                status: 200,
                value: MarkNotificationReadResponse(notification: updated, unreadCount: state.unreadNotificationIDs.count)
            )

        case ("GET", "/api/me/notification-targets"):
            return encodeJSON(
                url: url,
                status: 200,
                value: NotificationTargetsListResponse(targets: state.targets, maxPerChannel: 5)
            )

        case ("POST", "/api/me/notification-targets"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let email = (obj["target"] as? String) ?? "new@example.com"
            let label = obj["label"] as? String
            let isDefault = (obj["isDefault"] as? Bool) ?? false
            let adminAlerts = (obj["receiveAdminAlerts"] as? Bool) ?? false
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let created = NotificationTargetDTO(
                id: state.nextTargetID,
                userId: scenario == "admin" ? 1 : 2,
                channel: "email",
                target: email,
                label: label,
                isDefault: isDefault,
                receiveAdminAlerts: adminAlerts,
                createdAt: nowMs,
                updatedAt: nowMs
            )
            state.nextTargetID += 1
            state.targets.append(created)
            return encodeJSON(url: url, status: 201, value: NotificationTargetResponse(target: created))

        case ("PATCH", let path) where path.hasPrefix("/api/me/notification-targets/"):
            let id = Int(path.replacingOccurrences(of: "/api/me/notification-targets/", with: "")) ?? -1
            guard let idx = state.targets.firstIndex(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Notification target not found"}"#)
            }
            let existing = state.targets[idx]
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let nextLabel: String? = obj.keys.contains("label") ? (obj["label"] as? String) : existing.label
            let nextDefault = (obj["isDefault"] as? Bool) ?? existing.isDefault
            let nextAdmin = (obj["receiveAdminAlerts"] as? Bool) ?? existing.receiveAdminAlerts
            let updated = NotificationTargetDTO(
                id: existing.id,
                userId: existing.userId,
                channel: existing.channel,
                target: existing.target,
                label: nextLabel,
                isDefault: nextDefault,
                receiveAdminAlerts: nextAdmin,
                createdAt: existing.createdAt,
                updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
            )
            state.targets[idx] = updated
            return encodeJSON(url: url, status: 200, value: NotificationTargetResponse(target: updated))

        case ("DELETE", let path) where path.hasPrefix("/api/me/notification-targets/"):
            let id = Int(path.replacingOccurrences(of: "/api/me/notification-targets/", with: "")) ?? -1
            state.targets.removeAll { $0.id == id }
            return encodeJSON(url: url, status: 200, value: DeleteNotificationTargetResponse(deleted: true, id: id))

        case ("GET", "/api/requests"):
            let statusParam = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "status" })?.value
            let allowedStatuses: Set<String>? = statusParam.map { Set($0.split(separator: ",").map(String.init)) }
            let filtered = state.requests.filter { req in
                guard let allowedStatuses else { return true }
                return allowedStatuses.contains(req.status.rawValue)
            }
            let counts = Self.computeStatusCounts(state.requests)
            return encodeJSON(
                url: url,
                status: 200,
                value: RequestsListResponse(
                    requests: filtered,
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: filtered.count, totalPages: 1),
                    statusCounts: counts
                )
            )

        case ("GET", let path) where path.hasPrefix("/api/requests/"):
            let id = Int(path.replacingOccurrences(of: "/api/requests/", with: "")) ?? -1
            guard let req = state.requests.first(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            return encodeJSON(url: url, status: 200, value: RequestResponse(request: req))

        case ("DELETE", let path) where path.hasPrefix("/api/requests/"):
            let id = Int(path.replacingOccurrences(of: "/api/requests/", with: "")) ?? -1
            guard let idx = state.requests.firstIndex(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            let updated = Self.mutateMockRequest(state.requests[idx], action: "cancel", itemIds: nil, text: nil)
            state.requests[idx] = updated
            return encodeJSON(url: url, status: 200, value: RequestResponse(request: updated))

        case ("POST", let path) where path.hasPrefix("/api/requests/") && path.hasSuffix("/fulfill-external"):
            let id = Int(
                path.replacingOccurrences(of: "/api/requests/", with: "")
                    .replacingOccurrences(of: "/fulfill-external", with: "")
            ) ?? -1
            guard let idx = state.requests.firstIndex(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let itemIds = obj["requestItemIds"] as? [Int]
            let note = obj["note"] as? String
            let updated = Self.mutateMockRequest(state.requests[idx], action: "external", itemIds: itemIds, text: note)
            state.requests[idx] = updated
            return encodeJSON(url: url, status: 200, value: RequestResponse(request: updated))

        case ("POST", let path) where path.hasPrefix("/api/requests/") && path.hasSuffix("/decline"):
            let id = Int(
                path.replacingOccurrences(of: "/api/requests/", with: "")
                    .replacingOccurrences(of: "/decline", with: "")
            ) ?? -1
            guard let idx = state.requests.firstIndex(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let itemIds = obj["requestItemIds"] as? [Int]
            let reason = obj["reason"] as? String
            let updated = Self.mutateMockRequest(state.requests[idx], action: "decline", itemIds: itemIds, text: reason)
            state.requests[idx] = updated
            return encodeJSON(url: url, status: 200, value: RequestResponse(request: updated))

        case ("POST", let path) where path.hasPrefix("/api/requests/") && path.hasSuffix("/reopen"):
            let id = Int(
                path.replacingOccurrences(of: "/api/requests/", with: "")
                    .replacingOccurrences(of: "/reopen", with: "")
            ) ?? -1
            guard let idx = state.requests.firstIndex(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let itemIds = obj["requestItemIds"] as? [Int]
            let updated = Self.mutateMockRequest(state.requests[idx], action: "reopen", itemIds: itemIds, text: nil)
            state.requests[idx] = updated
            return encodeJSON(url: url, status: 200, value: RequestResponse(request: updated))

        // MARK: - Catalog, Discover, Title Meta, Availability & Request Create (T05)

        case ("GET", "/api/catalog/preferences"):
            return encodeJSON(
                url: url,
                status: 200,
                value: CatalogPreferencesResponse(
                    preferences: UserCatalogPreferences(shelves: state.shelves, isDefault: true, updatedAt: nil)
                )
            )

        case ("PUT", "/api/catalog/preferences"):
            let bodyData = Data(readBody(from: request).utf8)
            if let decoded = try? JSONDecoder().decode(UpdateCatalogPreferencesPayload.self, from: bodyData) {
                state.shelves = decoded.shelves
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: CatalogPreferencesResponse(
                    preferences: UserCatalogPreferences(
                        shelves: state.shelves,
                        isDefault: false,
                        updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
                    )
                )
            )

        case ("DELETE", "/api/catalog/preferences"):
            state.shelves = MockState.defaultShelves
            return encodeJSON(
                url: url,
                status: 200,
                value: CatalogPreferencesResponse(
                    preferences: UserCatalogPreferences(shelves: state.shelves, isDefault: true, updatedAt: nil)
                )
            )

        case ("GET", "/api/catalog/discover/manifest"):
            return encodeJSON(
                url: url,
                status: 200,
                value: DiscoverManifestResponse(catalogs: [
                    DiscoverCatalogDefinition(
                        mediaType: .movie,
                        catalogId: .top,
                        name: "Popular",
                        requiresGenre: false,
                        genres: ["Action", "Drama", "Sci-Fi"],
                        supportsSkip: true
                    ),
                    DiscoverCatalogDefinition(
                        mediaType: .series,
                        catalogId: .top,
                        name: "Popular",
                        requiresGenre: false,
                        genres: ["Drama", "Sci-Fi", "Thriller"],
                        supportsSkip: true
                    ),
                    DiscoverCatalogDefinition(
                        mediaType: .movie,
                        catalogId: .year,
                        name: "New",
                        requiresGenre: true,
                        genres: ["2026", "2025", "2024"],
                        supportsSkip: true
                    ),
                ])
            )

        case ("GET", "/api/catalog/discover/browse"):
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let mediaTypeRaw = components?.queryItems?.first(where: { $0.name == "type" })?.value ?? "movie"
            let catalogIdRaw = components?.queryItems?.first(where: { $0.name == "catalogId" })?.value ?? "top"
            let mediaType = CatalogMediaType(rawValue: mediaTypeRaw) ?? .movie
            let catalogId = DiscoverCatalogId(rawValue: catalogIdRaw) ?? .top
            let items: [CatalogSearchCard] = mediaType == .movie
                ? [
                    CatalogSearchCard(imdbId: "tt15239678", mediaType: .movie, title: "Dune: Part Two", year: "2024", posterUrl: nil, overview: "Paul Atreides unites with the Fremen."),
                    CatalogSearchCard(imdbId: "tt0133093", mediaType: .movie, title: "The Matrix", year: "1999", posterUrl: nil, overview: "A hacker discovers reality."),
                ]
                : [
                    CatalogSearchCard(imdbId: "tt11280740", mediaType: .series, title: "Severance", year: "2022", posterUrl: nil, overview: "Work-life balance taken literally."),
                ]
            return encodeJSON(
                url: url,
                status: 200,
                value: DiscoverBrowseResponse(
                    type: mediaType,
                    catalogId: catalogId,
                    genre: components?.queryItems?.first(where: { $0.name == "genre" })?.value,
                    skip: 0,
                    items: items,
                    hasMore: false
                )
            )

        case ("GET", "/api/catalog/search"):
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let q = components?.queryItems?.first(where: { $0.name == "q" })?.value ?? ""
            let typeRaw = components?.queryItems?.first(where: { $0.name == "type" })?.value ?? "all"
            let searchType = CatalogSearchType(rawValue: typeRaw) ?? .all
            let allResults: [CatalogSearchCard] = [
                CatalogSearchCard(imdbId: "tt15239678", mediaType: .movie, title: "Dune: Part Two", year: "2024", posterUrl: nil, overview: "Paul Atreides unites with the Fremen."),
                CatalogSearchCard(imdbId: "tt11280740", mediaType: .series, title: "Severance", year: "2022", posterUrl: nil, overview: "Work-life balance taken literally."),
            ]
            let filtered = allResults.filter { card in
                let matchesType = searchType == .all || card.mediaType.rawValue == searchType.rawValue
                let matchesText = q.isEmpty
                    || card.title.localizedCaseInsensitiveContains(q)
                    || q.localizedCaseInsensitiveContains("Denis")
                return matchesType && matchesText
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: CatalogSearchResponse(query: q, type: searchType, results: filtered)
            )

        case ("GET", let path) where path.hasPrefix("/api/catalog/meta/"):
            let parts = path.replacingOccurrences(of: "/api/catalog/meta/", with: "").split(separator: "/")
            let typeRaw = parts.first.map(String.init) ?? "movie"
            let imdbId = parts.dropFirst().first.map(String.init) ?? "tt15239678"
            if typeRaw == "series" || imdbId == "tt11280740" {
                let seriesMeta = CatalogMetaDTO(
                    imdbId: "tt11280740",
                    mediaType: .series,
                    title: "Severance",
                    year: "2022",
                    posterUrl: nil,
                    backgroundUrl: nil,
                    overview: "Mark leads a team of office workers whose memories have been surgically divided.",
                    genres: ["Drama", "Sci-Fi", "Thriller"],
                    imdbRating: "8.7",
                    runtime: "55 min",
                    status: "Continuing",
                    country: "United States",
                    awards: "Won 2 Primetime Emmys",
                    cast: ["Adam Scott", "Britt Lower"],
                    directors: ["Ben Stiller"],
                    writers: ["Dan Erickson"],
                    seasons: [
                        CatalogSeasonDTO(
                            season: 1,
                            label: "Season 1",
                            isSpecials: false,
                            episodeCount: 2,
                            episodes: [
                                CatalogEpisodeDTO(stremioId: "tt11280740:1:1", season: 1, episode: 1, title: "Good News About Hell", overview: nil, thumbnailUrl: nil, released: "2022-02-18T00:00:00.000Z", isUnreleased: false),
                                CatalogEpisodeDTO(stremioId: "tt11280740:1:2", season: 1, episode: 2, title: "Half Loop", overview: nil, thumbnailUrl: nil, released: "2022-02-18T00:00:00.000Z", isUnreleased: false),
                            ]
                        ),
                        CatalogSeasonDTO(
                            season: 0,
                            label: "Specials",
                            isSpecials: true,
                            episodeCount: 1,
                            episodes: [
                                CatalogEpisodeDTO(stremioId: "tt11280740:0:1", season: 0, episode: 1, title: "Inside Lumon", overview: nil, thumbnailUrl: nil, released: nil, isUnreleased: true),
                            ]
                        ),
                    ]
                )
                return encodeJSON(url: url, status: 200, value: CatalogMetaResponse(meta: seriesMeta))
            }
            let movieMeta = CatalogMetaDTO(
                imdbId: imdbId,
                mediaType: .movie,
                title: imdbId == "tt0133093" ? "The Matrix" : "Dune: Part Two",
                year: imdbId == "tt0133093" ? "1999" : "2024",
                posterUrl: nil,
                backgroundUrl: nil,
                overview: "Paul Atreides unites with Chani and the Fremen while seeking revenge.",
                genres: ["Sci-Fi", "Adventure"],
                imdbRating: "8.5",
                runtime: "166 min",
                status: "Released",
                country: "United States",
                awards: "Won 2 Oscars",
                cast: ["Timothee Chalamet", "Zendaya"],
                directors: ["Denis Villeneuve"],
                writers: ["Jon Spaihts"],
                seasons: nil
            )
            return encodeJSON(url: url, status: 200, value: CatalogMetaResponse(meta: movieMeta))

        case ("GET", let path) where path.hasPrefix("/api/library/availability/"):
            let imdbId = path.replacingOccurrences(of: "/api/library/availability/", with: "")
            if imdbId == "tt0133093" {
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: LibraryAvailabilityResult(
                        imdbId: imdbId,
                        inLibrary: true,
                        movieAvailable: true,
                        episodes: [],
                        source: .jellyfin
                    )
                )
            }
            if imdbId == "tt11280740" {
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: LibraryAvailabilityResult(
                        imdbId: imdbId,
                        inLibrary: true,
                        movieAvailable: false,
                        episodes: [AvailableEpisode(season: 1, episode: 1)],
                        source: .jellyfin
                    )
                )
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: LibraryAvailabilityResult(
                    imdbId: imdbId,
                    inLibrary: false,
                    movieAvailable: false,
                    episodes: [],
                    source: .jellyfin
                )
            )

        case ("POST", "/api/requests"):
            let isAdmin = scenario == "admin"
            if !isAdmin && state.creditBalance > 0 {
                state.creditBalance -= 1
            }
            let nextRefill = Int64(Date().addingTimeInterval(3 * 3600).timeIntervalSince1970 * 1000)
            let summary = CreditSummaryDTO(
                enabled: true,
                unlimited: isAdmin,
                balance: isAdmin ? nil : state.creditBalance,
                dailyAllowance: isAdmin ? nil : 5,
                dailyAllowanceOverride: nil,
                defaultDailyCredits: 5,
                serverTimezone: "UTC",
                lastRefillDay: isAdmin ? nil : "2026-12-25",
                nextRefillAt: isAdmin ? nil : nextRefill
            )
            let created = CreatedRequestSummaryDTO(
                id: 900,
                mediaType: .movie,
                imdbId: "tt15239678",
                title: "Dune: Part Two",
                status: "pending",
                version: 1
            )
            return encodeJSON(
                url: url,
                status: 201,
                value: CreateRequestResponse(
                    request: created,
                    addedCount: 1,
                    skippedDuplicateCount: 0,
                    skippedLibraryCount: 0,
                    creditSummary: summary
                )
            )

        default:
            return json(url: url, status: 404, body: #"{"error":"Not found"}"#)
        }
    }

    private static func readBody(from request: URLRequest) -> String {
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

    private static func encodeJSON<T: Encodable>(url: URL, status: Int, value: T) -> (HTTPURLResponse, Data) {
        let data = (try? JSONEncoder().encode(value)) ?? Data("{}".utf8)
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, data)
    }

    private static func initialRequests(isAdmin: Bool) -> [RequestDTO] {
        let nowMs: Int64 = 1_700_000_400_000
        let movie = RequestDTO(
            id: 42,
            userId: 2,
            username: isAdmin ? "alex" : nil,
            mediaType: .movie,
            imdbId: "tt15239678",
            title: "Dune: Part Two",
            year: "2024",
            posterUrl: nil,
            note: "4K HDR please",
            status: .pending,
            fulfillmentMode: nil,
            fulfillmentNote: nil,
            declineReason: nil,
            version: 1,
            counts: RequestCounts(total: 1, available: 0, downloading: 0, pending: 1, failed: 0, declined: 0, cancelled: 0),
            progress: 0,
            items: [
                RequestItemDTO(
                    id: 421,
                    requestId: 42,
                    season: -1,
                    episode: -1,
                    episodeTitle: nil,
                    status: .pending,
                    fulfillmentMethod: nil,
                    fulfillmentNote: nil,
                    declineReason: nil,
                    resolvedBy: nil,
                    resolvedAt: nil,
                    progress: 0,
                    createdAt: nowMs,
                    updatedAt: nowMs,
                    downloadId: nil
                ),
            ],
            notifyTargets: nil,
            createdAt: nowMs,
            updatedAt: nowMs,
            hasOverlap: isAdmin ? true : nil,
            overlappingRequests: isAdmin ? [
                RequestOverlapInfo(
                    requestId: 39,
                    userId: 3,
                    username: "sam",
                    status: .pending,
                    overlappingItems: [RequestOverlapEpisode(season: -1, episode: -1)]
                )
            ] : nil
        )

        let series = RequestDTO(
            id: 41,
            userId: 2,
            username: isAdmin ? "alex" : nil,
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            year: "2022",
            posterUrl: nil,
            note: nil,
            status: .partial,
            fulfillmentMode: .external,
            fulfillmentNote: nil,
            declineReason: nil,
            version: 2,
            counts: RequestCounts(total: 2, available: 1, downloading: 0, pending: 0, failed: 0, declined: 1, cancelled: 0),
            progress: 50,
            items: [
                RequestItemDTO(
                    id: 411,
                    requestId: 41,
                    season: 2,
                    episode: 1,
                    episodeTitle: "Hello, Ms. Cobel",
                    status: .available,
                    fulfillmentMethod: .external,
                    fulfillmentNote: "Added manually",
                    declineReason: nil,
                    resolvedBy: 1,
                    resolvedAt: nowMs - 10_000,
                    progress: 100,
                    createdAt: nowMs - 50_000,
                    updatedAt: nowMs - 10_000,
                    downloadId: nil
                ),
                RequestItemDTO(
                    id: 412,
                    requestId: 41,
                    season: 2,
                    episode: 2,
                    episodeTitle: "Goodbye, Mrs. Selvig",
                    status: .declined,
                    fulfillmentMethod: nil,
                    fulfillmentNote: nil,
                    declineReason: "Episode not released yet",
                    resolvedBy: 1,
                    resolvedAt: nowMs - 5_000,
                    progress: 0,
                    createdAt: nowMs - 50_000,
                    updatedAt: nowMs - 5_000,
                    downloadId: nil
                ),
            ],
            notifyTargets: nil,
            createdAt: nowMs - 50_000,
            updatedAt: nowMs - 5_000,
            hasOverlap: isAdmin ? false : nil,
            overlappingRequests: nil
        )

        return [movie, series]
    }

    private static func computeStatusCounts(_ requests: [RequestDTO]) -> RequestStatusCounts {
        var pending = 0
        var active = 0
        var partialFailed = 0
        var completed = 0
        var declined = 0
        for req in requests {
            switch req.status {
            case .pending: pending += 1
            case .downloading: active += 1
            case .partial, .failed: partialFailed += 1
            case .available: completed += 1
            case .declined, .cancelled: declined += 1
            case .unknown: break
            }
        }
        return RequestStatusCounts(
            all: requests.count,
            pending: pending,
            active: active,
            partialFailed: partialFailed,
            completed: completed,
            declined: declined
        )
    }

    private static func mutateMockRequest(
        _ req: RequestDTO,
        action: String,
        itemIds: [Int]?,
        text: String?
    ) -> RequestDTO {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let targetSet = itemIds.map(Set.init)
        let updatedItems: [RequestItemDTO] = req.items.map { item in
            let targeted = targetSet?.contains(item.id) ?? true
            guard targeted else { return item }
            switch action {
            case "cancel":
                return RequestItemDTO(
                    id: item.id, requestId: item.requestId, season: item.season, episode: item.episode,
                    episodeTitle: item.episodeTitle, status: .cancelled, fulfillmentMethod: item.fulfillmentMethod,
                    fulfillmentNote: item.fulfillmentNote, declineReason: item.declineReason,
                    resolvedBy: item.resolvedBy, resolvedAt: item.resolvedAt, progress: item.progress,
                    createdAt: item.createdAt, updatedAt: nowMs, downloadId: item.downloadId
                )
            case "external":
                return RequestItemDTO(
                    id: item.id, requestId: item.requestId, season: item.season, episode: item.episode,
                    episodeTitle: item.episodeTitle, status: .available, fulfillmentMethod: .external,
                    fulfillmentNote: text, declineReason: nil,
                    resolvedBy: 1, resolvedAt: nowMs, progress: 100,
                    createdAt: item.createdAt, updatedAt: nowMs, downloadId: item.downloadId
                )
            case "decline":
                return RequestItemDTO(
                    id: item.id, requestId: item.requestId, season: item.season, episode: item.episode,
                    episodeTitle: item.episodeTitle, status: .declined, fulfillmentMethod: nil,
                    fulfillmentNote: nil, declineReason: text,
                    resolvedBy: 1, resolvedAt: nowMs, progress: 0,
                    createdAt: item.createdAt, updatedAt: nowMs, downloadId: item.downloadId
                )
            case "reopen":
                guard item.status == .declined else { return item }
                return RequestItemDTO(
                    id: item.id, requestId: item.requestId, season: item.season, episode: item.episode,
                    episodeTitle: item.episodeTitle, status: .pending, fulfillmentMethod: nil,
                    fulfillmentNote: nil, declineReason: nil,
                    resolvedBy: nil, resolvedAt: nil, progress: 0,
                    createdAt: item.createdAt, updatedAt: nowMs, downloadId: item.downloadId
                )
            default:
                return item
            }
        }

        let counts = RequestCounts(
            total: updatedItems.count,
            available: updatedItems.filter { $0.status == .available }.count,
            downloading: updatedItems.filter { $0.status == .downloading || $0.status == .queued }.count,
            pending: updatedItems.filter { $0.status == .pending }.count,
            failed: updatedItems.filter { $0.status == .failed }.count,
            declined: updatedItems.filter { $0.status == .declined }.count,
            cancelled: updatedItems.filter { $0.status == .cancelled }.count
        )

        let nextStatus: RequestStatus
        if action == "cancel" || counts.cancelled == counts.total {
            nextStatus = .cancelled
        } else if counts.available == counts.total {
            nextStatus = .available
        } else if counts.declined == counts.total {
            nextStatus = .declined
        } else if counts.pending == counts.total {
            nextStatus = .pending
        } else if counts.downloading > 0 {
            nextStatus = .downloading
        } else {
            nextStatus = .partial
        }

        return RequestDTO(
            id: req.id,
            userId: req.userId,
            username: req.username,
            mediaType: req.mediaType,
            imdbId: req.imdbId,
            title: req.title,
            year: req.year,
            posterUrl: req.posterUrl,
            note: req.note,
            status: nextStatus,
            fulfillmentMode: action == "external" ? .external : req.fulfillmentMode,
            fulfillmentNote: action == "external" ? text : req.fulfillmentNote,
            declineReason: action == "decline" ? text : (action == "reopen" ? nil : req.declineReason),
            version: req.version + 1,
            counts: counts,
            progress: counts.total > 0 ? Double(counts.available) / Double(counts.total) * 100 : 0,
            items: updatedItems,
            notifyTargets: req.notifyTargets,
            createdAt: req.createdAt,
            updatedAt: nowMs,
            hasOverlap: req.hasOverlap,
            overlappingRequests: req.overlappingRequests
        )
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
#endif
