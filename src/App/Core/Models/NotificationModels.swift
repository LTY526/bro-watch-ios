import Foundation

enum JSONValue: Codable, Equatable, Hashable, Sendable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? container.decode(Int64.self) {
            self = .int(int)
        } else if let double = try? container.decode(Double.self) {
            self = .double(double)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([JSONValue].self) {
            self = .array(array)
        } else if let object = try? container.decode([String: JSONValue].self) {
            self = .object(object)
        } else {
            self = .null
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

enum NotificationCategory: Equatable, Hashable, Sendable, Codable {
    case requestCreated
    case requestResolved
    case downloadFailed
    case unknown(String)

    init(rawValue: String) {
        switch rawValue {
        case "request_created": self = .requestCreated
        case "request_resolved": self = .requestResolved
        case "download_failed": self = .downloadFailed
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .requestCreated: "request_created"
        case .requestResolved: "request_resolved"
        case .downloadFailed: "download_failed"
        case .unknown(let value): value
        }
    }

    var displayLabel: String {
        switch self {
        case .requestCreated: "New Request"
        case .requestResolved: "Request Update"
        case .downloadFailed: "Download Failed"
        case .unknown: "Notification"
        }
    }

    var systemImage: String {
        switch self {
        case .requestCreated: "tray.and.arrow.down.fill"
        case .requestResolved: "checkmark.seal.fill"
        case .downloadFailed: "exclamationmark.triangle.fill"
        case .unknown: "bell.fill"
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

struct NotificationDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let userId: Int
    let category: NotificationCategory
    let requestId: Int?
    let title: String
    let body: String
    let metadata: [String: JSONValue]
    let readAt: Int64?
    let createdAt: Int64

    var isRead: Bool { readAt != nil }

    init(
        id: Int,
        userId: Int,
        category: NotificationCategory,
        requestId: Int?,
        title: String,
        body: String,
        metadata: [String: JSONValue] = [:],
        readAt: Int64?,
        createdAt: Int64
    ) {
        self.id = id
        self.userId = userId
        self.category = category
        self.requestId = requestId
        self.title = title
        self.body = body
        self.metadata = metadata
        self.readAt = readAt
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, userId, category, requestId, title, body, metadata, readAt, createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        userId = try container.decode(Int.self, forKey: .userId)
        category = try container.decode(NotificationCategory.self, forKey: .category)
        requestId = try container.decodeIfPresent(Int.self, forKey: .requestId)
        title = try container.decode(String.self, forKey: .title)
        body = try container.decode(String.self, forKey: .body)
        metadata = (try? container.decodeIfPresent([String: JSONValue].self, forKey: .metadata)) ?? [:]
        readAt = try container.decodeIfPresent(Int64.self, forKey: .readAt)
        createdAt = try container.decode(Int64.self, forKey: .createdAt)
    }

    func markingRead(at readAt: Int64) -> NotificationDTO {
        guard self.readAt == nil else { return self }
        return NotificationDTO(
            id: id,
            userId: userId,
            category: category,
            requestId: requestId,
            title: title,
            body: body,
            metadata: metadata,
            readAt: readAt,
            createdAt: createdAt
        )
    }
}

struct NotificationsListResponse: Codable, Equatable, Sendable {
    let notifications: [NotificationDTO]
    let unreadCount: Int
    let pagination: PaginationMeta
}

struct MarkNotificationReadResponse: Codable, Equatable, Sendable {
    let notification: NotificationDTO
    let unreadCount: Int
}

struct MarkAllNotificationsReadResponse: Codable, Equatable, Sendable {
    let markedCount: Int
    let unreadCount: Int
    let readAt: Int64
}

struct NotificationTargetDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let userId: Int
    let channel: String
    let target: String
    let label: String?
    let isDefault: Bool
    let receiveAdminAlerts: Bool
    let createdAt: Int64
    let updatedAt: Int64
}

struct NotificationTargetsListResponse: Codable, Equatable, Sendable {
    let targets: [NotificationTargetDTO]
    let maxPerChannel: Int
    let emailEnabled: Bool

    init(targets: [NotificationTargetDTO], maxPerChannel: Int, emailEnabled: Bool = true) {
        self.targets = targets
        self.maxPerChannel = maxPerChannel
        self.emailEnabled = emailEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case targets, maxPerChannel, emailEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        targets = try container.decode([NotificationTargetDTO].self, forKey: .targets)
        maxPerChannel = try container.decode(Int.self, forKey: .maxPerChannel)
        emailEnabled = try container.decodeIfPresent(Bool.self, forKey: .emailEnabled) ?? true
    }
}

struct NotificationTargetResponse: Codable, Equatable, Sendable {
    let target: NotificationTargetDTO
}

struct DeleteNotificationTargetResponse: Codable, Equatable, Sendable {
    let deleted: Bool
    let id: Int
}

enum NullablePatch<Value: Encodable & Equatable & Sendable>: Equatable, Sendable {
    case unchanged
    case value(Value)
    case clear
}

struct CreateNotificationTargetPayload: Encodable, Equatable, Sendable {
    let channel: String
    let target: String
    let label: String?
    let isDefault: Bool?
    let receiveAdminAlerts: Bool?

    static func email(
        target: String,
        label: String? = nil,
        isDefault: Bool = false,
        receiveAdminAlerts: Bool? = nil,
        isAdmin: Bool
    ) -> CreateNotificationTargetPayload {
        let trimmedLabel = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLabel = (trimmedLabel?.isEmpty == false) ? trimmedLabel : nil
        return CreateNotificationTargetPayload(
            channel: "email",
            target: NotificationUtils.normalizeEmail(target),
            label: normalizedLabel,
            isDefault: isDefault,
            receiveAdminAlerts: isAdmin ? receiveAdminAlerts : nil
        )
    }

    private enum CodingKeys: String, CodingKey {
        case channel, target, label, isDefault, receiveAdminAlerts
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(channel, forKey: .channel)
        try container.encode(target, forKey: .target)
        if let label {
            try container.encode(label, forKey: .label)
        }
        if let isDefault {
            try container.encode(isDefault, forKey: .isDefault)
        }
        if let receiveAdminAlerts {
            try container.encode(receiveAdminAlerts, forKey: .receiveAdminAlerts)
        }
    }
}

struct UpdateNotificationTargetPayload: Encodable, Equatable, Sendable {
    let label: NullablePatch<String>
    let isDefault: Bool?
    let receiveAdminAlerts: Bool?

    static func make(
        label: NullablePatch<String> = .unchanged,
        isDefault: Bool? = nil,
        receiveAdminAlerts: Bool? = nil,
        isAdmin: Bool
    ) -> UpdateNotificationTargetPayload {
        let sanitizedLabel: NullablePatch<String> = switch label {
        case .unchanged:
            .unchanged
        case .clear:
            .clear
        case .value(let raw):
            {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? .clear : .value(trimmed)
            }()
        }
        return UpdateNotificationTargetPayload(
            label: sanitizedLabel,
            isDefault: isDefault,
            receiveAdminAlerts: isAdmin ? receiveAdminAlerts : nil
        )
    }

    private enum CodingKeys: String, CodingKey {
        case label, isDefault, receiveAdminAlerts
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch label {
        case .unchanged:
            break
        case .clear:
            try container.encodeNil(forKey: .label)
        case .value(let value):
            try container.encode(value, forKey: .label)
        }
        if let isDefault {
            try container.encode(isDefault, forKey: .isDefault)
        }
        if let receiveAdminAlerts {
            try container.encode(receiveAdminAlerts, forKey: .receiveAdminAlerts)
        }
    }
}

enum EmailTargetValidationError: Error, Equatable, LocalizedError, Sendable {
    case limitReached(Int)
    case empty
    case invalidFormat
    case duplicate

    var errorDescription: String? {
        switch self {
        case .limitReached(let max):
            "You can save at most \(max) email addresses."
        case .empty:
            "Enter an email address."
        case .invalidFormat:
            "Enter a valid email address."
        case .duplicate:
            "That email address is already saved."
        }
    }
}

struct NotificationReadEventRecord: Equatable, Sendable {
    let sequence: Int
    let notificationId: Int?
    let all: Bool
    let readAt: Int64
}

enum NotificationNavigationDestination: Equatable, Sendable {
    case requestDetail(Int)
    case requestsList
    case downloads
}

enum NotificationUtils: Sendable {
    static let defaultMaxPerChannel = 5
    static let defaultInboxPageSize = 20
    static let maxLabelLength = 100

    static func normalizeEmail(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func formatUnreadBadge(_ count: Int) -> String {
        guard count > 0 else { return "" }
        return count > 99 ? "99+" : "\(count)"
    }

    static func formatFullTimestamp(
        epochMs: Int64,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        guard epochMs > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(epochMs) / 1000.0)
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }

    static func resolveNavigation(
        category: NotificationCategory,
        requestId: Int?,
        isAdmin: Bool
    ) -> NotificationNavigationDestination {
        if let requestId, requestId > 0 {
            return .requestDetail(requestId)
        }
        if category == .downloadFailed, isAdmin {
            return .downloads
        }
        return .requestsList
    }

    static func validateEmailTargetInput(
        _ rawEmail: String,
        existingTargets: [NotificationTargetDTO],
        maxPerChannel: Int = defaultMaxPerChannel
    ) -> Result<String, EmailTargetValidationError> {
        let emailTargets = existingTargets.filter { $0.channel.lowercased() == "email" }
        if emailTargets.count >= maxPerChannel {
            return .failure(.limitReached(maxPerChannel))
        }

        let trimmed = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .failure(.empty)
        }
        if trimmed.count > 254 || trimmed.contains("\r") || trimmed.contains("\n") || !isPlausibleEmail(trimmed) {
            return .failure(.invalidFormat)
        }

        let normalized = trimmed.lowercased()
        if emailTargets.contains(where: { normalizeEmail($0.target) == normalized }) {
            return .failure(.duplicate)
        }

        return .success(normalized)
    }

    static func upsert(
        _ incoming: NotificationDTO,
        into list: [NotificationDTO],
        maxItems: Int? = nil
    ) -> [NotificationDTO] {
        var next = list.filter { $0.id != incoming.id }
        next.insert(incoming, at: 0)
        next.sort(by: sortNewestFirst)
        if let maxItems {
            return Array(next.prefix(max(1, maxItems)))
        }
        return next
    }

    static func mergePaginated(
        existing: [NotificationDTO],
        incoming: [NotificationDTO]
    ) -> [NotificationDTO] {
        var byID: [Int: NotificationDTO] = [:]
        for item in existing {
            byID[item.id] = item
        }
        for item in incoming {
            byID[item.id] = item
        }
        return byID.values.sorted(by: sortNewestFirst)
    }

    static func applyRead(
        to list: [NotificationDTO],
        notificationId: Int?,
        all: Bool,
        readAt: Int64
    ) -> [NotificationDTO] {
        if all {
            return list.map { $0.markingRead(at: readAt) }
        }
        guard let notificationId else {
            return list
        }
        return list.map { item in
            item.id == notificationId ? item.markingRead(at: readAt) : item
        }
    }

    private static func sortNewestFirst(_ lhs: NotificationDTO, _ rhs: NotificationDTO) -> Bool {
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt > rhs.createdAt
        }
        return lhs.id > rhs.id
    }

    private static func isPlausibleEmail(_ email: String) -> Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let local = parts[0]
        let domain = parts[1]
        guard !local.isEmpty, !domain.isEmpty else { return false }
        guard !email.contains(where: { $0.isWhitespace }) else { return false }
        guard domain.contains("."), !domain.hasPrefix("."), !domain.hasSuffix(".") else { return false }
        return true
    }
}
