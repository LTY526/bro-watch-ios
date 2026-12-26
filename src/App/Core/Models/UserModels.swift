import Foundation

struct UserEmailDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let email: String
    let label: String?
    let isDefault: Bool
    let receiveAdminAlerts: Bool
    let createdAt: Int64
}

struct UserEmailsSummary: Equatable, Sendable {
    let primaryEmail: String?
    let extraCount: Int
    let totalCount: Int
}

struct UserDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let username: String
    let role: UserRole
    let createdAt: Int64
    let updatedAt: Int64
    let credits: CreditSummaryDTO?
    let emails: [UserEmailDTO]

    init(
        id: Int,
        username: String,
        role: UserRole,
        createdAt: Int64,
        updatedAt: Int64,
        credits: CreditSummaryDTO?,
        emails: [UserEmailDTO] = []
    ) {
        self.id = id
        self.username = username
        self.role = role
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.credits = credits
        self.emails = emails
    }

    private enum CodingKeys: String, CodingKey {
        case id, username, role, createdAt, updatedAt, credits, emails
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        username = try container.decode(String.self, forKey: .username)
        role = try container.decode(UserRole.self, forKey: .role)
        createdAt = try container.decode(Int64.self, forKey: .createdAt)
        updatedAt = try container.decode(Int64.self, forKey: .updatedAt)
        credits = try container.decodeIfPresent(CreditSummaryDTO.self, forKey: .credits)
        emails = try container.decodeIfPresent([UserEmailDTO].self, forKey: .emails) ?? []
    }

    func withCredits(_ credits: CreditSummaryDTO?) -> UserDTO {
        UserDTO(
            id: id,
            username: username,
            role: role,
            createdAt: createdAt,
            updatedAt: updatedAt,
            credits: credits,
            emails: emails
        )
    }
}

struct UsersListResponse: Codable, Equatable, Sendable {
    let users: [UserDTO]
}

struct UserResponse: Codable, Equatable, Sendable {
    let user: UserDTO
}

struct CreateUserPayload: Encodable, Equatable, Sendable {
    let username: String
    let password: String
    let role: UserRole
}

struct UpdateUserPayload: Encodable, Equatable, Sendable {
    let role: UserRole?
    let password: String?

    private enum CodingKeys: String, CodingKey {
        case role, password
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let role {
            try container.encode(role, forKey: .role)
        }
        if let password {
            try container.encode(password, forKey: .password)
        }
    }
}

struct UserCreditsResponse: Codable, Equatable, Sendable {
    let enabled: Bool
    let unlimited: Bool
    let balance: Int?
    let dailyAllowance: Int?
    let dailyAllowanceOverride: Int?
    let defaultDailyCredits: Int
    let serverTimezone: String
    let lastRefillDay: String?
    let nextRefillAt: Int64?
    let user: AuthUser
    let entries: [CreditLedgerEntryDTO]
    let pagination: PaginationMeta

    var summary: CreditSummaryDTO {
        CreditSummaryDTO(
            enabled: enabled,
            unlimited: unlimited,
            balance: balance,
            dailyAllowance: dailyAllowance,
            dailyAllowanceOverride: dailyAllowanceOverride,
            defaultDailyCredits: defaultDailyCredits,
            serverTimezone: serverTimezone,
            lastRefillDay: lastRefillDay,
            nextRefillAt: nextRefillAt
        )
    }
}

struct AdjustUserCreditsPayload: Encodable, Equatable, Sendable {
    let delta: Int
    let note: String?

    private enum CodingKeys: String, CodingKey {
        case delta, note
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(delta, forKey: .delta)
        try container.encode(note, forKey: .note)
    }
}

struct AdjustUserCreditsResponse: Codable, Equatable, Sendable {
    let creditSummary: CreditSummaryDTO
    let entry: CreditLedgerEntryDTO
}

struct UpdateUserCreditsPayload: Encodable, Equatable, Sendable {
    let dailyAllowanceOverride: Int?

    private enum CodingKeys: String, CodingKey {
        case dailyAllowanceOverride
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // Backend strict Zod schema requires the key even when null to clear override.
        try container.encode(dailyAllowanceOverride, forKey: .dailyAllowanceOverride)
    }
}

