import Foundation
import XCTest
@testable import BroWatch

final class SSEParserAndClientTests: XCTestCase {
    // MARK: - SSEParser Framing & Chunking

    func testParserIgnoresCommentsAndParsesStandardEvent() {
        var parser = SSEParser()
        let raw = ": connected\n\n: ping\n\nevent: notification.created\nid: 7\ndata: {\"unreadCount\":2}\n\n"
        let events = parser.feed(Data(raw.utf8))

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0], SSEEvent(event: "notification.created", data: #"{"unreadCount":2}"#, id: "7"))
    }

    func testParserJoinsMultilineDataAndDefaultsEventNameToMessage() {
        var parser = SSEParser()
        let raw = "data: line 1\ndata: line 2\ndata:line 3\n\n"
        let events = parser.feed(Data(raw.utf8))

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0], SSEEvent(event: "message", data: "line 1\nline 2\nline 3", id: nil))
    }

    func testParserHandlesArbitrarySingleByteChunksMultibyteUTF8AndCRLF() {
        var parser = SSEParser()
        let payload = "event: request.created\r\ndata: {\"title\":\"Dune 🎬 — Café\"}\r\n\r\n"
        let bytes = Array(payload.utf8)

        var collected: [SSEEvent] = []
        for byte in bytes {
            collected.append(contentsOf: parser.feed(Data([byte])))
        }

        XCTAssertEqual(collected.count, 1)
        XCTAssertEqual(collected[0].event, "request.created")
        XCTAssertEqual(collected[0].data, #"{"title":"Dune 🎬 — Café"}"#)
    }

    func testParserHandlesCRLineEndingsAndMultipleFramesInSingleChunk() {
        var parser = SSEParser()
        let raw = "event: credits.updated\rdata: {\"a\":1}\r\revent: credits.config_updated\rdata: {\"enabled\":true}\r\r"
        let events = parser.feed(Data(raw.utf8))

        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(events[0].event, "credits.updated")
        XCTAssertEqual(events[0].data, #"{"a":1}"#)
        XCTAssertEqual(events[1].event, "credits.config_updated")
        XCTAssertEqual(events[1].data, #"{"enabled":true}"#)
    }

    func testParserDoesNotEmitEmptyFrameWhenOnlyCommentsReceived() {
        var parser = SSEParser()
        let events = parser.feed(Data(": ping\n\n: keepalive\r\n\r\n".utf8))
        XCTAssertTrue(events.isEmpty)
    }

    // MARK: - SSEBackoffPolicy

    func testBackoffPolicyCapsAtFifteenSeconds() {
        XCTAssertEqual(SSEBackoffPolicy.delay(forAttempt: 0), 1.0)
        XCTAssertEqual(SSEBackoffPolicy.delay(forAttempt: 1), 2.0)
        XCTAssertEqual(SSEBackoffPolicy.delay(forAttempt: 2), 4.0)
        XCTAssertEqual(SSEBackoffPolicy.delay(forAttempt: 3), 8.0)
        XCTAssertEqual(SSEBackoffPolicy.delay(forAttempt: 4), 15.0)
        XCTAssertEqual(SSEBackoffPolicy.delay(forAttempt: 10), 15.0)
    }

    // MARK: - SSEClient Configuration & URLProtocol Streaming

    func testSSEClientUsesDedicatedCookieLess65SecondConfiguration() {
        let config = SSEClient.makeSessionConfiguration()
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertEqual(config.httpCookieAcceptPolicy, .never)
        XCTAssertNil(config.urlCache)
        XCTAssertEqual(config.requestCachePolicy, .reloadIgnoringLocalCacheData)
        XCTAssertEqual(config.timeoutIntervalForRequest, 65)
        XCTAssertEqual(config.timeoutIntervalForResource, .greatestFiniteMagnitude)
    }

    func testSSEClientStreamsEventsWithBearerAndAcceptHeaders() async throws {
        SSEStubURLProtocol.reset()
        let capturedRequest = SSELockedValue<URLRequest?>(nil)

        SSEStubURLProtocol.handler = { request in
            capturedRequest.set(request)

            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/event-stream; charset=utf-8"]
            )!
            let chunks = [
                Data(": connected\n\n".utf8),
                Data("event: credits.config_up".utf8),
                Data("dated\ndata: {\"enabled\":true}\n\n: ping\n\n".utf8),
            ]
            return (response, chunks)
        }

        let client = SSEClient(protocolClasses: [SSEStubURLProtocol.self])
        let stream = client.stream(
            baseURL: "https://watch.example.com",
            path: "/api/requests/events",
            token: "mobile-secret-token"
        )

        var messages: [SSEStreamMessage] = []
        for try await message in stream {
            messages.append(message)
        }

        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[0], .connected)
        XCTAssertEqual(
            messages[1],
            .event(SSEEvent(event: "credits.config_updated", data: #"{"enabled":true}"#, id: nil))
        )

        let req = capturedRequest.value
        XCTAssertEqual(req?.value(forHTTPHeaderField: "Authorization"), "Bearer mobile-secret-token")
        XCTAssertEqual(req?.value(forHTTPHeaderField: "Accept"), "text/event-stream")
        XCTAssertEqual(req?.cachePolicy, .reloadIgnoringLocalCacheData)
    }

    func testSSEClientMapsGenuine401ToSessionExpiredAndProxy401ToHttpStatus() async {
        // Genuine bro-watch 401
        SSEStubURLProtocol.reset()
        SSEStubURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, [Data(#"{"error":"Authentication required"}"#.utf8)])
        }

        let client = SSEClient(protocolClasses: [SSEStubURLProtocol.self])
        do {
            for try await _ in client.stream(baseURL: "https://watch.example.com", path: "/api/requests/events", token: "bad") {}
            XCTFail("Expected sessionExpired error")
        } catch let error as SSEError {
            XCTAssertEqual(error, .sessionExpired)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // Reverse-proxy HTML 401 must NOT trigger sessionExpired
        SSEStubURLProtocol.reset()
        SSEStubURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/html"]
            )!
            return (response, [Data("<html>Login required</html>".utf8)])
        }

        do {
            for try await _ in client.stream(baseURL: "https://watch.example.com", path: "/api/requests/events", token: "tok") {}
            XCTFail("Expected httpStatus error")
        } catch let error as SSEError {
            XCTAssertEqual(error, .httpStatus(401, nil))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

private final class SSELockedValue<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T

    init(_ initial: T) {
        self.storage = initial
    }

    var value: T {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func set(_ newValue: T) {
        lock.lock()
        storage = newValue
        lock.unlock()
    }
}

private final class SSEStubURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var _handler: (@Sendable (URLRequest) -> (HTTPURLResponse, [Data]))?

    static var handler: (@Sendable (URLRequest) -> (HTTPURLResponse, [Data]))? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _handler
        }
        set {
            lock.lock()
            _handler = newValue
            lock.unlock()
        }
    }

    static func reset() {
        handler = nil
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        let (response, chunks) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in chunks {
            client?.urlProtocol(self, didLoad: chunk)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
