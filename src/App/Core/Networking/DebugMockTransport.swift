#if DEBUG
import Foundation

final class DebugMockURLProtocol: URLProtocol, @unchecked Sendable {
    private struct MockState {
        var scenario: String = ""
        var unreadNotificationIDs: Set<Int> = [101]
        var targets: [NotificationTargetDTO] = []
        var nextTargetID: Int = 500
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
            nextTargetID: 500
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
