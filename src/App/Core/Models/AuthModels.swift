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
    let emailEnabled: Bool

    init(user: AuthUser, token: String, expiresAt: Int64, emailEnabled: Bool = true) {
        self.user = user
        self.token = token
        self.expiresAt = expiresAt
        self.emailEnabled = emailEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case user, token, expiresAt, emailEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        user = try container.decode(AuthUser.self, forKey: .user)
        token = try container.decode(String.self, forKey: .token)
        expiresAt = try container.decode(Int64.self, forKey: .expiresAt)
        emailEnabled = try container.decodeIfPresent(Bool.self, forKey: .emailEnabled) ?? true
    }
}

struct AuthUserResponse: Codable, Equatable, Sendable {
    let user: AuthUser
    let emailEnabled: Bool

    init(user: AuthUser, emailEnabled: Bool = true) {
        self.user = user
        self.emailEnabled = emailEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case user, emailEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        user = try container.decode(AuthUser.self, forKey: .user)
        emailEnabled = try container.decodeIfPresent(Bool.self, forKey: .emailEnabled) ?? true
    }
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

struct APIErrorDetails: Codable, Equatable, Sendable {
    let balance: Int?
    let required: Int?
    let dailyAllowance: Int?
    let nextRefillAt: Int64?

    var isEmpty: Bool {
        balance == nil && required == nil && dailyAllowance == nil && nextRefillAt == nil
    }
}

struct APIErrorEnvelope: Codable, Equatable, Sendable {
    let error: String?
    let message: String?
    let code: String?
    let balance: Int?
    let required: Int?
    let dailyAllowance: Int?
    let nextRefillAt: Int64?

    var resolvedMessage: String? {
        if let error = error?.trimmingCharacters(in: .whitespacesAndNewlines), !error.isEmpty {
            return error
        }
        if let message = message?.trimmingCharacters(in: .whitespacesAndNewlines), !message.isEmpty {
            return message
        }
        return nil
    }

    var resolvedCode: String? {
        guard let trimmed = code?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    var details: APIErrorDetails? {
        let value = APIErrorDetails(
            balance: balance,
            required: required,
            dailyAllowance: dailyAllowance,
            nextRefillAt: nextRefillAt
        )
        return value.isEmpty ? nil : value
    }
}

enum AuthFormValidator: Sendable {
    static let minUsernameLength = 2
    static let maxUsernameLength = 64
    static let minPasswordLength = 8
    static let maxPasswordLength = 1024

    static func isValidUsername(_ username: String) -> Bool {
        guard (minUsernameLength...maxUsernameLength).contains(username.count) else {
            return false
        }
        return username.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
                || (scalar.value >= 48 && scalar.value <= 57)
                || scalar == "." || scalar == "_" || scalar == "-"
        }
    }

    static func validateSetup(username: String, password: String, confirmPassword: String) -> String? {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "Username is required."
        }
        guard isValidUsername(trimmed) else {
            return "Username must be 2–64 characters using letters, numbers, dots, hyphens, or underscores."
        }
        guard password.count >= minPasswordLength else {
            return "Password must be at least \(minPasswordLength) characters."
        }
        guard password.count <= maxPasswordLength else {
            return "Password must be at most \(maxPasswordLength) characters."
        }
        guard password == confirmPassword else {
            return "Passwords do not match."
        }
        return nil
    }
}
