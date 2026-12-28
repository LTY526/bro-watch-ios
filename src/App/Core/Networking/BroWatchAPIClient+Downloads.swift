import Foundation

extension BroWatchAPIClient {
    // MARK: - Streams & Batch Matching (Admin)

    func fetchStreams(
        baseURL: String,
        token: String,
        serverID: UUID,
        mediaType: CatalogMediaType,
        stremioId: String
    ) async throws -> StreamsResponse {
        let encodedType = Self.encodePathSegment(mediaType.rawValue)
        let encodedID = Self.encodePathSegment(stremioId)
        return try await request(
            baseURL: baseURL,
            path: "/api/streams/\(encodedType)/\(encodedID)",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 30,
            isPathPercentEncoded: true
        )
    }

    func batchMatchStreams(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: BatchMatchRequestPayload
    ) async throws -> BatchMatchResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/streams/batch-match",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 45
        )
    }

    // MARK: - Filesystem & Path Preview (Admin)

    func fetchMediaRoots(
        baseURL: String,
        token: String,
        serverID: UUID
    ) async throws -> MediaRootsResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/files/roots",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func browseMediaDirectory(
        baseURL: String,
        token: String,
        serverID: UUID,
        path: String? = nil,
        scope: String? = nil
    ) async throws -> BrowseMediaResult {
        var queryItems: [URLQueryItem] = []
        if let path, !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            queryItems.append(URLQueryItem(name: "path", value: path))
        }
        if let scope {
            let trimmedScope = scope.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedScope.isEmpty {
                queryItems.append(URLQueryItem(name: "scope", value: trimmedScope))
            }
        }
        return try await request(
            baseURL: baseURL,
            path: "/api/files/browse",
            method: "GET",
            queryItems: queryItems,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func createMediaDirectory(
        baseURL: String,
        token: String,
        serverID: UUID,
        parentPath: String,
        name: String
    ) async throws -> CreatedMediaDirResult {
        try await request(
            baseURL: baseURL,
            path: "/api/files/mkdir",
            method: "POST",
            body: CreateMediaDirPayload(parentPath: parentPath, name: name),
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func previewDestinationPath(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: PreviewPathPayload
    ) async throws -> PreviewPathResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/files/preview-path",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    // MARK: - Settings Defaults Subset (Admin, Conflict-Isolated from T08)

    func fetchDownloadDefaultsSettings(
        baseURL: String,
        token: String,
        serverID: UUID
    ) async throws -> DownloadDefaultsSettingsResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/settings",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    // MARK: - Downloads (Admin)

    func fetchLastDestination(
        baseURL: String,
        token: String,
        serverID: UUID,
        mediaType: CatalogMediaType,
        imdbId: String
    ) async throws -> LastDestinationResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/downloads/last-destination",
            method: "GET",
            queryItems: [
                URLQueryItem(name: "mediaType", value: mediaType.rawValue),
                URLQueryItem(name: "imdbId", value: imdbId),
            ],
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func fetchDownloads(
        baseURL: String,
        token: String,
        serverID: UUID,
        status: String? = nil,
        sourceProvider: String? = nil,
        page: Int? = nil,
        pageSize: Int? = nil,
        limit: Int? = nil
    ) async throws -> DownloadsListResponse {
        var queryItems: [URLQueryItem] = []
        if let status, !status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: status))
        }
        if let sourceProvider {
            let trimmedProvider = sourceProvider.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedProvider.isEmpty {
                queryItems.append(URLQueryItem(name: "sourceProvider", value: trimmedProvider))
            }
        }
        if let page {
            queryItems.append(URLQueryItem(name: "page", value: String(max(1, page))))
        }
        if let pageSize {
            queryItems.append(URLQueryItem(name: "pageSize", value: String(max(1, pageSize))))
        }
        if let limit {
            queryItems.append(URLQueryItem(name: "limit", value: String(max(1, limit))))
        }
        return try await request(
            baseURL: baseURL,
            path: "/api/downloads",
            method: "GET",
            queryItems: queryItems,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    /// Enqueues a single download via `POST /api/downloads`.
    /// Server does NOT support `Idempotency-Key` on this route — callers must lock submit in flight and never auto-retry.
    func enqueueDownload(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: EnqueueDownloadPayload
    ) async throws -> DownloadResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/downloads",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            idempotencyKey: nil
        )
    }

    /// Enqueues a batch of downloads via `POST /api/downloads` (`{ items } -> { downloads }`).
    /// Server does NOT support `Idempotency-Key` on this route — callers must lock submit in flight and never auto-retry.
    func enqueueDownloadsBatch(
        baseURL: String,
        token: String,
        serverID: UUID,
        items: [EnqueueDownloadPayload]
    ) async throws -> BatchDownloadResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/downloads",
            method: "POST",
            body: BatchEnqueueDownloadPayload(items: items),
            token: token,
            serverID: serverID,
            requiresAuth: true,
            idempotencyKey: nil
        )
    }

    func pauseDownload(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> DownloadResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/downloads/\(id)/pause",
            method: "POST",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func resumeDownload(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> DownloadResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/downloads/\(id)/resume",
            method: "POST",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func cancelDownload(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> DownloadResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/downloads/\(id)/cancel",
            method: "POST",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func retryDownload(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int,
        payload: RetryDownloadPayload = RetryDownloadPayload()
    ) async throws -> DownloadResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/downloads/\(id)/retry",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 30
        )
    }

    func deleteDownloadHistory(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> OkResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/downloads/\(id)",
            method: "DELETE",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    // MARK: - Atomic Request Fulfillment with Downloads (Admin)

    func fulfillRequestWithDownload(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int,
        payload: FulfillRequestPayload,
        idempotencyKey: String?
    ) async throws -> FulfillRequestResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/requests/\(id)/fulfill",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            idempotencyKey: idempotencyKey,
            timeout: 30
        )
    }

    // MARK: - Subtitles (Admin)

    func fetchSubtitleTargets(
        baseURL: String,
        token: String,
        serverID: UUID,
        mediaType: CatalogMediaType,
        imdbId: String
    ) async throws -> SubtitleTargetsResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/subtitles/targets",
            method: "GET",
            queryItems: [
                URLQueryItem(name: "mediaType", value: mediaType.rawValue),
                URLQueryItem(name: "imdbId", value: imdbId),
            ],
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 20
        )
    }

    func searchSubtitles(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: SubtitleSearchRequestPayload
    ) async throws -> SubtitleSearchResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/subtitles/search",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 30
        )
    }

    func batchMatchSubtitles(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: BatchSubtitleMatchRequestPayload
    ) async throws -> BatchSubtitleMatchResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/subtitles/batch-match",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 60
        )
    }

    func downloadSubtitleSingle(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: DownloadSubtitleItemPayload
    ) async throws -> DownloadSubtitleSingleResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/subtitles/download",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 30
        )
    }

    func downloadSubtitlesBatch(
        baseURL: String,
        token: String,
        serverID: UUID,
        items: [DownloadSubtitleItemPayload]
    ) async throws -> DownloadSubtitleBatchResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/subtitles/download",
            method: "POST",
            body: DownloadSubtitlesBatchPayload(items: items),
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 60
        )
    }

    // MARK: - OpenList & External Sources (Admin)

    func listOpenListDirectory(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: OpenListListPayload
    ) async throws -> OpenListListResponse {
        try await listProviderDirectory(
            baseURL: baseURL,
            token: token,
            serverID: serverID,
            endpoint: "/api/openlist/list",
            payload: payload
        )
    }

    func listProviderDirectory(
        baseURL: String,
        token: String,
        serverID: UUID,
        endpoint: String,
        payload: OpenListListPayload
    ) async throws -> OpenListListResponse {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPath = trimmed.isEmpty ? "/api/openlist/list" : (trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)")
        return try await request(
            baseURL: baseURL,
            path: resolvedPath,
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 30
        )
    }

    func mapExternalEpisodes(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: MapEpisodesPayload
    ) async throws -> MapEpisodesResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/external/map-episodes",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 30
        )
    }

    func probeDirectUrls(
        baseURL: String,
        token: String,
        serverID: UUID,
        endpoint: String = "/api/external/probe-urls",
        payload: ProbeURLsPayload
    ) async throws -> ProbeURLsResponse {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPath = trimmed.isEmpty ? "/api/external/probe-urls" : (trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)")
        return try await request(
            baseURL: baseURL,
            path: resolvedPath,
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 45
        )
    }

    func installExternalSubtitles(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: InstallExternalSubtitlesPayload
    ) async throws -> InstallExternalSubtitlesResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/external/subtitles",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 60
        )
    }

    // MARK: - Path Segment Helper

    private static func encodePathSegment(_ raw: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?&=#%")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }
}
