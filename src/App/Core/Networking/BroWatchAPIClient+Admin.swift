import Foundation

extension BroWatchAPIClient {
    // MARK: - Users & Per-User Credits

    func fetchUsers(
        baseURL: String,
        token: String,
        serverID: UUID
    ) async throws -> UsersListResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/users",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func createUser(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: CreateUserPayload
    ) async throws -> UserResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/users",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func updateUser(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int,
        payload: UpdateUserPayload
    ) async throws -> UserResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/users/\(id)",
            method: "PATCH",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func deleteUser(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> OkResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/users/\(id)",
            method: "DELETE",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func fetchUserCredits(
        baseURL: String,
        token: String,
        serverID: UUID,
        userId: Int,
        page: Int = 1,
        pageSize: Int = CreditUtils.defaultLedgerPageSize
    ) async throws -> UserCreditsResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/users/\(userId)/credits",
            method: "GET",
            queryItems: [
                URLQueryItem(name: "page", value: String(max(1, page))),
                URLQueryItem(name: "pageSize", value: String(max(1, pageSize))),
            ],
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func adjustUserCredits(
        baseURL: String,
        token: String,
        serverID: UUID,
        userId: Int,
        payload: AdjustUserCreditsPayload
    ) async throws -> AdjustUserCreditsResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/users/\(userId)/credits/adjust",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func updateUserCredits(
        baseURL: String,
        token: String,
        serverID: UUID,
        userId: Int,
        payload: UpdateUserCreditsPayload
    ) async throws -> UpdateUserCreditsResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/users/\(userId)/credits",
            method: "PATCH",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    // MARK: - Fulfillment Providers (Dynamic Registry)

    func fetchProviders(
        baseURL: String,
        token: String,
        serverID: UUID
    ) async throws -> ProvidersListResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/providers",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func updateProvider(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: String,
        payload: UpdateProviderPayload
    ) async throws -> ProviderResponse {
        let encodedID = Self.encodeProviderPathSegment(id)
        return try await request(
            baseURL: baseURL,
            path: "/api/providers/\(encodedID)",
            method: "PUT",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            isPathPercentEncoded: true
        )
    }

    func testProvider(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: String,
        config: [String: ProviderConfigValue]? = nil,
        clearSecrets: [String]? = nil
    ) async throws -> ProviderTestResultDTO {
        let encodedID = Self.encodeProviderPathSegment(id)
        let payload = TestProviderPayload(config: config, clearSecrets: clearSecrets)
        return try await request(
            baseURL: baseURL,
            path: "/api/providers/\(encodedID)/test",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 30,
            isPathPercentEncoded: true
        )
    }

    // MARK: - Settings & Connection Tests

    func fetchSettings(
        baseURL: String,
        token: String,
        serverID: UUID
    ) async throws -> SettingsResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/settings",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func updateSettings(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: UpdateSettingsPayload
    ) async throws -> SettingsResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/settings",
            method: "PUT",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func testAIOStreamsManifest(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: TestManifestPayload
    ) async throws -> ManifestTestResult {
        do {
            return try await request(
                baseURL: baseURL,
                path: "/api/settings/test-aiostreams",
                method: "POST",
                body: payload,
                token: token,
                serverID: serverID,
                requiresAuth: true,
                timeout: 30
            )
        } catch let error as APIError {
            // /api/settings/test-aiostreams returns HTTP 400 or 502 with { ok: false, error } on failure.
            // Preserve genuine 401 session expiry; map other HTTP failures to ManifestTestResult.
            if error.isGenuineSessionExpired {
                throw error
            }
            if case .http(_, let message, _, _, _) = error {
                return ManifestTestResult(
                    ok: false,
                    addonName: nil,
                    version: nil,
                    hostHint: nil,
                    resources: nil,
                    error: message
                )
            }
            throw error
        }
    }

    func testJellyfin(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: TestJellyfinPayload
    ) async throws -> JellyfinTestResult {
        try await request(
            baseURL: baseURL,
            path: "/api/settings/test-jellyfin",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 20
        )
    }

    func testEmail(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: TestEmailPayload
    ) async throws -> EmailTestResult {
        try await request(
            baseURL: baseURL,
            path: "/api/settings/test-email",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 30
        )
    }

    func testOpenSubtitles(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: TestOpenSubtitlesPayload = TestOpenSubtitlesPayload()
    ) async throws -> OpenSubtitlesTestResult {
        try await request(
            baseURL: baseURL,
            path: "/api/settings/test-opensubtitles",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 25
        )
    }

    func testOpenList(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: TestOpenListPayload = TestOpenListPayload()
    ) async throws -> OpenListTestResult {
        try await request(
            baseURL: baseURL,
            path: "/api/settings/test-openlist",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 20
        )
    }

    func fetchJellyfinLibraries(
        baseURL: String,
        token: String,
        serverID: UUID,
        candidate: TestJellyfinPayload? = nil
    ) async throws -> JellyfinLibrariesResponse {
        if let candidate, !candidate.isEmpty {
            return try await request(
                baseURL: baseURL,
                path: "/api/jellyfin/libraries",
                method: "POST",
                body: candidate,
                token: token,
                serverID: serverID,
                requiresAuth: true,
                timeout: 20
            )
        }
        return try await request(
            baseURL: baseURL,
            path: "/api/jellyfin/libraries",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 20
        )
    }

    func refreshJellyfinLibrary(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: TestJellyfinPayload = TestJellyfinPayload(jellyfinUrl: nil, jellyfinApiKey: nil)
    ) async throws -> JellyfinRefreshResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/jellyfin/refresh",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            timeout: 20
        )
    }

    // MARK: - Outbox Jobs

    func fetchOutboxJobs(
        baseURL: String,
        token: String,
        serverID: UUID,
        statusQuery: String? = nil
    ) async throws -> OutboxListResponse {
        var queryItems: [URLQueryItem] = []
        if let statusQuery, !statusQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: statusQuery))
        }
        return try await request(
            baseURL: baseURL,
            path: "/api/outbox",
            method: "GET",
            queryItems: queryItems,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func retryOutboxJob(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> OutboxRetryResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/outbox/\(id)/retry",
            method: "POST",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    private static func encodeProviderPathSegment(_ raw: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?&=#%")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }
}
