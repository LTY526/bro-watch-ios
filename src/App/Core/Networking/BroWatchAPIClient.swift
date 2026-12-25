import Foundation

enum ServerProbeFailure: Equatable, LocalizedError, Sendable {
    case invalidURL(String)
    case proxyAuthOrHTML
    case legacyServerMissingInfo
    case notBroWatch
    case unsupportedAPIVersion(found: Int, expected: Int)
    case localNetworkDenied
    case tlsUntrusted
    case network(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let message):
            message
        case .proxyAuthOrHTML:
            "Server requires proxy authentication or returned an unexpected HTML page."
        case .legacyServerMissingInfo:
            "Server requires a newer bro-watch version with mobile API support."
        case .notBroWatch:
            "This URL does not appear to be a bro-watch server."
        case .unsupportedAPIVersion(let found, let expected):
            "Server API version \(found) is not supported by this app (expected version \(expected))."
        case .localNetworkDenied:
            "Could not reach the server on your local network. Check that the server is running and that Local Network access is enabled for bro-watch in iOS Settings."
        case .tlsUntrusted:
            "The server's TLS certificate is not trusted. If you use a private CA, install and trust its root profile in iOS Settings."
        case .network(let message):
            message
        }
    }
}

enum APIError: Error, Equatable, LocalizedError, Sendable {
    case invalidURL(String)
    case http(
        statusCode: Int,
        message: String,
        code: String?,
        retryAfterSeconds: Int?,
        details: APIErrorDetails? = nil
    )
    case decoding(String)
    case transport(URLError.Code, message: String, isLocalNetworkLikely: Bool, isTLSError: Bool)
    case serverIncompatible(ServerProbeFailure)

    static let sessionExpiredServerMessage = "Authentication required"

    var isGenuineSessionExpired: Bool {
        if case .http(let statusCode, let message, _, _, _) = self {
            return statusCode == 401 && message == Self.sessionExpiredServerMessage
        }
        return false
    }

    var isTransientOfflineOrServerError: Bool {
        switch self {
        case .transport:
            return true
        case .http(let statusCode, _, _, _, _):
            return statusCode >= 500
        case .invalidURL, .decoding, .serverIncompatible:
            return false
        }
    }

    var retryAfterSeconds: Int? {
        if case .http(_, _, _, let seconds, _) = self {
            return seconds
        }
        return nil
    }

    var httpStatusCode: Int? {
        if case .http(let statusCode, _, _, _, _) = self {
            return statusCode
        }
        return nil
    }

    var errorDescription: String? {
        switch self {
        case .invalidURL(let message):
            return message
        case .http(let statusCode, let message, _, let retryAfter, _):
            if statusCode == 429, let retryAfter, retryAfter > 0 {
                let unit = retryAfter == 1 ? "second" : "seconds"
                return "\(message) Try again in \(retryAfter) \(unit)."
            }
            return message
        case .decoding(let detail):
            return "Unexpected response from server (\(detail))."
        case .transport(_, let message, let isLocalNetworkLikely, let isTLSError):
            if isTLSError {
                return ServerProbeFailure.tlsUntrusted.localizedDescription
            }
            if isLocalNetworkLikely {
                return ServerProbeFailure.localNetworkDenied.localizedDescription
            }
            return message
        case .serverIncompatible(let failure):
            return failure.localizedDescription
        }
    }
}

struct ServerProbeResult: Equatable, Sendable {
    let resolvedBaseURL: String
    let info: ServerInfoResponse
    let needsSetup: Bool
}

enum RetryAfterParser: Sendable {
    private static let dateFormats = [
        "EEE, dd MMM yyyy HH:mm:ss zzz",
        "EEEE, dd-MMM-yy HH:mm:ss zzz",
        "EEE MMM d HH:mm:ss yyyy",
    ]

