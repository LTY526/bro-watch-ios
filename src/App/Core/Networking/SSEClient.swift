import Foundation

struct SSEEvent: Equatable, Sendable {
    let event: String
    let data: String
    let id: String?
}

enum SSEStreamMessage: Equatable, Sendable {
    case connected
    case event(SSEEvent)
}

enum SSEError: Error, Equatable, LocalizedError, Sendable {
    case invalidURL
    case sessionExpired
    case httpStatus(Int, String?)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            "Invalid server URL for live updates."
        case .sessionExpired:
            "Your session expired. Please sign in again."
        case .httpStatus(let code, let message):
            message ?? "Live stream returned HTTP \(code)."
        case .transport(let detail):
            detail
        }
    }
}

enum SSEBackoffPolicy: Sendable {
    static let baseDelay: TimeInterval = 1.0
    static let maxDelay: TimeInterval = 15.0

    static func delay(forAttempt attempt: Int) -> TimeInterval {
        let safeAttempt = max(0, attempt)
        let exponential = baseDelay * pow(2.0, Double(min(safeAttempt, 10)))
        return min(maxDelay, exponential)
    }
}

struct SSEParser: Sendable {
    private var lineBuffer: [UInt8] = []
    private var lastByteWasCR: Bool = false

    private var currentEvent: String?
    private var currentId: String?
    private var dataLines: [String] = []
    private var hasDataField: Bool = false

    init() {}

    mutating func feed(_ data: Data) -> [SSEEvent] {
        var emitted: [SSEEvent] = []
        for byte in data {
            if let event = feedByte(byte) {
                emitted.append(event)
            }
        }
        return emitted
    }

    mutating func feedByte(_ byte: UInt8) -> SSEEvent? {
        if lastByteWasCR {
            lastByteWasCR = false
            if byte == 0x0A { // LF following CR -> single CRLF newline
                return nil
            }
        }

        if byte == 0x0D { // CR
            lastByteWasCR = true
            return flushLine()
        }
        if byte == 0x0A { // LF
            return flushLine()
        }

        lineBuffer.append(byte)
        return nil
    }

    private mutating func flushLine() -> SSEEvent? {
        let line = String(decoding: lineBuffer, as: UTF8.self)
        lineBuffer.removeAll(keepingCapacity: true)

        if line.isEmpty {
            return dispatchCurrentFrame()
        }

        // Ignore SSE comment lines such as ": ping" and ": connected"
        if line.first == ":" {
            return nil
        }

        let field: String
        var value: String
        if let colonIndex = line.firstIndex(of: ":") {
            field = String(line[..<colonIndex])
            let afterColon = line.index(after: colonIndex)
            value = String(line[afterColon...])
            if value.first == " " {
                value.removeFirst()
            }
        } else {
            field = line
            value = ""
        }

        switch field {
        case "event":
            currentEvent = value
        case "data":
            dataLines.append(value)
            hasDataField = true
        case "id":
            if !value.contains("\0") {
                currentId = value
            }
        default:
            break
        }

        return nil
    }

    private mutating func dispatchCurrentFrame() -> SSEEvent? {
        defer {
            currentEvent = nil
            currentId = nil
            dataLines.removeAll(keepingCapacity: true)
            hasDataField = false
        }

        guard hasDataField else {
            return nil
        }

        let eventName = (currentEvent?.isEmpty == false) ? currentEvent! : "message"
        let payload = dataLines.joined(separator: "\n")
        return SSEEvent(event: eventName, data: payload, id: currentId)
    }
}

protocol SSEStreaming: Sendable {
    func stream(baseURL: String, path: String, token: String) -> AsyncThrowingStream<SSEStreamMessage, Error>
}

actor SSEClient: SSEStreaming {
    static let requestIdleTimeout: TimeInterval = 65
    static let resourceTimeout: TimeInterval = .greatestFiniteMagnitude
    private static let maxErrorBodyBytes = 16_384

    private let session: URLSession

    static func makeSessionConfiguration(protocolClasses: [AnyClass]? = nil) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = requestIdleTimeout
        config.timeoutIntervalForResource = resourceTimeout
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        return config
    }

    static func makeRequest(baseURL: String, path: String, token: String) throws -> URLRequest {
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        guard var components = URLComponents(string: baseURL) else {
            throw SSEError.invalidURL
        }
        components.path = normalizedPath
        guard let url = components.url else {
            throw SSEError.invalidURL
        }

        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: requestIdleTimeout
        )
        request.httpMethod = "GET"
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    init(protocolClasses: [AnyClass]? = nil) {
        let config = Self.makeSessionConfiguration(protocolClasses: protocolClasses)
        self.session = URLSession(configuration: config)
    }

    nonisolated func stream(
        baseURL: String,
        path: String,
        token: String
    ) -> AsyncThrowingStream<SSEStreamMessage, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                await self.runStream(
                    baseURL: baseURL,
                    path: path,
                    token: token,
                    continuation: continuation
                )
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func runStream(
        baseURL: String,
        path: String,
        token: String,
        continuation: AsyncThrowingStream<SSEStreamMessage, Error>.Continuation
    ) async {
        do {
            let request = try Self.makeRequest(baseURL: baseURL, path: path, token: token)
            let (asyncBytes, response) = try await session.bytes(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                continuation.finish(throwing: SSEError.transport("Non-HTTP response for SSE stream."))
                return
            }

            guard httpResponse.statusCode == 200 else {
                var errorBytes: [UInt8] = []
                errorBytes.reserveCapacity(512)
                for try await byte in asyncBytes {
                    errorBytes.append(byte)
                    if errorBytes.count >= Self.maxErrorBodyBytes {
                        break
                    }
                }
                let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: Data(errorBytes))
                if httpResponse.statusCode == 401,
                   envelope?.error == APIError.sessionExpiredServerMessage {
                    continuation.finish(throwing: SSEError.sessionExpired)
                } else {
                    continuation.finish(throwing: SSEError.httpStatus(httpResponse.statusCode, envelope?.error))
                }
                return
            }

            continuation.yield(.connected)

            var parser = SSEParser()
            for try await byte in asyncBytes {
                try Task.checkCancellation()
                if let event = parser.feedByte(byte) {
                    continuation.yield(.event(event))
                }
            }

            continuation.finish()
        } catch is CancellationError {
            continuation.finish()
        } catch let error as SSEError {
            continuation.finish(throwing: error)
        } catch {
            if Task.isCancelled {
                continuation.finish()
            } else {
                continuation.finish(throwing: SSEError.transport(error.localizedDescription))
            }
        }
    }
}
