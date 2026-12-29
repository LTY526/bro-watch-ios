import Foundation

// MARK: - Request Enums

enum RequestMediaType: Equatable, Hashable, Sendable, Codable {
    case movie
    case series
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "movie": self = .movie
        case "series": self = .series
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .movie: "movie"
        case .series: "series"
        case .unknown(let value): value
        }
    }

    var displayBadge: String {
        switch self {
        case .movie: "MOVIE"
        case .series: "SERIES"
        case .unknown(let value): value.uppercased()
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

enum RequestStatus: Equatable, Hashable, Sendable, Codable {
    case pending
    case downloading
    case available
    case partial
    case failed
    case declined
    case cancelled
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "pending": self = .pending
        case "downloading": self = .downloading
        case "available": self = .available
        case "partial": self = .partial
        case "failed": self = .failed
        case "declined": self = .declined
        case "cancelled": self = .cancelled
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .pending: "pending"
        case .downloading: "downloading"
        case .available: "available"
        case .partial: "partial"
        case .failed: "failed"
        case .declined: "declined"
        case .cancelled: "cancelled"
        case .unknown(let value): value
        }
    }

    var displayLabel: String {
        switch self {
        case .pending: "Pending"
        case .downloading: "Downloading"
        case .available: "Fulfilled"
        case .partial: "Partial"
        case .failed: "Failed"
        case .declined: "Rejected"
        case .cancelled: "Cancelled"
        case .unknown(let value):
            value.replacingOccurrences(of: "_", with: " ").capitalized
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

enum RequestItemStatus: Equatable, Hashable, Sendable, Codable {
    case pending
    case queued
    case downloading
    case available
    case failed
    case declined
    case cancelled
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "pending": self = .pending
        case "queued": self = .queued
        case "downloading": self = .downloading
        case "available": self = .available
        case "failed": self = .failed
        case "declined": self = .declined
        case "cancelled": self = .cancelled
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .pending: "pending"
        case .queued: "queued"
        case .downloading: "downloading"
        case .available: "available"
        case .failed: "failed"
        case .declined: "declined"
        case .cancelled: "cancelled"
        case .unknown(let value): value
        }
    }

    var displayLabel: String {
        switch self {
        case .pending: "Pending"
        case .queued: "Queuing"
        case .downloading: "Downloading"
        case .available: "Fulfilled"
        case .failed: "Failed"
        case .declined: "Rejected"
        case .cancelled: "Cancelled"
        case .unknown(let value):
            value.replacingOccurrences(of: "_", with: " ").capitalized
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

enum FulfillmentMethod: Equatable, Hashable, Sendable, Codable {
    case download
    case external
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "download": self = .download
        case "external": self = .external
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .download: "download"
        case .external: "external"
        case .unknown(let value): value
        }
    }

    var displayLabel: String {
        switch self {
        case .download: "Download"
        case .external: "External"
        case .unknown(let value): value.capitalized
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

enum FulfillmentMode: Equatable, Hashable, Sendable, Codable {
    case download
    case external
    case mixed
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "download": self = .download
        case "external": self = .external
        case "mixed": self = .mixed
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .download: "download"
        case .external: "external"
        case .mixed: "mixed"
        case .unknown(let value): value
        }
    }

    var badgeSuffix: String? {
        switch self {
        case .external: "EXTERNAL"
        case .mixed: "MIXED"
        case .download, .unknown: nil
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

// MARK: - Request DTOs

struct RequestCounts: Codable, Equatable, Sendable {
    let total: Int
    let available: Int
    let downloading: Int
    let pending: Int
    let failed: Int
    let declined: Int
    let cancelled: Int
}

struct RequestStatusCounts: Codable, Equatable, Sendable {
    let all: Int
    let pending: Int
    let active: Int
    let partialFailed: Int
    let completed: Int
    let declined: Int

    static let zero = RequestStatusCounts(
        all: 0,
        pending: 0,
        active: 0,
        partialFailed: 0,
        completed: 0,
        declined: 0
    )
}

struct RequestOverlapEpisode: Codable, Equatable, Hashable, Sendable {
    let season: Int
    let episode: Int
}

struct RequestOverlapInfo: Codable, Equatable, Identifiable, Sendable {
    let requestId: Int
    let userId: Int
    let username: String
    let status: RequestStatus
    let overlappingItems: [RequestOverlapEpisode]

    var id: Int { requestId }
}

struct RequestNotifyTarget: Codable, Equatable, Hashable, Sendable {
    let channel: String
    let target: String
}

struct RequestItemDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let requestId: Int
    let season: Int
    let episode: Int
    let episodeTitle: String?
    let status: RequestItemStatus
    let fulfillmentMethod: FulfillmentMethod?
    let fulfillmentNote: String?
    let declineReason: String?
    let resolvedBy: Int?
    let resolvedAt: Int64?
    let progress: Double
    let createdAt: Int64
    let updatedAt: Int64
    let downloadId: Int?
}

enum RequestOrigin: Equatable, Hashable, Sendable, Codable {
    case request
    case direct
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "request": self = .request
        case "direct": self = .direct
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .request: "request"
        case .direct: "direct"
        case .unknown(let value): value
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

enum RequestSortBy: String, CaseIterable, Identifiable, Codable, Equatable, Hashable, Sendable {
    case createdAt
    case fulfilledAt
    case updatedAt
    case title
    case status
    case username
    case hiddenAt

    var id: String { rawValue }

    var displayLabel: String {
        switch self {
        case .createdAt: "Date Requested"
        case .fulfilledAt: "Fulfilled Date"
        case .updatedAt: "Last Updated"
        case .title: "Title"
        case .status: "Status"
        case .username: "User"
        case .hiddenAt: "Hidden Date"
        }
    }

    static func availableOptions(isAdmin: Bool, visibility: RequestVisibility) -> [RequestSortBy] {
        var options: [RequestSortBy] = [.createdAt, .fulfilledAt, .updatedAt, .title, .status]
        if isAdmin {
            options.append(.username)
        }
        if visibility == .hidden {
            options.append(.hiddenAt)
        }
        return options
    }
}

enum RequestSortDir: String, CaseIterable, Identifiable, Codable, Equatable, Hashable, Sendable {
    case asc
    case desc

    var id: String { rawValue }

    var displayLabel: String {
        switch self {
        case .asc: "Ascending"
        case .desc: "Descending"
        }
    }

    var shortLabel: String {
        switch self {
        case .asc: "Asc"
        case .desc: "Desc"
        }
    }

    var systemImage: String {
        switch self {
        case .asc: "arrow.up"
        case .desc: "arrow.down"
        }
    }

    var toggled: RequestSortDir {
        self == .asc ? .desc : .asc
    }
}

enum RequestVisibility: String, Codable, Equatable, Hashable, Sendable {
    case active
    case hidden
}

struct RequestVisibilityResponse: Codable, Equatable, Sendable {
    let requestId: Int
    let hidden: Bool
    let hiddenCount: Int
}

struct BulkRequestVisibilityPayload: Encodable, Equatable, Sendable {
    let requestIds: [Int]
}

struct BulkHideResponse: Codable, Equatable, Sendable {
    let hiddenIds: [Int]
    let skippedIds: [Int]
    let hiddenCount: Int
}

struct BulkUnhideResponse: Codable, Equatable, Sendable {
    let unhiddenIds: [Int]
    let hiddenCount: Int
}

struct RequestDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let userId: Int
    let username: String?
    let mediaType: RequestMediaType
    let imdbId: String
    let title: String
    let year: String?
    let posterUrl: String?
    let note: String?
    let status: RequestStatus
    let origin: RequestOrigin
    let fulfilledAt: Int64?
    let fulfillmentMode: FulfillmentMode?
    let fulfillmentNote: String?
    let declineReason: String?
    let version: Int
    let counts: RequestCounts
    let progress: Double
    let items: [RequestItemDTO]
    let notifyTargets: [RequestNotifyTarget]?
    let createdAt: Int64
    let updatedAt: Int64
    let hasOverlap: Bool?
    let overlappingRequests: [RequestOverlapInfo]?
    let hidden: Bool

    init(
        id: Int,
        userId: Int,
        username: String?,
        mediaType: RequestMediaType,
        imdbId: String,
        title: String,
        year: String?,
        posterUrl: String?,
        note: String?,
        status: RequestStatus,
        origin: RequestOrigin = .request,
        fulfilledAt: Int64? = nil,
        fulfillmentMode: FulfillmentMode?,
        fulfillmentNote: String?,
        declineReason: String?,
        version: Int,
        counts: RequestCounts,
        progress: Double,
        items: [RequestItemDTO],
        notifyTargets: [RequestNotifyTarget]?,
        createdAt: Int64,
        updatedAt: Int64,
        hasOverlap: Bool?,
        overlappingRequests: [RequestOverlapInfo]?,
        hidden: Bool = false
    ) {
        self.id = id
        self.userId = userId
        self.username = username
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.title = title
        self.year = year
        self.posterUrl = posterUrl
        self.note = note
        self.status = status
        self.origin = origin
        self.fulfilledAt = fulfilledAt
        self.fulfillmentMode = fulfillmentMode
        self.fulfillmentNote = fulfillmentNote
        self.declineReason = declineReason
        self.version = version
        self.counts = counts
        self.progress = progress
        self.items = items
        self.notifyTargets = notifyTargets
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.hasOverlap = hasOverlap
        self.overlappingRequests = overlappingRequests
        self.hidden = hidden
    }

    private enum CodingKeys: String, CodingKey {
        case id, userId, username, mediaType, imdbId, title, year, posterUrl, note
        case status, origin, fulfilledAt, fulfillmentMode, fulfillmentNote, declineReason, version
        case counts, progress, items, notifyTargets, createdAt, updatedAt
        case hasOverlap, overlappingRequests, hidden
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        userId = try container.decode(Int.self, forKey: .userId)
        username = try container.decodeIfPresent(String.self, forKey: .username)
        mediaType = try container.decode(RequestMediaType.self, forKey: .mediaType)
        imdbId = try container.decode(String.self, forKey: .imdbId)
        title = try container.decode(String.self, forKey: .title)
        if let yearString = try? container.decodeIfPresent(String.self, forKey: .year) {
            year = yearString
        } else if let yearInt = try? container.decodeIfPresent(Int.self, forKey: .year) {
            year = String(yearInt)
        } else {
            year = nil
        }
        posterUrl = try container.decodeIfPresent(String.self, forKey: .posterUrl)
        note = try container.decodeIfPresent(String.self, forKey: .note)
        status = try container.decode(RequestStatus.self, forKey: .status)
        origin = try container.decodeIfPresent(RequestOrigin.self, forKey: .origin) ?? .request
        fulfilledAt = try container.decodeIfPresent(Int64.self, forKey: .fulfilledAt)
        fulfillmentMode = try container.decodeIfPresent(FulfillmentMode.self, forKey: .fulfillmentMode)
        fulfillmentNote = try container.decodeIfPresent(String.self, forKey: .fulfillmentNote)
        declineReason = try container.decodeIfPresent(String.self, forKey: .declineReason)
        version = try container.decode(Int.self, forKey: .version)
        counts = try container.decode(RequestCounts.self, forKey: .counts)
        progress = try container.decode(Double.self, forKey: .progress)
        items = try container.decode([RequestItemDTO].self, forKey: .items)
        notifyTargets = try container.decodeIfPresent([RequestNotifyTarget].self, forKey: .notifyTargets)
        createdAt = try container.decode(Int64.self, forKey: .createdAt)
        updatedAt = try container.decode(Int64.self, forKey: .updatedAt)
        hasOverlap = try container.decodeIfPresent(Bool.self, forKey: .hasOverlap)
        overlappingRequests = try container.decodeIfPresent([RequestOverlapInfo].self, forKey: .overlappingRequests)
        hidden = try container.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
    }

    func withHidden(_ hidden: Bool) -> RequestDTO {
        guard self.hidden != hidden else { return self }
        return RequestDTO(
            id: id,
            userId: userId,
            username: username,
            mediaType: mediaType,
            imdbId: imdbId,
            title: title,
            year: year,
            posterUrl: posterUrl,
            note: note,
            status: status,
            origin: origin,
            fulfilledAt: fulfilledAt,
            fulfillmentMode: fulfillmentMode,
            fulfillmentNote: fulfillmentNote,
            declineReason: declineReason,
            version: version,
            counts: counts,
            progress: progress,
            items: items,
            notifyTargets: notifyTargets,
            createdAt: createdAt,
            updatedAt: updatedAt,
            hasOverlap: hasOverlap,
            overlappingRequests: overlappingRequests,
            hidden: hidden
        )
    }
}

struct RequestsListResponse: Codable, Equatable, Sendable {
    let requests: [RequestDTO]
    let pagination: PaginationMeta?
    let statusCounts: RequestStatusCounts?
    let hiddenCount: Int

    init(
        requests: [RequestDTO],
        pagination: PaginationMeta?,
        statusCounts: RequestStatusCounts?,
        hiddenCount: Int = 0
    ) {
        self.requests = requests
        self.pagination = pagination
        self.statusCounts = statusCounts
        self.hiddenCount = hiddenCount
    }

    private enum CodingKeys: String, CodingKey {
        case requests, pagination, statusCounts, hiddenCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        requests = try container.decode([RequestDTO].self, forKey: .requests)
        pagination = try container.decodeIfPresent(PaginationMeta.self, forKey: .pagination)
        statusCounts = try container.decodeIfPresent(RequestStatusCounts.self, forKey: .statusCounts)
        hiddenCount = max(0, try container.decodeIfPresent(Int.self, forKey: .hiddenCount) ?? 0)
    }
}

struct RequestResponse: Codable, Equatable, Sendable {
    let request: RequestDTO
}

// MARK: - Request Mutation Payloads

struct FulfillExternalPayload: Encodable, Equatable, Sendable {
    let expectedVersion: Int?
    let requestItemIds: [Int]?
    let note: String?
    let triggerJellyfinRefresh: Bool?

    private enum CodingKeys: String, CodingKey {
        case expectedVersion, requestItemIds, note, triggerJellyfinRefresh
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let expectedVersion {
            try container.encode(expectedVersion, forKey: .expectedVersion)
        }
        if let requestItemIds {
            try container.encode(requestItemIds, forKey: .requestItemIds)
        }
        if let note {
            try container.encode(note, forKey: .note)
        }
        if let triggerJellyfinRefresh {
            try container.encode(triggerJellyfinRefresh, forKey: .triggerJellyfinRefresh)
        }
    }
}

struct DeclineRequestPayload: Encodable, Equatable, Sendable {
    let expectedVersion: Int?
    let requestItemIds: [Int]?
    let reason: String

    private enum CodingKeys: String, CodingKey {
        case expectedVersion, requestItemIds, reason
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let expectedVersion {
            try container.encode(expectedVersion, forKey: .expectedVersion)
        }
        if let requestItemIds {
            try container.encode(requestItemIds, forKey: .requestItemIds)
        }
        try container.encode(reason, forKey: .reason)
    }
}

struct ReopenRequestPayload: Encodable, Equatable, Sendable {
    let expectedVersion: Int?
    let requestItemIds: [Int]?

    private enum CodingKeys: String, CodingKey {
        case expectedVersion, requestItemIds
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let expectedVersion {
            try container.encode(expectedVersion, forKey: .expectedVersion)
        }
        if let requestItemIds, !requestItemIds.isEmpty {
            try container.encode(requestItemIds, forKey: .requestItemIds)
        }
    }
}

// MARK: - Filter Tabs

enum RequestFilterTab: String, CaseIterable, Identifiable, Sendable {
    case all
    case pending
    case active
    case partialFailed = "partial_failed"
    case completed
    case declined

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .pending: "Pending"
        case .active: "Active"
        case .partialFailed: "Partial / Failed"
        case .completed: "Completed"
        case .declined: "Declined"
        }
    }

    var statusQuery: String? {
        switch self {
        case .all: nil
        case .pending: "pending"
        case .active: "downloading"
        case .partialFailed: "partial,failed"
        case .completed: "available"
        case .declined: "declined,cancelled"
        }
    }

    func matches(_ status: RequestStatus) -> Bool {
        switch self {
        case .all:
            true
        case .pending:
            status == .pending
        case .active:
            status == .downloading
        case .partialFailed:
            status == .partial || status == .failed
        case .completed:
            status == .available
        case .declined:
            status == .declined || status == .cancelled
        }
    }

    func count(in counts: RequestStatusCounts) -> Int {
        switch self {
        case .all: counts.all
        case .pending: counts.pending
        case .active: counts.active
        case .partialFailed: counts.partialFailed
        case .completed: counts.completed
        case .declined: counts.declined
        }
    }
}

// MARK: - Conflict Classification & Idempotency Tracking

enum RequestConflictKind: Equatable, Sendable {
    case idempotencyConflict(message: String)
    case versionConflict(message: String)
    case transitionConflict(message: String)

    var message: String {
        switch self {
        case .idempotencyConflict(let message),
             .versionConflict(let message),
             .transitionConflict(let message):
            message
        }
    }

    var requiresReload: Bool {
        switch self {
        case .idempotencyConflict:
            false
        case .versionConflict, .transitionConflict:
            true
        }
    }

    static func classify(_ error: Error) -> RequestConflictKind? {
        guard let apiError = error as? APIError,
              case .http(let statusCode, let message, let code, _, _) = apiError,
              statusCode == 409 else {
            return nil
        }

        switch code {
        case "IDEMPOTENCY_CONFLICT":
            return .idempotencyConflict(message: message)
        case "VERSION_CONFLICT":
            return .versionConflict(message: message)
        default:
            return .transitionConflict(message: message)
        }
    }
}

struct RequestMutationSignature: Equatable, Hashable, Sendable {
    enum Action: String, Equatable, Hashable, Sendable {
        case fulfillExternal
        case decline
    }

    let action: Action
    let requestId: Int
    let expectedVersion: Int
    let sortedItemIds: [Int]
    let text: String?
    let triggerJellyfinRefresh: Bool?
}

struct RequestMutationIdempotencyTracker: Sendable {
    private var activeSignature: RequestMutationSignature?
    private var activeKey: String?

    mutating func key(for signature: RequestMutationSignature) -> String {
        if activeSignature == signature, let activeKey {
            return activeKey
        }
        let freshKey = UUID().uuidString.lowercased()
        activeSignature = signature
        activeKey = freshKey
        return freshKey
    }

    mutating func finish(with error: Error?) {
        guard let error else {
            reset()
            return
        }
        if let apiError = error as? APIError, apiError.isTransientOfflineOrServerError {
            // Preserve the key so an identical retry after a timeout or 5xx is deduplicated server-side.
            return
        }
        reset()
    }

    mutating func reset() {
        activeSignature = nil
        activeKey = nil
    }
}

// MARK: - Timeline Models

enum RequestTimelineEventTone: Equatable, Sendable {
    case neutral
    case success
    case destructive
    case muted
}

struct RequestTimelineEvent: Equatable, Identifiable, Sendable {
    let kind: String
    let label: String
    let epochMs: Int64
    let tone: RequestTimelineEventTone

    var id: String { "\(kind)-\(epochMs)" }
}

// MARK: - Pure Request Helpers

enum RequestUtils: Sendable {
    static let defaultPageSize = 20

    static let declinePresets: [String] = [
        "No playable sources available",
        "Episode not released yet",
        "Requested quality unavailable",
    ]

    static func mergePaginated(
        existing: [RequestDTO],
        incoming: [RequestDTO]
    ) -> [RequestDTO] {
        var byID: [Int: RequestDTO] = [:]
        for item in existing {
            byID[item.id] = item
        }
        for item in incoming {
            byID[item.id] = item
        }
        return byID.values.sorted(by: sortNewestFirst)
    }

    static func mergePaginatedPreservingOrder(
        existing: [RequestDTO],
        incoming: [RequestDTO]
    ) -> [RequestDTO] {
        var incomingByID: [Int: RequestDTO] = [:]
        for item in incoming {
            incomingByID[item.id] = item
        }
        var seen = Set<Int>()
        var merged: [RequestDTO] = []
        merged.reserveCapacity(existing.count + incoming.count)
        for item in existing {
            guard seen.insert(item.id).inserted else { continue }
            merged.append(incomingByID[item.id] ?? item)
        }
        for item in incoming where seen.insert(item.id).inserted {
            merged.append(item)
        }
        return merged
    }

    static func updateInPlacePreservingOrder(
        existing: [RequestDTO],
        updated: RequestDTO
    ) -> [RequestDTO] {
        guard let index = existing.firstIndex(where: { $0.id == updated.id }) else {
            return existing
        }
        var copy = existing
        copy[index] = updated
        return copy
    }

    static func mergePageOneRefreshPreservingOrder(
        existing: [RequestDTO],
        pageOne: [RequestDTO],
        currentPage: Int
    ) -> [RequestDTO] {
        let dedupedPageOne = mergePaginatedPreservingOrder(existing: [], incoming: pageOne)
        if currentPage <= 1 || dedupedPageOne.isEmpty {
            return dedupedPageOne
        }
        let pageOneIDs = Set(dedupedPageOne.map(\.id))
        let retainedTail = existing.filter { !pageOneIDs.contains($0.id) }
        return dedupedPageOne + retainedTail
    }

    static func mergePageOneRefresh(
        existing: [RequestDTO],
        pageOne: [RequestDTO],
        currentPage: Int,
        filter: RequestFilterTab
    ) -> [RequestDTO] {
        let sortedPageOne = mergePaginated(existing: [], incoming: pageOne)
        if currentPage <= 1 || sortedPageOne.isEmpty {
            return sortedPageOne
        }
        guard let cutoff = sortedPageOne.last else {
            return sortedPageOne
        }
        let pageOneIDs = Set(sortedPageOne.map(\.id))
        let retainedTail = existing.filter { item in
            filter.matches(item.status)
                && !pageOneIDs.contains(item.id)
                && sortNewestFirst(cutoff, item)
        }
        return mergePaginated(existing: retainedTail, incoming: sortedPageOne)
    }

    static func isQueuingOnly(_ request: RequestDTO) -> Bool {
        guard request.status == .downloading, !request.items.isEmpty else { return false }
        let hasQueued = request.items.contains(where: { $0.status == .queued })
        let hasDownloading = request.items.contains(where: { $0.status == .downloading })
        return hasQueued && !hasDownloading
    }

    static func formatSummaryCounts(
        _ counts: RequestCounts,
        progress: Double? = nil,
        items: [RequestItemDTO]? = nil
    ) -> String {
        var parts: [String] = []
        if counts.available > 0 {
            parts.append("\(counts.available)/\(counts.total) Fulfilled")
        }
        if counts.downloading > 0 {
            func pctSuffix(_ value: Double?) -> String {
                if let value, value.isFinite, value > 0 {
                    return " (\(Int(value.rounded()))%)"
                }
                return ""
            }
            if let items, !items.isEmpty {
                let activeItems = items.filter { $0.status == .downloading }
                let queuing = items.filter { $0.status == .queued }.count
                if !activeItems.isEmpty || queuing > 0 {
                    if !activeItems.isEmpty {
                        let effectiveProgress: Double?
                        if queuing > 0 {
                            let sum = activeItems.reduce(0.0) { partial, item in
                                partial + (item.progress.isFinite ? item.progress : 0.0)
                            }
                            effectiveProgress = sum / Double(activeItems.count)
                        } else {
                            effectiveProgress = progress
                        }
                        parts.append("\(activeItems.count) Downloading\(pctSuffix(effectiveProgress))")
                    }
                    if queuing > 0 {
                        parts.append("\(queuing) Queuing")
                    }
                } else {
                    parts.append("\(counts.downloading) Downloading\(pctSuffix(progress))")
                }
            } else {
                parts.append("\(counts.downloading) Downloading\(pctSuffix(progress))")
            }
        }
        if counts.pending > 0 {
            parts.append("\(counts.pending) Pending")
        }
        if counts.declined > 0 {
            parts.append("\(counts.declined) Rejected")
        }
        if counts.failed > 0 {
            parts.append("\(counts.failed) Failed")
        }
        if counts.cancelled > 0 {
            parts.append("\(counts.cancelled) Cancelled")
        }
        return parts.isEmpty ? "\(counts.total) item(s)" : parts.joined(separator: " · ")
    }

    static func buildTimeline(for request: RequestDTO) -> [RequestTimelineEvent] {
        var events: [RequestTimelineEvent] = []
        if request.createdAt > 0 {
            events.append(
                RequestTimelineEvent(
                    kind: "requested",
                    label: "Requested",
                    epochMs: request.createdAt,
                    tone: .neutral
                )
            )
        }

        let fulfilledEpoch = request.fulfilledAt.flatMap { $0 > 0 ? $0 : nil }
            ?? latestResolvedAt(in: request.items, matching: .available)
            ?? request.updatedAt

        let secondary: RequestTimelineEvent? = switch request.status {
        case .available:
            makeEvent(
                kind: "fulfilled",
                label: "Fulfilled",
                epochMs: fulfilledEpoch,
                tone: .success
            )
        case .partial:
            if request.counts.available > 0 || request.items.contains(where: { $0.status == .available }) {
                makeEvent(
                    kind: "fulfilled",
                    label: "Fulfilled",
                    epochMs: fulfilledEpoch,
                    tone: .success
                )
            } else {
                makeEvent(kind: "updated", label: "Updated", epochMs: request.updatedAt, tone: .muted)
            }
        case .declined:
            makeEvent(
                kind: "declined",
                label: "Declined",
                epochMs: latestResolvedAt(in: request.items, matching: .declined) ?? request.updatedAt,
                tone: .destructive
            )
        case .cancelled:
            makeEvent(kind: "cancelled", label: "Cancelled", epochMs: request.updatedAt, tone: .muted)
        case .failed:
            makeEvent(kind: "failed", label: "Failed", epochMs: request.updatedAt, tone: .destructive)
        case .pending, .downloading, .unknown:
            nil
        }

        if let secondary {
            events.append(secondary)
        }
        return events
    }

    static func buildItemTimestamp(for item: RequestItemDTO) -> RequestTimelineEvent? {
        switch item.status {
        case .available:
            makeEvent(
                kind: "fulfilled",
                label: "Fulfilled",
                epochMs: item.resolvedAt ?? item.updatedAt,
                tone: .success
            )
        case .declined:
            makeEvent(
                kind: "declined",
                label: "Declined",
                epochMs: item.resolvedAt ?? item.updatedAt,
                tone: .destructive
            )
        case .cancelled:
            makeEvent(kind: "cancelled", label: "Cancelled", epochMs: item.updatedAt, tone: .muted)
        case .failed:
            makeEvent(kind: "failed", label: "Failed", epochMs: item.updatedAt, tone: .destructive)
        case .pending, .queued, .downloading, .unknown:
            nil
        }
    }

    static func externalEligibleItems(in request: RequestDTO) -> [RequestItemDTO] {
        request.items.filter { item in
            item.status == .pending || item.status == .failed || item.status == .declined
        }
    }

    static func declineEligibleItems(in request: RequestDTO) -> [RequestItemDTO] {
        request.items.filter { item in
            item.status == .pending || item.status == .failed
        }
    }

    static func downloadEligibleItems(in request: RequestDTO) -> [RequestItemDTO] {
        request.items.filter { item in
            item.status == .pending || item.status == .failed
        }
    }

    static func reopenEligibleItems(in request: RequestDTO) -> [RequestItemDTO] {
        request.items.filter { $0.status == .declined }
    }

    static func canHide(_ request: RequestDTO) -> Bool {
        request.counts.pending == 0 && request.counts.downloading == 0
    }

    static func canUserCancel(_ request: RequestDTO, currentUser: AuthUser) -> Bool {
        guard currentUser.role != .admin else { return false }
        guard request.userId == currentUser.id else { return false }
        guard request.status == .pending else { return false }
        return !request.items.isEmpty && request.items.allSatisfy { $0.status == .pending }
    }

    static func canAdminCancel(_ request: RequestDTO) -> Bool {
        request.status != .available && request.status != .cancelled && request.status != .declined
    }

    static func movieInlineNotes(for request: RequestDTO) -> (fulfillmentNote: String?, declineReason: String?) {
        guard request.mediaType == .movie else {
            return (nil, nil)
        }
        let first = request.items.first
        let fulfillment = nonEmpty(request.fulfillmentNote) ?? nonEmpty(first?.fulfillmentNote)
        let decline = nonEmpty(request.declineReason) ?? nonEmpty(first?.declineReason)
        return (fulfillment, decline)
    }

    static func inlineNotes(for request: RequestDTO) -> (fulfillmentNote: String?, declineReason: String?) {
        if request.mediaType == .movie {
            return movieInlineNotes(for: request)
        }
        let singleItem = request.items.count == 1 ? request.items.first : nil
        let decline: String? = if request.status == .declined || request.items.count <= 1 {
            nonEmpty(request.declineReason) ?? nonEmpty(singleItem?.declineReason)
        } else {
            nil
        }
        let fulfillment: String? = if request.items.count <= 1 {
            nonEmpty(request.fulfillmentNote) ?? nonEmpty(singleItem?.fulfillmentNote)
        } else {
            nil
        }
        return (fulfillment, decline)
    }

    static func formatOverlapSummary(_ overlap: RequestOverlapInfo) -> String {
        let codes = overlap.overlappingItems.map { WatchFormatting.episodeCode(season: $0.season, episode: $0.episode) }
        let suffix = codes.isEmpty ? "" : " · \(codes.joined(separator: ", "))"
        return "\(overlap.username) (#\(overlap.requestId), \(overlap.status.displayLabel))\(suffix)"
    }

    static func isMissingRequestError(_ error: Error) -> Bool {
        guard let apiError = error as? APIError,
              case .http(let statusCode, _, _, _, _) = apiError else {
            return false
        }
        return statusCode == 404 || statusCode == 403
    }

    static func formatShortTimestamp(
        _ epochMs: Int64,
        now: Date = Date(),
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        guard epochMs > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(epochMs) / 1000.0)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate(sameYear ? "MMMdjm" : "yMMMdjm")
        return formatter.string(from: date)
    }

    private static func sortNewestFirst(_ lhs: RequestDTO, _ rhs: RequestDTO) -> Bool {
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt > rhs.createdAt
        }
        return lhs.id > rhs.id
    }

    private static func latestResolvedAt(
        in items: [RequestItemDTO],
        matching status: RequestItemStatus
    ) -> Int64? {
        items
            .filter { $0.status == status }
            .compactMap(\.resolvedAt)
            .filter { $0 > 0 }
            .max()
    }

    private static func makeEvent(
        kind: String,
        label: String,
        epochMs: Int64,
        tone: RequestTimelineEventTone
    ) -> RequestTimelineEvent? {
        guard epochMs > 0 else { return nil }
        return RequestTimelineEvent(kind: kind, label: label, epochMs: epochMs, tone: tone)
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