struct UpdateUserCreditsResponse: Codable, Equatable, Sendable {
    let creditSummary: CreditSummaryDTO
}

enum UserAdminValidationError: Error, Equatable, LocalizedError, Sendable {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): text
        }
    }
}

enum UserAdminUtils: Sendable {
    static let minPasswordLength = 8
    static let maxPasswordLength = 1024
    static let minDailyCredits = 0
    static let maxDailyCredits = 1000
    static let minCreditAdjustDelta = -100_000
    static let maxCreditAdjustDelta = 100_000
    static let maxAdjustNoteLength = 500
    static let adjustPresets: [Int] = [-5, -1, 1, 5, 10]

    static func validateUsername(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: #"^[a-zA-Z0-9._-]{2,64}$"#, options: .regularExpression) != nil else {
            return "Username must be 2–64 characters using letters, numbers, dots, hyphens, or underscores."
        }
        return nil
    }

    static func validatePassword(_ password: String) -> String? {
        if password.count < minPasswordLength {
            return "Password must be at least \(minPasswordLength) characters."
        }
        if password.count > maxPasswordLength {
            return "Password must be at most \(maxPasswordLength) characters."
        }
        return nil
    }

    static func validateCreditAdjustment(
        _ rawDelta: String,
        currentBalance: Int
    ) -> Result<(delta: Int, nextBalance: Int), UserAdminValidationError> {
        let normalized = rawDelta.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.range(of: #"^[+-]?\d+$"#, options: .regularExpression) != nil,
              let delta = Int(normalized) else {
            return .failure(.message("Enter a whole number (use a negative value to deduct)."))
        }
        if delta == 0 {
            return .failure(.message("Adjustment must be a non-zero whole number."))
        }
        if delta < minCreditAdjustDelta || delta > maxCreditAdjustDelta {
            return .failure(.message("Adjustment must be between \(minCreditAdjustDelta) and \(maxCreditAdjustDelta)."))
        }
        let nextBalance = currentBalance + delta
        if nextBalance < 0 {
            return .failure(.message("Deduction exceeds current balance (\(currentBalance)). Balance cannot drop below 0."))
        }
        return .success((delta: delta, nextBalance: nextBalance))
    }

    static func validateDailyAllowanceOverride(
        _ rawOverride: String
    ) -> Result<Int?, UserAdminValidationError> {
        let trimmed = rawOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .success(nil)
        }
        guard trimmed.range(of: #"^\d+$"#, options: .regularExpression) != nil,
              let value = Int(trimmed) else {
            return .failure(.message("Daily allowance override must be blank or a whole number between \(minDailyCredits) and \(maxDailyCredits)."))
        }
        if value < minDailyCredits || value > maxDailyCredits {
            return .failure(.message("Daily allowance override must be between \(minDailyCredits) and \(maxDailyCredits)."))
        }
        return .success(value)
    }

    static func canDeleteUser(
        _ target: UserDTO,
        currentUserID: Int,
        allUsers: [UserDTO]
    ) -> Bool {
        deleteDisabledReason(target, currentUserID: currentUserID, allUsers: allUsers) == nil
    }

    static func deleteDisabledReason(
        _ target: UserDTO,
        currentUserID: Int,
        allUsers: [UserDTO]
    ) -> String? {
        if target.id == currentUserID {
            return "Cannot delete your own account"
        }
        if target.role == .admin {
            let adminCount = allUsers.filter { $0.role == .admin }.count
            if adminCount <= 1 {
                return "Cannot delete the sole remaining admin"
            }
        }
        return nil
    }

    static func summarizeEmails(for user: UserDTO) -> UserEmailsSummary {
        guard let first = user.emails.first else {
            return UserEmailsSummary(primaryEmail: nil, extraCount: 0, totalCount: 0)
        }
        return UserEmailsSummary(
            primaryEmail: first.email,
            extraCount: max(0, user.emails.count - 1),
            totalCount: user.emails.count
        )
    }

    static func formatEmailsForCopy(_ emails: [UserEmailDTO]) -> String {
        emails.map(\.email).joined(separator: ", ")
    }
}
