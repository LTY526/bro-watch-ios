import Foundation

extension BroWatchAPIClient {
    func fetchRequests(
        baseURL: String,
        token: String,
        serverID: UUID,
        status: String? = nil,
        visibility: RequestVisibility? = nil,
        sortBy: RequestSortBy? = nil,
        sortDir: RequestSortDir? = nil,
        page: Int = 1,
        pageSize: Int = RequestUtils.defaultPageSize,
        limit: Int? = nil
    ) async throws -> RequestsListResponse {
        var queryItems: [URLQueryItem] = []
        if let limit {
            queryItems.append(URLQueryItem(name: "limit", value: String(max(1, limit))))
        } else {
            queryItems.append(URLQueryItem(name: "page", value: String(max(1, page))))
            queryItems.append(URLQueryItem(name: "pageSize", value: String(max(1, pageSize))))
        }
        if let status, !status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: status))
        }
        if let visibility {
            queryItems.append(URLQueryItem(name: "visibility", value: visibility.rawValue))
        }
        if let sortBy {
            queryItems.append(URLQueryItem(name: "sortBy", value: sortBy.rawValue))
        }
        if let sortDir {
            queryItems.append(URLQueryItem(name: "sortDir", value: sortDir.rawValue))
        }
        return try await request(
            baseURL: baseURL,
            path: "/api/requests",
            method: "GET",
            queryItems: queryItems,
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func bulkHideRequests(
        baseURL: String,
        token: String,
        serverID: UUID,
        requestIds: [Int]
    ) async throws -> BulkHideResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/requests/bulk-hide",
            method: "POST",
            body: BulkRequestVisibilityPayload(requestIds: requestIds),
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func bulkUnhideRequests(
        baseURL: String,
        token: String,
        serverID: UUID,
        requestIds: [Int]
    ) async throws -> BulkUnhideResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/requests/bulk-unhide",
            method: "POST",
            body: BulkRequestVisibilityPayload(requestIds: requestIds),
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func hideRequest(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> RequestVisibilityResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/requests/\(id)/hide",
            method: "POST",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func unhideRequest(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> RequestVisibilityResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/requests/\(id)/hide",
            method: "DELETE",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func fetchRequest(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> RequestResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/requests/\(id)",
            method: "GET",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func cancelRequest(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int
    ) async throws -> RequestResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/requests/\(id)",
            method: "DELETE",
            token: token,
            serverID: serverID,
            requiresAuth: true
        )
    }

    func fulfillRequestExternal(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int,
        payload: FulfillExternalPayload,
        idempotencyKey: String?
    ) async throws -> RequestResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/requests/\(id)/fulfill-external",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            idempotencyKey: idempotencyKey
        )
    }

    func declineRequest(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int,
        payload: DeclineRequestPayload,
        idempotencyKey: String?
    ) async throws -> RequestResponse {
        try await request(
            baseURL: baseURL,
            path: "/api/requests/\(id)/decline",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            idempotencyKey: idempotencyKey
        )
    }

    func reopenRequest(
        baseURL: String,
        token: String,
        serverID: UUID,
        id: Int,
        payload: ReopenRequestPayload
    ) async throws -> RequestResponse {
        // Server ignores Idempotency-Key on /reopen; explicitly omit it.
        try await request(
            baseURL: baseURL,
            path: "/api/requests/\(id)/reopen",
            method: "POST",
            body: payload,
            token: token,
            serverID: serverID,
            requiresAuth: true,
            idempotencyKey: nil
        )
    }
}
