import Foundation

enum OutboxJobStatus: Equatable, Hashable, Sendable, Codable {
    case pending
    case running
    case completed
    case failed
    case dead
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "pending": self = .pending
        case "running": self = .running
        case "completed": self = .completed
        case "failed": self = .failed
        case "dead": self = .dead
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .pending: "pending"
        case .running: "running"
        case .completed: "completed"
        case .failed: "failed"
        case .dead: "dead"
        case .unknown(let value): value
        }
    }

    var displayLabel: String {
        switch self {
        case .pending: "Pending"
        case .running: "Running"
        case .completed: "Completed"
        case .failed: "Failed"
        case .dead: "Dead"
        case .unknown(let raw): raw.capitalized
        }
    }

    var canRetry: Bool {
        self == .failed || self == .dead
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

struct OutboxJobDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let eventType: String
    let dedupeKey: String?
    let payload: JSONValue?
    let status: OutboxJobStatus
    let attempts: Int
    let maxAttempts: Int
    let nextRunAt: Int64
    let lockedAt: Int64?
    let lastError: String?
    let createdAt: Int64
    let updatedAt: Int64
}

struct OutboxListResponse: Codable, Equatable, Sendable {
    let jobs: [OutboxJobDTO]
}

struct OutboxRetryResponse: Codable, Equatable, Sendable {
    let job: OutboxJobDTO
}

enum OutboxFilterTab: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case active
    case pending
    case failed
    case dead
    case completed
    case running
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .active: "Active"
        case .all: "All"
        case .pending: "Pending"
        case .failed: "Failed"
        case .dead: "Dead"
        case .completed: "Completed"
        case .running: "Running"
        }
    }

    /// Sends explicit comma-separated statuses: Active (`pending,failed,dead`) matches the web/server default
    /// so servers with >100 completed jobs never hide failed or dead jobs under the server's LIMIT 100 cap.
    var statusQuery: String {
        switch self {
        case .active: "pending,failed,dead"
        case .all: "pending,running,completed,failed,dead"
        case .pending: "pending"
        case .failed: "failed"
        case .dead: "dead"
        case .completed: "completed"
        case .running: "running"
        }
    }

    func matches(_ status: OutboxJobStatus) -> Bool {
        switch self {
        case .active: status == .pending || status == .failed || status == .dead
        case .all: true
        case .pending: status == .pending
        case .failed: status == .failed
        case .dead: status == .dead
        case .completed: status == .completed
        case .running: status == .running
        }
    }
}
