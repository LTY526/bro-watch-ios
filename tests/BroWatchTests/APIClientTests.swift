import Foundation
import XCTest
@testable import BroWatch

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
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
        let currentHandler = Self.handler
        Self.lock.unlock()

        guard let currentHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try currentHandler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { _value = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); defer { lock.unlock() }; _value = newValue }
    }
}

final class APIClientTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.setHandler(nil)
        super.tearDown()
    }

    private func makeClient() -> BroWatchAPIClient {
        BroWatchAPIClient(protocolClasses: [StubURLProtocol.self])
    }

    func testSessionConfigurationIsCookielessWithExpectedTimeouts() {
        let config = BroWatchAPIClient.makeSessionConfiguration()
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertEqual(config.httpCookieAcceptPolicy, .never)
        XCTAssertEqual(config.timeoutIntervalForRequest, 15)
    }

    func testProbeServerCapturesRedirectedHTTPSOriginAndAuthStatus() async throws {
        let seenURLs = LockedBox<[String]>([])
        StubURLProtocol.setHandler { request in
            let url = request.url!
            seenURLs.value.append(url.absoluteString)
            if url.path == "/api/info" {
                XCTAssertEqual(request.timeoutInterval, 8)
                let redirectedURL = URL(string: "https://watch.example.com/api/info")!
                return StubURLProtocol.jsonResponse(
                    url: redirectedURL,
                    status: 200,
                    body: #"{"app":"bro-watch","version":"0.2.0","apiVersion":1}"#
                )
            }
            if url.path == "/api/auth/status" {
                XCTAssertEqual(url.scheme, "https")
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"needsSetup":true}"#)
            }
            throw URLError(.unsupportedURL)
        }

        let client = makeClient()
        let result = try await client.probeServer(rawInput: "http://watch.example.com/")
        XCTAssertEqual(result.resolvedBaseURL, "https://watch.example.com")
        XCTAssertEqual(result.info, ServerInfoResponse(app: "bro-watch", version: "0.2.0", apiVersion: 1))
        XCTAssertTrue(result.needsSetup)
        XCTAssertEqual(seenURLs.value, [
            "http://watch.example.com/api/info",
            "https://watch.example.com/api/auth/status",
        ])
    }

    func testProbeServerClassifiesProxyHTMLAndAuthErrors() async {
        StubURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/html; charset=utf-8"]
            )!
            return (response, Data("<!DOCTYPE html><html><body>Authelia Login</body></html>".utf8))
        }

        let client = makeClient()
        do {
            _ = try await client.probeServer(rawInput: "https://watch.example.com")
            XCTFail("Expected proxyAuthOrHTML error")
        } catch let error as APIError {
            XCTAssertEqual(error, .serverIncompatible(.proxyAuthOrHTML))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(url: request.url!, status: 401, body: #"{"error":"Proxy auth required"}"#)
        }
        do {
            _ = try await client.probeServer(rawInput: "https://watch.example.com")
            XCTFail("Expected proxyAuthOrHTML on 401")
        } catch let error as APIError {
            XCTAssertEqual(error, .serverIncompatible(.proxyAuthOrHTML))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testProbeServerClassifiesLegacyServerMissingInfo() async {
        StubURLProtocol.setHandler { request in
            let url = request.url!
            if url.path == "/api/info" {
                return StubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
            if url.path == "/api/health" {
                return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"ok":true}"#)
            }
            throw URLError(.badURL)
        }

        let client = makeClient()
        do {
            _ = try await client.probeServer(rawInput: "http://192.168.1.50:8080")
            XCTFail("Expected legacyServerMissingInfo")
        } catch let error as APIError {
            XCTAssertEqual(error, .serverIncompatible(.legacyServerMissingInfo))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testProbeServerClassifiesUnsupportedAPIVersionAndNonBroWatch() async {
        let client = makeClient()

        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(
                url: request.url!,
                status: 200,
                body: #"{"app":"bro-watch","version":"2.0.0","apiVersion":2}"#
            )
        }
        do {
            _ = try await client.probeServer(rawInput: "https://watch.example.com")
            XCTFail("Expected unsupportedAPIVersion")
        } catch let error as APIError {
            XCTAssertEqual(error, .serverIncompatible(.unsupportedAPIVersion(found: 2, expected: 1)))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(
                url: request.url!,
                status: 200,
                body: #"{"app":"other-app","version":"1.0.0","apiVersion":1}"#
            )
        }
        do {
            _ = try await client.probeServer(rawInput: "https://watch.example.com")
            XCTFail("Expected notBroWatch")
        } catch let error as APIError {
            XCTAssertEqual(error, .serverIncompatible(.notBroWatch))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testProbeServerClassifiesLocalNetworkAndTLSErrors() async {
        let client = makeClient()

        StubURLProtocol.setHandler { _ in
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(POSIXErrorCode.EHOSTUNREACH.rawValue),
                userInfo: nil
            )
        }
        do {
            _ = try await client.probeServer(rawInput: "http://192.168.1.50:8080")
            XCTFail("Expected localNetworkDenied")
        } catch let error as APIError {
            XCTAssertEqual(error, .serverIncompatible(.localNetworkDenied))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        StubURLProtocol.setHandler { _ in
            throw URLError(.serverCertificateUntrusted)
        }
        do {
            _ = try await client.probeServer(rawInput: "https://watch.local")
            XCTFail("Expected tlsUntrusted")
        } catch let error as APIError {
            XCTAssertEqual(error, .serverIncompatible(.tlsUntrusted))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testRetryAfterParserHandlesDeltaSecondsAndHTTPDates() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(RetryAfterParser.parse("45", now: now), 45)
        XCTAssertEqual(RetryAfterParser.parse(" 120 ", now: now), 120)
        XCTAssertNil(RetryAfterParser.parse(nil, now: now))
        XCTAssertNil(RetryAfterParser.parse("invalid", now: now))

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let futureDate = formatter.string(from: now.addingTimeInterval(90))
        XCTAssertEqual(RetryAfterParser.parse(futureDate, now: now), 90)
    }

    func testScoped401TriggersOnlyOnAuthenticatedBroWatchSessionExpiry() async throws {
        let expiredServerIDs = LockedBox<[UUID]>([])
        let client = makeClient()
        await client.setSessionExpiredHandler { serverID in
            expiredServerIDs.value.append(serverID)
        }

        // 1. Wrong password on /api/auth/login MUST NOT invoke onSessionExpired
        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(
                url: request.url!,
                status: 401,
                body: #"{"error":"Invalid username or password"}"#
            )
        }
        do {
            _ = try await client.login(baseURL: "https://watch.example.com", username: "alice", password: "wrong")
            XCTFail("Expected 401")
        } catch let error as APIError {
            XCTAssertEqual(error, .http(statusCode: 401, message: "Invalid username or password", code: nil, retryAfterSeconds: nil))
        }
        XCTAssertTrue(expiredServerIDs.value.isEmpty)

        // 2. Proxy HTML 401 on authenticated route MUST NOT invoke onSessionExpired
        let serverID = UUID()
        StubURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/html"]
            )!
            return (response, Data("<html><body>401 Authorization Required</body></html>".utf8))
        }
        do {
            _ = try await client.fetchMe(baseURL: "https://watch.example.com", token: "tok", serverID: serverID)
            XCTFail("Expected 401")
        } catch is APIError {}
        XCTAssertTrue(expiredServerIDs.value.isEmpty)

        // 3. Genuine bro-watch 401 {"error":"Authentication required"} on authenticated route MUST invoke onSessionExpired
        StubURLProtocol.setHandler { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
            return StubURLProtocol.jsonResponse(
                url: request.url!,
                status: 401,
                body: #"{"error":"Authentication required"}"#
            )
        }
        do {
            _ = try await client.fetchMe(baseURL: "https://watch.example.com", token: "tok", serverID: serverID)
            XCTFail("Expected 401")
        } catch let error as APIError {
            XCTAssertTrue(error.isGenuineSessionExpired)
        }
        XCTAssertEqual(expiredServerIDs.value, [serverID])
    }

    func testRateLimitLoginDecodesRetryAfterAndIdempotencyHeaderIsForwarded() async throws {
        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(
                url: request.url!,
                status: 429,
                headers: ["Retry-After": "37"],
                body: #"{"error":"Too many requests. Please try again later."}"#
            )
        }

        let client = makeClient()
        do {
            _ = try await client.login(baseURL: "https://watch.example.com", username: "alice", password: "pw")
            XCTFail("Expected 429")
        } catch let error as APIError {
            XCTAssertEqual(error.retryAfterSeconds, 37)
        }

        let seenIdempotencyKey = LockedBox<String?>(nil)
        StubURLProtocol.setHandler { request in
            seenIdempotencyKey.value = request.value(forHTTPHeaderField: "Idempotency-Key")
            return StubURLProtocol.jsonResponse(url: request.url!, status: 200, body: #"{"ok":true}"#)
        }
        let ok: OkResponse = try await client.request(
            baseURL: "https://watch.example.com",
            path: "/api/test",
            method: "POST",
            token: "abc",
            serverID: UUID(),
            requiresAuth: true,
            idempotencyKey: "idem-123"
        )
        XCTAssertTrue(ok.ok)
        XCTAssertEqual(seenIdempotencyKey.value, "idem-123")
    }

    func testStructuredInsufficientCreditsAndErrorMessageFallbacks() async {
        let client = makeClient()

        // 1. Structured 409 INSUFFICIENT_CREDITS preserves credit metadata
        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(
                url: request.url!,
                status: 409,
                body: #"{"error":"Insufficient request credits","code":"INSUFFICIENT_CREDITS","balance":0,"required":1,"dailyAllowance":5,"nextRefillAt":1798243200000}"#
            )
        }
        do {
            let _: OkResponse = try await client.request(
                baseURL: "https://watch.example.com",
                path: "/api/requests",
                method: "POST",
                token: "tok",
                serverID: UUID(),
                requiresAuth: true
            )
            XCTFail("Expected 409 INSUFFICIENT_CREDITS")
        } catch let error as APIError {
            let parsed = CreditUtils.parseInsufficientCreditsError(error)
            XCTAssertEqual(
                parsed,
                InsufficientCreditsInfo(
                    message: "Insufficient request credits",
                    balance: 0,
                    required: 1,
                    dailyAllowance: 5,
                    nextRefillAt: 1_798_243_200_000
                )
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // 2. JSON {"message": ...} fallback when "error" is absent
        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(
                url: request.url!,
                status: 400,
                body: #"{"message":"Fallback JSON message"}"#
            )
        }
        do {
            let _: OkResponse = try await client.request(
                baseURL: "https://watch.example.com",
                path: "/api/test",
                method: "GET",
                requiresAuth: false
            )
            XCTFail("Expected 400")
        } catch let error as APIError {
            XCTAssertEqual(error.localizedDescription, "Fallback JSON message")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // 3. Plain-text error body fallback
        StubURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 502,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/plain"]
            )!
            return (response, Data("Upstream gateway timeout".utf8))
        }
        do {
            let _: OkResponse = try await client.request(
                baseURL: "https://watch.example.com",
                path: "/api/test",
                method: "GET",
                requiresAuth: false
            )
            XCTFail("Expected 502")
        } catch let error as APIError {
            XCTAssertEqual(error.localizedDescription, "Upstream gateway timeout")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testFetchMeWithNotifySessionExpiredFalseSuppressesCallback() async {
        let expiredServerIDs = LockedBox<[UUID]>([])
        let client = makeClient()
        await client.setSessionExpiredHandler { serverID in
            expiredServerIDs.value.append(serverID)
        }

        StubURLProtocol.setHandler { request in
            StubURLProtocol.jsonResponse(
                url: request.url!,
                status: 401,
                body: #"{"error":"Authentication required"}"#
            )
        }
        do {
            _ = try await client.fetchMe(
                baseURL: "https://watch.example.com",
                token: "tok",
                serverID: UUID(),
                notifySessionExpired: false
            )
            XCTFail("Expected 401")
        } catch let error as APIError {
            XCTAssertTrue(error.isGenuineSessionExpired)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertTrue(expiredServerIDs.value.isEmpty)
    }

    func testPreT01AndT01DecodingDefaultsForEmailEnabledHiddenAndHiddenCount() throws {
        // Pre-T01 server responses omit emailEnabled, hidden, and hiddenCount
        let legacyLogin = try JSONDecoder().decode(
            MobileAuthResponse.self,
            from: Data(#"{"user":{"id":1,"username":"admin","role":"admin"},"token":"tok","expiresAt":1800000000000}"#.utf8)
        )
        XCTAssertTrue(legacyLogin.emailEnabled)

        let legacyMe = try JSONDecoder().decode(
            AuthUserResponse.self,
            from: Data(#"{"user":{"id":1,"username":"admin","role":"admin"}}"#.utf8)
        )
        XCTAssertTrue(legacyMe.emailEnabled)

        let legacyTargets = try JSONDecoder().decode(
            NotificationTargetsListResponse.self,
            from: Data(#"{"targets":[],"maxPerChannel":5}"#.utf8)
        )
        XCTAssertTrue(legacyTargets.emailEnabled)

        let legacyRequests = try JSONDecoder().decode(
            RequestsListResponse.self,
            from: Data("""
            {
              "requests": [{
                "id": 10, "userId": 2, "mediaType": "movie", "imdbId": "tt0133093",
                "title": "The Matrix", "status": "available", "version": 1,
                "counts": {"total": 1, "available": 1, "downloading": 0, "pending": 0, "failed": 0, "declined": 0, "cancelled": 0},
                "progress": 100, "items": [], "createdAt": 1000, "updatedAt": 1000
              }]
            }
            """.utf8)
        )
        XCTAssertEqual(legacyRequests.hiddenCount, 0)
        XCTAssertEqual(legacyRequests.requests.first?.hidden, false)

        // T01 server responses include emailEnabled: false, hidden: true, hiddenCount: 3
        let t01Me = try JSONDecoder().decode(
            AuthUserResponse.self,
            from: Data(#"{"user":{"id":1,"username":"admin","role":"admin"},"emailEnabled":false}"#.utf8)
        )
        XCTAssertFalse(t01Me.emailEnabled)

        let t01Targets = try JSONDecoder().decode(
            NotificationTargetsListResponse.self,
            from: Data(#"{"targets":[],"maxPerChannel":5,"emailEnabled":false}"#.utf8)
        )
        XCTAssertFalse(t01Targets.emailEnabled)

        let t01Requests = try JSONDecoder().decode(
            RequestsListResponse.self,
            from: Data("""
            {
              "requests": [{
                "id": 10, "userId": 2, "mediaType": "movie", "imdbId": "tt0133093",
                "title": "The Matrix", "status": "available", "version": 1,
                "counts": {"total": 1, "available": 1, "downloading": 0, "pending": 0, "failed": 0, "declined": 0, "cancelled": 0},
                "progress": 100, "items": [], "createdAt": 1000, "updatedAt": 1000, "hidden": true
              }],
              "hiddenCount": 3
            }
            """.utf8)
        )
        XCTAssertEqual(t01Requests.hiddenCount, 3)
        XCTAssertEqual(t01Requests.requests.first?.hidden, true)
    }

    func testFetchMeSessionAndSourcePickerPreferencesRoundTrip() async throws {
        let client = makeClient()
        let capturedPutKeys = LockedBox<[String]>([])

        StubURLProtocol.setHandler { request in
            let url = request.url!
            let method = request.httpMethod ?? "GET"
            switch (method, url.path) {
            case ("GET", "/api/auth/me"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":1,"username":"admin","role":"admin"},"emailEnabled":false}"#
                )
            case ("GET", "/api/me/source-picker-preferences"):
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"preferences":{"resolution":"1080p","sortOrder":"size_desc","cachedOnly":false,"isDefault":false,"updatedAt":1700000000000}}"#
                )
            case ("PUT", "/api/me/source-picker-preferences"):
                let body = StubURLProtocol.readBody(from: request)
                if let obj = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] {
                    capturedPutKeys.value = obj.keys.sorted()
                }
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"preferences":{"resolution":"2160p","sortOrder":"size_asc","cachedOnly":true,"isDefault":false,"updatedAt":1700000001000}}"#
                )
            default:
                return StubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
        }

        let serverID = UUID()
        let me = try await client.fetchMeSession(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID
        )
        XCTAssertEqual(me.user.username, "admin")
        XCTAssertFalse(me.emailEnabled)

        let fetched = try await client.fetchSourcePickerPreferences(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID
        )
        XCTAssertEqual(fetched.preferences.resolution, "1080p")
        XCTAssertEqual(fetched.preferences.sortOrder, .sizeDesc)
        XCTAssertFalse(fetched.preferences.cachedOnly)
        XCTAssertFalse(fetched.preferences.isDefault)

        let updated = try await client.updateSourcePickerPreferences(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            payload: UpdateSourcePickerPreferencesPayload(
                resolution: "2160p",
                sortOrder: .sizeAsc,
                cachedOnly: true
            )
        )
        XCTAssertEqual(capturedPutKeys.value, ["cachedOnly", "resolution", "sortOrder"])
        XCTAssertEqual(updated.preferences.resolution, "2160p")
        XCTAssertEqual(updated.preferences.sortOrder, .sizeAsc)
        XCTAssertTrue(updated.preferences.cachedOnly)
    }

    func testMediaRootsResponsePreservesModeAndBrowseFilesystemAllowedOnRoundTrip() throws {
        let v3Data = Data(
            #"{"roots":[{"path":"/media/movies","exists":true,"writable":true}],"mode":"dynamic","browseFilesystemAllowed":true}"#.utf8
        )
        let decoded = try JSONDecoder().decode(MediaRootsResponse.self, from: v3Data)
        XCTAssertEqual(decoded.roots.map(\.path), ["/media/movies"])
        XCTAssertEqual(decoded.mode, "dynamic")
        XCTAssertEqual(decoded.browseFilesystemAllowed, true)
        XCTAssertTrue(decoded.isDynamicMode)
        XCTAssertTrue(decoded.canBrowseFilesystem)

        let encoded = try JSONEncoder().encode(decoded)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(json["mode"] as? String, "dynamic")
        XCTAssertEqual(json["browseFilesystemAllowed"] as? Bool, true)

        let explicitData = Data(
            #"{"roots":[{"path":"/media","exists":true,"writable":true}],"mode":"explicit","browseFilesystemAllowed":false}"#.utf8
        )
        let explicitDecoded = try JSONDecoder().decode(MediaRootsResponse.self, from: explicitData)
        XCTAssertEqual(explicitDecoded.mode, "explicit")
        XCTAssertEqual(explicitDecoded.browseFilesystemAllowed, false)
        XCTAssertFalse(explicitDecoded.isDynamicMode)
        XCTAssertFalse(explicitDecoded.canBrowseFilesystem)

        let v2Data = Data(
            #"{"roots":[{"path":"/media/movies","exists":true,"writable":true}]}"#.utf8
        )
        let v2Decoded = try JSONDecoder().decode(MediaRootsResponse.self, from: v2Data)
        XCTAssertEqual(v2Decoded.roots.map(\.path), ["/media/movies"])
        XCTAssertNil(v2Decoded.mode)
        XCTAssertNil(v2Decoded.browseFilesystemAllowed)
        XCTAssertFalse(v2Decoded.isDynamicMode)
        XCTAssertFalse(v2Decoded.canBrowseFilesystem)
    }

    func testBrowseMediaDirectoryEncodesOptionalScopeQueryParameter() async throws {
        let seenQueryItems = LockedBox<[[String: String]]>([])
        StubURLProtocol.setHandler { request in
            let url = request.url!
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            var dict: [String: String] = [:]
            for item in items {
                dict[item.name] = item.value ?? ""
            }
            seenQueryItems.value.append(dict)
            return StubURLProtocol.jsonResponse(
                url: url,
                status: 200,
                body: #"{"path":"/media/movies","mountRoot":"/","parentPath":"/media","directories":[],"files":[]}"#
            )
        }

        let client = makeClient()
        let serverID = UUID()

        let fsResult = try await client.browseMediaDirectory(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            path: "/",
            scope: "filesystem"
        )
        XCTAssertEqual(fsResult.breadcrumbs, [
            FolderBreadcrumb(label: "/", path: "/"),
            FolderBreadcrumb(label: "media", path: "/media"),
            FolderBreadcrumb(label: "movies", path: "/media/movies"),
        ])

        _ = try await client.browseMediaDirectory(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            path: "/media/movies"
        )

        _ = try await client.browseMediaDirectory(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            path: "/media/movies",
            scope: "   "
        )

        XCTAssertEqual(seenQueryItems.value, [
            ["path": "/", "scope": "filesystem"],
            ["path": "/media/movies"],
            ["path": "/media/movies"],
        ])
    }

    #if DEBUG
    func testDebugMockSupportsDynamicRootsAndFilesystemScopeBrowse() async throws {
        DebugMockURLProtocol.configure(scenario: "admin")
        let client = BroWatchAPIClient(protocolClasses: [DebugMockURLProtocol.self])
        let serverID = UUID()

        let rootsResponse = try await client.fetchMediaRoots(
            baseURL: "https://watch.example.com",
            token: "mock-admin-token",
            serverID: serverID
        )
        let encodedRoots = try JSONEncoder().encode(rootsResponse)
        let rootsJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedRoots) as? [String: Any])
        XCTAssertEqual(rootsJSON["mode"] as? String, "dynamic")
        XCTAssertEqual(rootsJSON["browseFilesystemAllowed"] as? Bool, true)

        let rootBrowse = try await client.browseMediaDirectory(
            baseURL: "https://watch.example.com",
            token: "mock-admin-token",
            serverID: serverID,
            path: "/",
            scope: "filesystem"
        )
        XCTAssertEqual(rootBrowse.path, "/")
        XCTAssertEqual(rootBrowse.mountRoot, "/")
        XCTAssertNil(rootBrowse.parentPath)
        XCTAssertEqual(rootBrowse.breadcrumbs, [FolderBreadcrumb(label: "/", path: "/")])
        XCTAssertTrue(rootBrowse.directories.contains { $0.name == "media" && $0.path == "/media" })

        let mediaBrowse = try await client.browseMediaDirectory(
            baseURL: "https://watch.example.com",
            token: "mock-admin-token",
            serverID: serverID,
            path: "/media",
            scope: "filesystem"
        )
        XCTAssertEqual(mediaBrowse.parentPath, "/")
        XCTAssertTrue(mediaBrowse.directories.contains { $0.path == "/media/movies" })
        XCTAssertTrue(mediaBrowse.directories.contains { $0.path == "/media/tv" })
    }
    #endif

    func testRequestsSortQueryBulkVisibilityAndDownloadPosterUrlEncoding() async throws {
        let seenRequests = LockedBox<[(method: String, path: String, query: [String: String], body: String)]>([])
        StubURLProtocol.setHandler { request in
            let url = request.url!
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let query = Dictionary(
                uniqueKeysWithValues: (components?.queryItems ?? []).compactMap { item in
                    item.value.map { (item.name, $0) }
                }
            )
            let body = StubURLProtocol.readBody(from: request)
            seenRequests.value.append((method: request.httpMethod ?? "GET", path: url.path, query: query, body: body))

            if url.path == "/api/requests" {
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"requests":[],"pagination":{"page":1,"pageSize":20,"total":0,"totalPages":1},"hiddenCount":0}"#
                )
            }
            if url.path == "/api/requests/bulk-hide" {
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"hiddenIds":[12,15],"skippedIds":[19],"hiddenCount":2}"#
                )
            }
            if url.path == "/api/requests/bulk-unhide" {
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"unhiddenIds":[12,15],"hiddenCount":0}"#
                )
            }
            if url.path == "/api/downloads" {
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 201,
                    body: """
                    {
                      "download": {
                        "id": 91,
                        "requestId": 77,
                        "requestItemId": 771,
                        "mediaType": "movie",
                        "imdbId": "tt15239678",
                        "title": "Dune: Part Two",
                        "seasonKey": -1,
                        "episodeKey": -1,
                        "status": "queued",
                        "destinationRoot": "/media/movies",
                        "destinationPath": "/media/movies/Dune.mkv",
                        "stagingDir": "/media/movies/.incomplete/91",
                        "collisionPolicy": "error",
                        "jellyfinNaming": true,
                        "downloadedBytes": 0,
                        "totalBytes": 1000,
                        "speedBytes": 0,
                        "createdAt": 1700000000000,
                        "updatedAt": 1700000000000
                      },
                      "request": {
                        "id": 77,
                        "userId": 1,
                        "username": "admin",
                        "mediaType": "movie",
                        "imdbId": "tt15239678",
                        "title": "Dune: Part Two",
                        "year": "2024",
                        "posterUrl": "https://images.example.com/dune.jpg",
                        "note": null,
                        "status": "downloading",
                        "origin": "direct",
                        "fulfilledAt": null,
                        "fulfillmentMode": "download",
                        "fulfillmentNote": null,
                        "declineReason": null,
                        "version": 1,
                        "counts": {"total":1,"available":0,"downloading":1,"pending":0,"failed":0,"declined":0,"cancelled":0},
                        "progress": 0,
                        "items": [],
                        "createdAt": 1700000000000,
                        "updatedAt": 1700000000000
                      }
                    }
                    """
                )
            }
            return StubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
        }

        let client = makeClient()
        let serverID = UUID()

        _ = try await client.fetchRequests(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            status: "pending",
            visibility: .active,
            sortBy: .title,
            sortDir: .asc,
            page: 1,
            pageSize: 20
        )

        let hideResp = try await client.bulkHideRequests(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            requestIds: [12, 15, 19]
        )
        XCTAssertEqual(hideResp.hiddenIds, [12, 15])
        XCTAssertEqual(hideResp.skippedIds, [19])
        XCTAssertEqual(hideResp.hiddenCount, 2)

        let unhideResp = try await client.bulkUnhideRequests(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            requestIds: [12, 15]
        )
        XCTAssertEqual(unhideResp.unhiddenIds, [12, 15])
        XCTAssertEqual(unhideResp.hiddenCount, 0)

        let dlResp = try await client.enqueueDownload(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            payload: EnqueueDownloadPayload(
                requestId: nil,
                requestItemId: nil,
                mediaType: .movie,
                imdbId: "tt15239678",
                title: "Dune: Part Two",
                year: "2024",
                posterUrl: "https://images.example.com/dune.jpg",
                season: nil,
                episode: nil,
                episodeTitle: nil,
                sourceUrl: "https://cdn.example.com/dune.mkv",
                sourceHeaders: nil,
                sourceFingerprint: nil,
                destinationBaseDir: "/media/movies",
                originalFilename: "Dune.mkv",
                extension: "mkv",
                useJellyfinNaming: true,
                smartNaming: nil,
                collisionPolicy: .error,
                expectedBytes: 1000
            )
        )
        XCTAssertEqual(dlResp.download.id, 91)
        XCTAssertEqual(dlResp.request?.id, 77)
        XCTAssertEqual(dlResp.request?.origin, .direct)
        XCTAssertEqual(dlResp.request?.posterUrl, "https://images.example.com/dune.jpg")

        let calls = seenRequests.value
        XCTAssertEqual(calls.count, 4)
        XCTAssertEqual(calls[0].query["sortBy"], "title")
        XCTAssertEqual(calls[0].query["sortDir"], "asc")
        XCTAssertEqual(calls[1].method, "POST")
        XCTAssertEqual(calls[1].path, "/api/requests/bulk-hide")
        XCTAssertTrue(calls[1].body.contains("[12,15,19]"))
        XCTAssertEqual(calls[2].method, "POST")
        XCTAssertEqual(calls[2].path, "/api/requests/bulk-unhide")
        XCTAssertTrue(calls[2].body.contains("[12,15]"))
        XCTAssertEqual(calls[3].method, "POST")
        XCTAssertEqual(calls[3].path, "/api/downloads")
        let dlBodyJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(calls[3].body.utf8)) as? [String: Any])
        XCTAssertEqual(dlBodyJSON["posterUrl"] as? String, "https://images.example.com/dune.jpg")
    }

    func testRefreshJellyfinLibraryPostsCandidateAndWorksWithDebugMock() async throws {
        let seen = LockedBox<(method: String, path: String, body: String)?>(nil)
        StubURLProtocol.setHandler { request in
            let url = try XCTUnwrap(request.url)
            let body = StubURLProtocol.readBody(from: request)
            seen.value = (request.httpMethod ?? "", url.path, body)
            return StubURLProtocol.jsonResponse(url: url, status: 200, body: #"{"ok":true}"#)
        }

        let client = makeClient()
        let serverID = UUID()
        let response = try await client.refreshJellyfinLibrary(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            payload: TestJellyfinPayload(jellyfinUrl: "http://jellyfin.local:8096", jellyfinApiKey: "jf-secret")
        )
        XCTAssertTrue(response.ok)

        let call = try XCTUnwrap(seen.value)
        XCTAssertEqual(call.method, "POST")
        XCTAssertEqual(call.path, "/api/jellyfin/refresh")
        let bodyJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(call.body.utf8)) as? [String: Any])
        XCTAssertEqual(bodyJSON["jellyfinUrl"] as? String, "http://jellyfin.local:8096")
        XCTAssertEqual(bodyJSON["jellyfinApiKey"] as? String, "jf-secret")

        #if DEBUG
        let mockClient = BroWatchAPIClient(protocolClasses: [DebugMockURLProtocol.self])
        let mockResponse = try await mockClient.refreshJellyfinLibrary(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID
        )
        XCTAssertTrue(mockResponse.ok)
        #endif
    }

    func testOpenListEndpointAndDebugMockRoutes() async throws {
        let seen = LockedBox<(method: String, path: String, body: String)?>(nil)
        StubURLProtocol.setHandler { request in
            let url = try XCTUnwrap(request.url)
            let body = StubURLProtocol.readBody(from: request)
            seen.value = (request.httpMethod ?? "", url.path, body)
            return StubURLProtocol.jsonResponse(
                url: url,
                status: 200,
                body: #"{"ok":true,"drives":[{"name":"baidu","path":"/baidu"},{"name":"quark","path":"/quark"}]}"#
            )
        }

        let client = makeClient()
        let serverID = UUID()
        let testPayload = SettingsPayloadBuilder.buildTestOpenListPayload(
            TestOpenListDraft(
                openlistUrl: "http://192.168.1.50:5244/",
                tokenInput: "ol-secret",
                clearToken: false
            )
        )
        let result = try await client.testOpenList(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            payload: testPayload
        )
        XCTAssertTrue(result.ok)
        XCTAssertEqual(result.drives?.map(\.path), ["/baidu", "/quark"])

        let call = try XCTUnwrap(seen.value)
        XCTAssertEqual(call.method, "POST")
        XCTAssertEqual(call.path, "/api/settings/test-openlist")
        let bodyJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(call.body.utf8)) as? [String: Any])
        XCTAssertEqual(bodyJSON["openlistUrl"] as? String, "http://192.168.1.50:5244")
        XCTAssertEqual(bodyJSON["openlistToken"] as? String, "ol-secret")
        XCTAssertNil(bodyJSON["clearOpenlistToken"])

        #if DEBUG
        DebugMockURLProtocol.configure(scenario: "admin")
        let mockClient = BroWatchAPIClient(protocolClasses: [DebugMockURLProtocol.self])

        let mockTest = try await mockClient.testOpenList(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID
        )
        XCTAssertTrue(mockTest.ok)
        XCTAssertEqual(mockTest.drives?.count, 2)

        let clearedTest = try await mockClient.testOpenList(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID,
            payload: TestOpenListPayload(openlistUrl: .clear)
        )
        XCTAssertFalse(clearedTest.ok)
        XCTAssertNotNil(clearedTest.error)

        let updated = try await mockClient.updateSettings(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID,
            payload: SettingsPayloadBuilder.buildOpenListUpdatePayload(
                OpenListDraft(
                    openlistEnabled: true,
                    openlistUrl: "https://openlist.home.arpa/",
                    tokenInput: "",
                    clearToken: true,
                    openlistDownloadMode: .direct
                )
            )
        )
        XCTAssertTrue(updated.settings.openlistEnabled)
        XCTAssertEqual(updated.settings.openlistUrl, "https://openlist.home.arpa")
        XCTAssertFalse(updated.settings.hasOpenlistToken)
        XCTAssertEqual(updated.settings.openlistDownloadMode, .direct)

        // V02: Uncategorized downloads must never appear in mock /api/subtitles/targets
        let uncatResp = try await mockClient.enqueueDownload(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID,
            payload: EnqueueDownloadPayload(
                requestId: nil,
                requestItemId: nil,
                mediaType: .movie,
                imdbId: "tt9999999",
                title: "Extras Pack",
                year: "2026",
                season: nil,
                episode: nil,
                episodeTitle: nil,
                sourceUrl: nil,
                sourceHeaders: nil,
                sourceFingerprint: nil,
                destinationBaseDir: "/media/movies",
                originalFilename: "README.txt",
                extension: ".txt",
                useJellyfinNaming: true,
                smartNaming: nil,
                collisionPolicy: .error,
                expectedBytes: 128,
                sourceRef: .openlist(path: "/baidu/Extras/README.txt"),
                sourceProvider: .openlist,
                fileRole: .uncategorized
            )
        )
        XCTAssertEqual(uncatResp.download.fileRole, .uncategorized)
        XCTAssertEqual(uncatResp.download.sourceProvider, .openlist)

        let targetsResp = try await mockClient.fetchSubtitleTargets(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID,
            mediaType: .movie,
            imdbId: "tt9999999"
        )
        XCTAssertTrue(targetsResp.targets.isEmpty)
        #endif
    }

    func testProvidersAPIClientAndSourceProviderDownloadFilter() async throws {
        let client = makeClient()
        let serverID = UUID()

        let capturedRequests = LockedBox<[URLRequest]>([])
        StubURLProtocol.setHandler { request in
            capturedRequests.value.append(request)
            let url = request.url!
            let path = url.path
            if request.httpMethod == "GET" && path == "/api/downloads" {
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"downloads":[],"pagination":{"page":1,"pageSize":20,"total":0,"totalPages":0}}"#
                )
            }
            if request.httpMethod == "POST" && path == "/api/providers/pikpak/list" {
                return StubURLProtocol.jsonResponse(
                    url: url,
                    status: 200,
                    body: #"{"path":"/","parentPath":null,"total":1,"entries":[{"name":"Drive","path":"/Drive","isDir":true,"sizeBytes":0,"detectedRole":"directory"}]}"#
                )
            }
            return StubURLProtocol.jsonResponse(url: url, status: 404, body: #"{"error":"Not found"}"#)
        }

        _ = try await client.fetchDownloads(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            status: "completed,failed,cancelled",
            sourceProvider: "openlist",
            page: 1,
            pageSize: 20
        )
        let dlURL = try XCTUnwrap(capturedRequests.value.first?.url)
        let dlQuery = URLComponents(url: dlURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(dlQuery.first(where: { $0.name == "sourceProvider" })?.value, "openlist")

        let browseResp = try await client.listProviderDirectory(
            baseURL: "https://watch.example.com",
            token: "tok",
            serverID: serverID,
            endpoint: "/api/providers/pikpak/list",
            payload: OpenListListPayload(path: "/")
        )
        XCTAssertEqual(capturedRequests.value.last?.url?.path, "/api/providers/pikpak/list")
        XCTAssertEqual(browseResp.entries.first?.name, "Drive")

        #if DEBUG
        DebugMockURLProtocol.configure(scenario: "admin")
        let mockClient = BroWatchAPIClient(protocolClasses: [DebugMockURLProtocol.self])

        let listResp = try await mockClient.fetchProviders(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID
        )
        XCTAssertEqual(listResp.providers.map(\.id), ["aiostreams", "openlist", "direct_url"])
        XCTAssertEqual(listResp.globalLimits?.maxConcurrentDownloads, 3)

        // Update OpenList via PUT /api/providers/openlist and verify bidirectional sync + limits
        let updatedResp = try await mockClient.updateProvider(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID,
            id: "openlist",
            payload: UpdateProviderPayload(
                enabled: true,
                config: ["url": .string("https://openlist.home.arpa/"), "downloadMode": .string("direct")],
                clearSecrets: ["token"],
                downloadLimits: ProviderDownloadLimitsPatch(
                    maxConcurrentDownloads: .value(2),
                    maxSpeedLimit: .value("20M"),
                    perFileSpeedLimit: .value("0"),
                    split: .value(8)
                )
            )
        )
        XCTAssertEqual(updatedResp.provider.config["url"]?.stringValue, "https://openlist.home.arpa")
        XCTAssertEqual(updatedResp.provider.secretFields["token"]?.hasValue, false)
        XCTAssertEqual(updatedResp.provider.downloadLimits.maxConcurrentDownloads, 2)
        XCTAssertEqual(updatedResp.provider.downloadLimits.maxSpeedLimit, "20M")
        XCTAssertEqual(updatedResp.provider.downloadLimits.perFileSpeedLimit, "0")
        XCTAssertEqual(updatedResp.provider.downloadLimits.split, 8)

        let syncedSettings = try await mockClient.fetchSettings(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID
        )
        XCTAssertEqual(syncedSettings.settings.openlistUrl, "https://openlist.home.arpa")
        XCTAssertFalse(syncedSettings.settings.hasOpenlistToken)
        XCTAssertEqual(syncedSettings.settings.openlistDownloadMode, .direct)

        // Test provider endpoints
        let aioTest = try await mockClient.testProvider(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID,
            id: "aiostreams"
        )
        XCTAssertTrue(aioTest.ok)
        XCTAssertFalse((aioTest.details ?? []).isEmpty)

        let openlistTest = try await mockClient.testProvider(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID,
            id: "openlist"
        )
        XCTAssertTrue(openlistTest.ok)
        XCTAssertEqual(openlistTest.items?.count, 2)

        // Dynamic browse endpoint + PROVIDER_DISABLED enforcement when disabled
        let dynamicBrowse = try await mockClient.listProviderDirectory(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID,
            endpoint: "/api/providers/openlist/list",
            payload: OpenListListPayload(path: "/")
        )
        XCTAssertEqual(dynamicBrowse.entries.count, 2)

        _ = try await mockClient.updateProvider(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID,
            id: "openlist",
            payload: UpdateProviderPayload(enabled: false)
        )
        do {
            _ = try await mockClient.listProviderDirectory(
                baseURL: "https://mock.bro-watch.local",
                token: "mock-token",
                serverID: serverID,
                endpoint: "/api/providers/openlist/list",
                payload: OpenListListPayload(path: "/")
            )
            XCTFail("Expected PROVIDER_DISABLED when OpenList is disabled")
        } catch let error as APIError {
            if case .http(let status, _, let code, _, _) = error {
                XCTAssertEqual(status, 400)
                XCTAssertEqual(code, "PROVIDER_DISABLED")
            } else {
                XCTFail("Unexpected APIError: \(error)")
            }
        }

        // Mock GET /api/downloads?sourceProvider= filtering
        let directOnly = try await mockClient.fetchDownloads(
            baseURL: "https://mock.bro-watch.local",
            token: "mock-token",
            serverID: serverID,
            sourceProvider: "direct_url"
        )
        XCTAssertFalse(directOnly.downloads.isEmpty)
        XCTAssertTrue(directOnly.downloads.allSatisfy { $0.sourceProvider == .directUrl })

        // V11: Legacy v0.4.0 fallback (GET /api/providers returns 404)
        DebugMockURLProtocol.configure(scenario: "admin-legacy-v040")
        let legacyServer = ServerProfile(
            id: serverID,
            name: "Legacy",
            baseURL: "https://mock.bro-watch.local"
        )
        let store = await MainActor.run { AdminSettingsStore() }
        await store.load(apiClient: mockClient, server: legacyServer, token: "mock-token")
        let isLegacy = await MainActor.run { store.isLegacyFallbackMode }
        let synthesizedProviders = await MainActor.run { store.providers }
        XCTAssertTrue(isLegacy)
        XCTAssertEqual(synthesizedProviders.map(\.id), ["aiostreams", "openlist", "direct_url"])
        XCTAssertEqual(synthesizedProviders[1].endpoints.browse, "/api/openlist/list")

        var legacyOpenListPatch = UpdateSettingsPayload()
        legacyOpenListPatch.openlistEnabled = false
        let updatedLegacyProvider = try await store.saveLegacyProviderFallback(
            apiClient: mockClient,
            server: legacyServer,
            token: "mock-token",
            id: "openlist",
            settingsPayload: legacyOpenListPatch
        )
        XCTAssertFalse(updatedLegacyProvider.enabled)
        #endif
    }
}
