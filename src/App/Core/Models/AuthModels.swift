import Foundation

struct ServerInfoResponse: Codable, Equatable, Sendable {
    let app: String
    let version: String
    let apiVersion: Int
}

enum UserRole: String, Codable, Equatable, Sendable {
    case admin
    case user

    var displayName: String {
        switch self {
        case .admin: "Admin"
        case .user: "User"
        }
    }
}

struct AuthUser: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let username: String
    let role: UserRole
}

struct AuthStatusResponse: Codable, Equatable, Sendable {
    let needsSetup: Bool
}

struct MobileAuthRequest: Codable, Equatable, Sendable {
    let username: String
    let password: String
    let clientType: String

    init(username: String, password: String, clientType: String = "mobile") {
        self.username = username
        self.password = password
        self.clientType = clientType
    }
}

struct MobileAuthResponse: Codable, Equatable, Sendable {
    let user: AuthUser
    let token: String
    let expiresAt: Int64
}

struct AuthUserResponse: Codable, Equatable, Sendable {
    let user: AuthUser
}

struct OkResponse: Codable, Equatable, Sendable {
    let ok: Bool
}

struct PaginationMeta: Codable, Equatable, Sendable {
    let page: Int
    let pageSize: Int
    let total: Int
    let totalPages: Int
}

struct APIErrorEnvelope: Codable, Equatable, Sendable {
    let error: String
    let code: String?
}
