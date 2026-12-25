import Foundation

struct CreditSummaryDTO: Codable, Equatable, Sendable {
    let enabled: Bool
    let unlimited: Bool
    let balance: Int?
    let dailyAllowance: Int?
    let dailyAllowanceOverride: Int?
    let defaultDailyCredits: Int
    let serverTimezone: String
    let lastRefillDay: String?
    let nextRefillAt: Int64?

    func withEnabled(_ enabled: Bool) -> CreditSummaryDTO {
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

enum CreditLedgerReason: Equatable, Hashable, Sendable, Codable {
    case initialGrant
    case dailyRefill
    case requestSpend
    case requestRefund
    case adminAdjust
    case unknown(String)

    init(rawValue: String) {
        switch rawValue {
        case "initial_grant": self = .initialGrant
        case "daily_refill": self = .dailyRefill
        case "request_spend": self = .requestSpend
        case "request_refund": self = .requestRefund
        case "admin_adjust": self = .adminAdjust
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .initialGrant: "initial_grant"
        case .dailyRefill: "daily_refill"
        case .requestSpend: "request_spend"
        case .requestRefund: "request_refund"
        case .adminAdjust: "admin_adjust"
        case .unknown(let value): value
        }
    }

    var displayLabel: String {
        switch self {
        case .initialGrant: "Initial grant"
        case .dailyRefill: "Daily refill"
        case .requestSpend: "Request spent"
        case .requestRefund: "Request refund"
        case .adminAdjust: "Admin adjustment"
        case .unknown(let raw):
            raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.init(rawValue: raw)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

struct CreditLedgerEntryDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let userId: Int
    let delta: Int
    let balanceAfter: Int
    let reason: CreditLedgerReason
    let requestId: Int?
    let actorUserId: Int?
    let actorUsername: String?
    let note: String?
    let createdAt: Int64
}

struct MyCreditsResponse: Codable, Equatable, Sendable {
    let enabled: Bool
    let unlimited: Bool
    let balance: Int?
    let dailyAllowance: Int?
    let dailyAllowanceOverride: Int?
    let defaultDailyCredits: Int
    let serverTimezone: String
    let lastRefillDay: String?
    let nextRefillAt: Int64?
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

struct InsufficientCreditsInfo: Equatable, Sendable {
    let message: String
    let balance: Int
    let required: Int
    let dailyAllowance: Int?
    let nextRefillAt: Int64?
}

enum CreditUtils: Sendable {
    static let defaultLedgerPageSize = 20

    static func isBalanceDepleted(_ summary: CreditSummaryDTO) -> Bool {
        !summary.unlimited && (summary.balance ?? 0) == 0
    }

    static func formatBalancePill(_ summary: CreditSummaryDTO) -> String {
        if summary.unlimited {
            return "∞"
        }
        let balance = summary.balance ?? 0
        let daily = summary.dailyAllowance ?? summary.defaultDailyCredits
        return "\(balance) / \(daily)"
    }

    static func formatDelta(_ delta: Int) -> String {
        delta > 0 ? "+\(delta)" : "\(delta)"
    }

    static func parseInsufficientCreditsError(_ error: Error) -> InsufficientCreditsInfo? {
        guard let apiError = error as? APIError,
              case .http(_, let message, let code, _, let details) = apiError,
              code == "INSUFFICIENT_CREDITS" else {
            return nil
        }

        let balance = max(0, details?.balance ?? 0)
        let required = max(1, details?.required ?? 1)
        let dailyAllowance = details?.dailyAllowance.map { max(0, $0) }
        let nextRefillAt = details?.nextRefillAt
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)

        return InsufficientCreditsInfo(
            message: trimmedMessage.isEmpty ? "Insufficient request credits" : trimmedMessage,
            balance: balance,
            required: required,
            dailyAllowance: dailyAllowance,
            nextRefillAt: nextRefillAt
        )
    }

    static func formatInsufficientCreditsDetail(
        _ info: InsufficientCreditsInfo,
        serverTimezone: String?,
        now: Date = Date()
    ) -> String {
        var parts: [String] = []
        if let daily = info.dailyAllowance {
            parts.append("Balance: \(info.balance) / \(daily) (requires \(info.required))")
        } else {
            parts.append("Balance: \(info.balance) (requires \(info.required))")
        }
        if let nextRefillAt = info.nextRefillAt, nextRefillAt > 0 {
            let refill = formatRefillCountdown(
                nextRefillAt: nextRefillAt,
                serverTimezone: serverTimezone,
                now: now
            )
            parts.append("Next refill: \(refill)")
        }
        let baseMessage = info.message.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return "\(baseMessage). \(parts.joined(separator: " · "))."
    }

    static func resolvedCurrentPage(
        existingPage: Int,
        responsePage: Int,
        totalPages: Int,
        replace: Bool
    ) -> Int {
        let clampedTotal = max(1, totalPages)
        let candidate = replace ? responsePage : max(existingPage, responsePage)
        return min(max(1, candidate), clampedTotal)
    }

    static func formatRefillCountdown(
        nextRefillAt: Int64?,
        serverTimezone: String?,
        now: Date = Date(),
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        guard let nextRefillAt, nextRefillAt > 0 else {
            return "Next daily reset"
        }
        let targetDate = Date(timeIntervalSince1970: TimeInterval(nextRefillAt) / 1000.0)
        let remaining = Int(targetDate.timeIntervalSince(now))

        let countdown: String
        if remaining <= 0 {
            countdown = "Refreshing soon"
        } else if remaining < 60 {
            countdown = "In <1m"
        } else {
            let hours = remaining / 3600
            let minutes = (remaining % 3600) / 60
            if hours > 0 {
                countdown = "In \(hours)h \(minutes)m"
            } else {
                countdown = "In \(minutes)m"
            }
        }

        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMM d, j:mm")
        let localDateTime = formatter.string(from: targetDate)

        if let tz = serverTimezone?.trimmingCharacters(in: .whitespacesAndNewlines),
           !tz.isEmpty,
           TimeZone(identifier: tz) != nil {
            return "\(countdown) · \(localDateTime) (\(tz) midnight)"
        }
        return "\(countdown) · \(localDateTime)"
    }

    static func formatLedgerTimestamp(
        epochMs: Int64,
        serverTimezone: String? = nil
    ) -> String {
        guard epochMs > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(epochMs) / 1000.0)
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        if let tz = serverTimezone?.trimmingCharacters(in: .whitespacesAndNewlines),
           let timeZone = TimeZone(identifier: tz) {
            formatter.timeZone = timeZone
        }
        return formatter.string(from: date)
    }

    static func mergeLedgerEntries(
        existing: [CreditLedgerEntryDTO],
        incoming: [CreditLedgerEntryDTO]
    ) -> [CreditLedgerEntryDTO] {
        var byID: [Int: CreditLedgerEntryDTO] = [:]
        for entry in existing {
            byID[entry.id] = entry
        }
        for entry in incoming {
            byID[entry.id] = entry
        }
        return byID.values.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.id > rhs.id
        }
    }
}