    static func parse(_ headerValue: String?, now: Date = Date()) -> Int? {
        guard let raw = headerValue?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let seconds = Int(raw), seconds >= 0 {
            return seconds
        }
        for format in dateFormats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format
            if let date = formatter.date(from: raw) {
                let delta = date.timeIntervalSince(now)
                return delta > 0 ? max(1, Int(ceil(delta))) : 0
            }
        }
        return nil
    }
}

actor BroWatchAPIClient {
    typealias SessionExpiredHandler = @Sendable (UUID) async -> Void

    static let standardTimeout: TimeInterval = 15
    static let probeTimeout: TimeInterval = 8
    static let supportedAPIVersion: Int = 1

    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder
    private var onSessionExpired: SessionExpiredHandler?

    static func makeSessionConfiguration(protocolClasses: [AnyClass]? = nil) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = standardTimeout
        config.timeoutIntervalForResource = standardTimeout * 2
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        return config
    }

    init(protocolClasses: [AnyClass]? = nil) {
        let config = Self.makeSessionConfiguration(protocolClasses: protocolClasses)
        self.session = URLSession(configuration: config)
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()
    }

    func setSessionExpiredHandler(_ handler: SessionExpiredHandler?) {
        self.onSessionExpired = handler
    }

    // MARK: - High-level Server Connect & Auth Endpoints

    func probeServer(rawInput: String) async throws -> ServerProbeResult {
        let normalizedBaseURL: String
        do {
            normalizedBaseURL = try URLNormalizer.normalize(rawInput)
        } catch let error as URLNormalizationError {
            throw APIError.serverIncompatible(.invalidURL(error.localizedDescription))
        }

        let (infoData, infoResponse) = try await executeProbeRaw(
            baseURL: normalizedBaseURL,
            path: "/api/info"
        )

        if infoResponse.statusCode == 401 || infoResponse.statusCode == 403 {
            throw APIError.serverIncompatible(.proxyAuthOrHTML)
        }
        if Self.looksLikeHTML(response: infoResponse, data: infoData) {
            throw APIError.serverIncompatible(.proxyAuthOrHTML)
        }

        let resolvedBaseURL: String
        if let responseURL = infoResponse.url,
           let origin = try? URLNormalizer.resolvedOrigin(from: responseURL) {
            resolvedBaseURL = origin
        } else {
            resolvedBaseURL = normalizedBaseURL
        }

        if infoResponse.statusCode == 404 {
            let isLegacyBroWatch = await checkLegacyHealth(baseURL: resolvedBaseURL)
            throw APIError.serverIncompatible(isLegacyBroWatch ? .legacyServerMissingInfo : .notBroWatch)
        }

        guard (200...299).contains(infoResponse.statusCode) else {
            let message = Self.decodeErrorMessage(from: infoData)
                ?? "Server responded with HTTP \(infoResponse.statusCode)."
            throw APIError.serverIncompatible(.network(message))
        }

        let info: ServerInfoResponse
        do {
            info = try decoder.decode(ServerInfoResponse.self, from: infoData)
        } catch {
            throw APIError.serverIncompatible(.notBroWatch)
        }

        guard info.app == "bro-watch" else {
            throw APIError.serverIncompatible(.notBroWatch)
        }
        guard info.apiVersion == Self.supportedAPIVersion else {
            throw APIError.serverIncompatible(
                .unsupportedAPIVersion(found: info.apiVersion, expected: Self.supportedAPIVersion)
            )
        }

        let status = try await fetchAuthStatus(baseURL: resolvedBaseURL)
        return ServerProbeResult(
            resolvedBaseURL: resolvedBaseURL,
            info: info,
            needsSetup: status.needsSetup
        )
    }

    func fetchAuthStatus(baseURL: String) async throws -> AuthStatusResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/auth/status",
            method: "GET",
            requiresAuth: false,
            timeout: Self.probeTimeout
        )
    }

    func setup(baseURL: String, username: String, password: String) async throws -> MobileAuthResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/auth/setup",
            method: "POST",
            body: MobileAuthRequest(username: username, password: password),
            requiresAuth: false
        )
    }

    func login(baseURL: String, username: String, password: String) async throws -> MobileAuthResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/auth/login",
            method: "POST",
            body: MobileAuthRequest(username: username, password: password),
            requiresAuth: false
        )
    }

    func fetchMeSession(
        baseURL: String,
        token: String,
        serverID: UUID,
        notifySessionExpired: Bool = true
    ) async throws -> AuthUserResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/auth/me",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true,
            notifySessionExpired: notifySessionExpired
        )
    }

    func fetchMe(
        baseURL: String,
        token: String,
        serverID: UUID,
        notifySessionExpired: Bool = true
    ) async throws -> AuthUser {
        let response = try await fetchMeSession(
            baseURL: baseURL,
            token: token,
            serverID: serverID,
            notifySessionExpired: notifySessionExpired
        )
        return response.user
    }

    func logout(baseURL: String, token: String, serverID: UUID) async throws -> OkResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/auth/logout",
            method: "POST",
            token: token,
            serverID: serverID,
            requiresAuth: false
        )
    }

    // MARK: - Notifications, Credits & Notification Targets Endpoints

    func fetchNotifications(
        baseURL: String,
        token: String,
        serverID: UUID,
        page: Int = 1,
        pageSize: Int = NotificationUtils.defaultInboxPageSize,
        unreadOnly: Bool = false
    ) async throws -> NotificationsListResponse {
        var queryItems = [
            URLQueryItem(name: "page", value: String(max(1, page))),
            URLQueryItem(name: "pageSize", value: String(max(1, pageSize))),
        ]
        if unreadOnly {
            queryItems.append(URLQueryItem(name: "unreadOnly", value: "true"))
        }
        return try await request(
            baseURL: baseURL,
            path: "/api/notifications",
            method: "GET",
            queryItems: queryItems,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func markNotificationRead(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> MarkNotificationReadResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/notifications/\(id)/read",
            method: "POST",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func markAllNotificationsRead(
        baseURL: String,
        token: String,
        serverID: UUID
    ) async throws -> MarkAllNotificationsReadResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/notifications/read-all",
            method: "POST",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func fetchMyCredits(
        baseURL: String,
        token: String,
        serverID: UUID,
        page: Int = 1,
        pageSize: Int = CreditUtils.defaultLedgerPageSize
    ) async throws -> MyCreditsResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/credits/me",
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

    func fetchNotificationTargets(
        baseURL: String,
        token: String,
        serverID: UUID,
        channel: String? = "email"
    ) async throws -> NotificationTargetsListResponse {
        var queryItems: [URLQueryItem] = []
        if let channel, !channel.isEmpty {
            queryItems.append(URLQueryItem(name: "channel", value: channel))
        }
        return try await request(
            baseURL: baseURL,
            path: "/api/me/notification-targets",
            method: "GET",
            queryItems: queryItems,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func createNotificationTarget(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: CreateNotificationTargetPayload
    ) async throws -> NotificationTargetResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/me/notification-targets",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func updateNotificationTarget(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int,
        payload: UpdateNotificationTargetPayload
    ) async throws -> NotificationTargetResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/me/notification-targets/\(id)",
            method: "PATCH",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func deleteNotificationTarget(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> DeleteNotificationTargetResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/me/notification-targets/\(id)",
            method: "DELETE",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    // MARK: - Per-Admin Source Picker Preferences

    func fetchSourcePickerPreferences(
        baseURL: String,
        token: String,
        serverID: UUID
    ) async throws -> SourcePickerPreferencesResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/me/source-picker-preferences",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func updateSourcePickerPreferences(
        baseURL: String,
        token: String,
        serverID: UUID,
        payload: UpdateSourcePickerPreferencesPayload
    ) async throws -> SourcePickerPreferencesResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/me/source-picker-preferences",
            method: "PUT",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    // MARK: - Generic JSON Request Primitive

    func request<Response: Decodable>(
        baseURL: String,
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        body: (any Encodable & Sendable)? = nil,
        token: String? = nil,
        serverID: UUID? = nil,
        requiresAuth: Bool = true,
        notifySessionExpired: Bool = true,
        idempotencyKey: String? = nil,
        timeout: TimeInterval = standardTimeout,
        isPathPercentEncoded: Bool = false
    ) async throws -> Response {
        let urlRequest = try buildRequest(
            baseURL: baseURL,
            path: path,
            method: method,
            queryItems: queryItems,
            body: body,
            token: token,
            idempotencyKey: idempotencyKey,
            timeout: timeout,
            isPathPercentEncoded: isPathPercentEncoded
        )

        let (data, httpResponse) = try await performDataTask(urlRequest)

        guard (200...299).contains(httpResponse.statusCode) else {
            let retryAfter = RetryAfterParser.parse(httpResponse.value(forHTTPHeaderField: "Retry-After"))
            let envelope = try? decoder.decode(APIErrorEnvelope.self, from: data)
            let message = Self.resolveErrorMessage(
                envelope: envelope,
                data: data,
                response: httpResponse
            )

            if requiresAuth,
               notifySessionExpired,
               httpResponse.statusCode == 401,
               envelope?.error == APIError.sessionExpiredServerMessage,
               let serverID,
               let onSessionExpired {
                await onSessionExpired(serverID)
            }

            throw APIError.http(
                statusCode: httpResponse.statusCode,
                message: message,
                code: envelope?.resolvedCode,
                retryAfterSeconds: retryAfter,
                details: envelope?.details
            )
        }

        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw APIError.decoding(error.localizedDescription)
        }
    }

    // MARK: - Helpers

    private func executeProbeRaw(baseURL: String, path: String) async throws -> (Data, HTTPURLResponse) {
        let urlRequest = try buildRequest(
            baseURL: baseURL,
            path: path,
            method: "GET",
            queryItems: [],
            body: nil,
            token: nil,
            idempotencyKey: nil,
            timeout: Self.probeTimeout
        )

        do {
            return try await performDataTask(urlRequest)
        } catch let error as APIError {
            if case .transport(_, let message, let isLocalNetworkLikely, let isTLSError) = error {
                if isTLSError {
                    throw APIError.serverIncompatible(.tlsUntrusted)
                }
                if isLocalNetworkLikely {
                    throw APIError.serverIncompatible(.localNetworkDenied)
                }
                throw APIError.serverIncompatible(.network(message))
            }
            throw error
        }
    }

    private func checkLegacyHealth(baseURL: String) async -> Bool {
        guard let urlRequest = try? buildRequest(
            baseURL: baseURL,
            path: "/api/health",
            method: "GET",
            queryItems: [],
            body: nil,
            token: nil,
            idempotencyKey: nil,
            timeout: Self.probeTimeout
        ) else {
            return false
        }
        guard let (data, response) = try? await performDataTask(urlRequest),
              response.statusCode == 200,
              let ok = try? decoder.decode(OkResponse.self, from: data) else {
            return false
        }
        return ok.ok
    }

    private func buildRequest(
        baseURL: String,
        path: String,
        method: String,
        queryItems: [URLQueryItem],
        body: (any Encodable & Sendable)?,
        token: String?,
        idempotencyKey: String?,
        timeout: TimeInterval,
        isPathPercentEncoded: Bool = false
    ) throws -> URLRequest {
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        guard var components = URLComponents(string: baseURL) else {
            throw APIError.invalidURL(URLNormalizationError.invalidURL.localizedDescription)
        }
        if isPathPercentEncoded {
            components.percentEncodedPath = normalizedPath
        } else {
            components.path = normalizedPath
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw APIError.invalidURL(URLNormalizationError.invalidURL.localizedDescription)
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let idempotencyKey, !idempotencyKey.isEmpty {
            request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try encoder.encode(AnyEncodable(body))
        }
        return request
    }

    private func performDataTask(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let host = request.url?.host ?? ""
        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError.decoding("Non-HTTP response")
            }
            return (data, httpResponse)
        } catch let error as APIError {
            throw error
        } catch {
            throw Self.classifyTransportError(error, host: host)
        }
    }

    private static func classifyTransportError(_ error: Error, host: String) -> APIError {
        let nsError = error as NSError
        let urlError = error as? URLError
        let urlCode = urlError?.code ?? URLError.Code(rawValue: nsError.code)
        let isLocalHost = URLNormalizer.isLocalNetworkHost(host)

        let tlsCodes: Set<URLError.Code> = [
            .serverCertificateUntrusted,
            .serverCertificateHasBadDate,
            .serverCertificateHasUnknownRoot,
            .serverCertificateNotYetValid,
            .secureConnectionFailed,
            .clientCertificateRejected,
            .clientCertificateRequired,
        ]
        if let urlError, tlsCodes.contains(urlError.code) {
            return .transport(urlError.code, message: urlError.localizedDescription, isLocalNetworkLikely: false, isTLSError: true)
        }

        let isPOSIXLocalUnreachable = containsPOSIXError(nsError, codes: [.EHOSTUNREACH, .EPERM, .ENETUNREACH])
        let isLocalNetworkError = isLocalHost && (
            isPOSIXLocalUnreachable
            || urlError?.code == .notConnectedToInternet
            || urlError?.code == .cannotConnectToHost
        )

        let message = urlError?.localizedDescription ?? nsError.localizedDescription
        return .transport(
            urlError?.code ?? urlCode,
            message: message,
            isLocalNetworkLikely: isLocalNetworkError,
            isTLSError: false
        )
    }

    private static func containsPOSIXError(_ error: NSError, codes: Set<POSIXErrorCode>) -> Bool {
        if error.domain == NSPOSIXErrorDomain,
           let posix = POSIXErrorCode(rawValue: Int32(error.code)),
           codes.contains(posix) {
            return true
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return containsPOSIXError(underlying, codes: codes)
        }
        return false
    }

    private static func looksLikeHTML(response: HTTPURLResponse, data: Data) -> Bool {
        if let contentType = response.value(forHTTPHeaderField: "Content-Type")?.lowercased(),
           contentType.contains("text/html") || contentType.contains("application/xhtml") {
            return true
        }
        if let prefix = String(data: data.prefix(64), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
           prefix.hasPrefix("<!doctype html") || prefix.hasPrefix("<html") {
            return true
        }
        return false
    }

    private static func resolveErrorMessage(
        envelope: APIErrorEnvelope?,
        data: Data,
        response: HTTPURLResponse
    ) -> String {
        if let resolved = envelope?.resolvedMessage {
            return resolved
        }
        if !looksLikeHTML(response: response, data: data),
           let rawText = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !rawText.isEmpty,
           !rawText.hasPrefix("{"),
           !rawText.hasPrefix("[") {
            return rawText
        }
        return HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
    }

    private static func decodeErrorMessage(from data: Data) -> String? {
        if let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data),
           let resolved = envelope.resolvedMessage {
            return resolved
        }
        if let rawText = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !rawText.isEmpty,
           !rawText.hasPrefix("{"),
           !rawText.hasPrefix("["),
           !rawText.lowercased().hasPrefix("<!doctype html"),
           !rawText.lowercased().hasPrefix("<html") {
            return rawText
        }
        return nil
    }
}

private struct AnyEncodable: Encodable {
    private let encodeClosure: (Encoder) throws -> Void

    init(_ wrapped: any Encodable) {
        self.encodeClosure = { encoder in
            try wrapped.encode(to: encoder)
        }
    }

    func encode(to encoder: Encoder) throws {
        try encodeClosure(encoder)
    }
}
