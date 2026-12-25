#if DEBUG
import Foundation

final class DebugMockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var scenario: String = ""

    static func configure(scenario: String) {
        lock.lock()
        self.scenario = scenario
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let activeScenario = Self.scenario
        Self.lock.unlock()

        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let (response, data) = Self.respond(for: request, url: url, scenario: activeScenario)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func respond(for request: URLRequest, url: URL, scenario: String) -> (HTTPURLResponse, Data) {
        switch url.path {
        case "/api/info":
            if url.host == "legacy.example.com" {
                return json(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
            return json(
                url: url,
                status: 200,
                body: #"{"app":"bro-watch","version":"0.2.0","apiVersion":1}"#
            )
        case "/api/health":
            return json(url: url, status: 200, body: #"{"ok":true}"#)
        case "/api/auth/status":
            let needsSetup = scenario == "setup"
            return json(url: url, status: 200, body: #"{"needsSetup":\#(needsSetup)}"#)
        case "/api/auth/login":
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
        case "/api/auth/setup":
            return json(
                url: url,
                status: 201,
                body: #"{"user":{"id":1,"username":"admin","role":"admin"},"token":"mock-setup-token","expiresAt":1800000000000}"#
            )
        case "/api/auth/logout":
            return json(url: url, status: 200, body: #"{"ok":true}"#)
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
