import Foundation

extension BroWatchAPIClient {
    private static let pathSegmentAllowed: CharacterSet = {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?&=#%")
        return allowed
    }()

    private static func encodePathSegment(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed) ?? value
    }

    func fetchCatalogPreferences(
        baseURL: String,
        token: String,
        serverID: UUID
    ) async throws -> CatalogPreferencesResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/catalog/preferences",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func saveCatalogPreferences(
        baseURL: String,
        token: String,
        serverID: UUID,
        shelves: [UserCatalogShelf]
    ) async throws -> CatalogPreferencesResponse {
        let payload = CatalogShelfUtils.buildPreferencesPayload(from: shelves)
        return try await request(
            baseURL: baseURL,
            path: "/api/catalog/preferences",
            method: "PUT",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func resetCatalogPreferences(
        baseURL: String,
        token: String,
        serverID: UUID
    ) async throws -> CatalogPreferencesResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/catalog/preferences",
            method: "DELETE",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func fetchDiscoverManifest(
        baseURL: String,
        token: String,
        serverID: UUID
    ) async throws -> DiscoverManifestResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/catalog/discover/manifest",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func browseDiscoverCatalog(
        baseURL: String,
        token: String,
        serverID: UUID,
        mediaType: CatalogMediaType,
        catalogId: DiscoverCatalogId,
        genre: String? = nil,
        skip: Int = 0
    ) async throws -> DiscoverBrowseResponse {
        var queryItems = [
            URLQueryItem(name: "type", value: mediaType.rawValue),
            URLQueryItem(name: "catalogId", value: catalogId.rawValue),
        ]
        if let trimmedGenre = genre?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmedGenre.isEmpty {
            queryItems.append(URLQueryItem(name: "genre", value: trimmedGenre))
        }
        if skip > 0 {
            queryItems.append(URLQueryItem(name: "skip", value: String(skip)))
        }

        return try await request(
            baseURL: baseURL,
            path: "/api/catalog/discover/browse",
            method: "GET",
            queryItems: queryItems,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func searchCatalog(
        baseURL: String,
        token: String,
        serverID: UUID,
        query: String,
        type: CatalogSearchType = .all
    ) async throws -> CatalogSearchResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/catalog/search",
            method: "GET",
            queryItems: [
                URLQueryItem(name: "q", value: query.trimmingCharacters(in: .whitespacesAndNewlines)),
                URLQueryItem(name: "type", value: type.rawValue),
            ],
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func fetchTitleMeta(
        baseURL: String,
        token: String,
        serverID: UUID,
        mediaType: CatalogMediaType,
        imdbId: String
    ) async throws -> CatalogMetaResponse {
        let encodedType = Self.encodePathSegment(mediaType.rawValue)
        let encodedID = Self.encodePathSegment(imdbId.trimmingCharacters(in: .whitespacesAndNewlines))
        return try await request(
            baseURL: baseURL,
            path: "/api/catalog/meta/\(encodedType)/\(encodedID)",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true,
            isPathPercentEncoded: true
        )
    }

    func fetchLibraryAvailability(
        baseURL: String,
        token: String,
        serverID: UUID,
        imdbId: String
    ) async throws -> LibraryAvailabilityResult {
        let encodedID = Self.encodePathSegment(imdbId.trimmingCharacters(in: .whitespacesAndNewlines))
        return try await request(
            baseURL: baseURL,
            path: "/api/library/availability/\(encodedID)",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true,
            isPathPercentEncoded: true
        )
    }

    func createRequest(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: CreateRequestPayload,
        idempotencyKey: String? = nil
    ) async throws -> CreateRequestResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/requests",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            idempotencyKey: idempotencyKey
        )
    }
}
