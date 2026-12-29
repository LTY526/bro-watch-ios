import CryptoKit
import Foundation

// MARK: - Download Status & Segment

enum DownloadStatus: Equatable, Hashable, Sendable, Codable {
    case queued
    case downloading
    case paused
    case validating
    case moving
    case completed
    case failed
    case cancelled
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "queued": self = .queued
        case "downloading": self = .downloading
        case "paused": self = .paused
        case "validating": self = .validating
        case "moving": self = .moving
        case "completed": self = .completed
        case "failed": self = .failed
        case "cancelled": self = .cancelled
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .queued: "queued"
        case .downloading: "downloading"
        case .paused: "paused"
        case .validating: "validating"
        case .moving: "moving"
        case .completed: "completed"
        case .failed: "failed"
        case .cancelled: "cancelled"
        case .unknown(let value): value
        }
    }

    var isActive: Bool {
        switch self {
        case .queued, .downloading, .paused, .validating, .moving:
            true
        case .completed, .failed, .cancelled, .unknown:
            false
        }
    }

    var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled:
            true
        case .queued, .downloading, .paused, .validating, .moving, .unknown:
            false
        }
    }

    var displayLabel: String {
        switch self {
        case .queued: "Queuing"
        case .downloading: "Downloading"
        case .paused: "Paused"
        case .validating: "Validating"
        case .moving: "Moving"
        case .completed: "Completed"
        case .failed: "Failed"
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

enum DownloadsSegment: String, CaseIterable, Identifiable, Sendable {
    case active
    case history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .active: "Active"
        case .history: "History"
        }
    }
}

// MARK: - External Source Provenance & Subtitle Attachments

enum DownloadSourceProvider: Equatable, Hashable, Sendable, Codable {
    case aiostreams
    case openlist
    case directUrl
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "aiostreams": self = .aiostreams
        case "openlist": self = .openlist
        case "direct_url": self = .directUrl
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .aiostreams: "aiostreams"
        case .openlist: "openlist"
        case .directUrl: "direct_url"
        case .unknown(let value): value
        }
    }

    var displayLabel: String {
        switch self {
        case .aiostreams: "AIOStreams"
        case .openlist: "OpenList"
        case .directUrl: "Direct URL"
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

enum DownloadFileRole: Equatable, Hashable, Sendable, Codable {
    case video
    case uncategorized
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "video": self = .video
        case "uncategorized": self = .uncategorized
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .video: "video"
        case .uncategorized: "uncategorized"
        case .unknown(let value): value
        }
    }

    var displayLabel: String {
        switch self {
        case .video: "Video"
        case .uncategorized: "Extra"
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

enum DownloadSourceRefKind: Equatable, Hashable, Sendable, Codable {
    case openlist
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "openlist": self = .openlist
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .openlist: "openlist"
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

struct DownloadSourceRef: Codable, Equatable, Hashable, Sendable {
    let kind: DownloadSourceRefKind
    let path: String

    init(kind: DownloadSourceRefKind = .openlist, path: String) {
        self.kind = kind
        self.path = path
    }

    static func openlist(path: String) -> DownloadSourceRef {
        DownloadSourceRef(kind: .openlist, path: path)
    }
}

struct ExternalSubtitleInputPayload: Codable, Equatable, Hashable, Sendable {
    let language: String
    let `extension`: String?
    let originalFilename: String?
    let sourceRef: DownloadSourceRef?
    let sourceUrl: String?
    let sourceHeaders: [String: String]?

    init(
        language: String,
        extension: String? = nil,
        originalFilename: String? = nil,
        sourceRef: DownloadSourceRef? = nil,
        sourceUrl: String? = nil,
        sourceHeaders: [String: String]? = nil
    ) {
        self.language = language
        self.extension = `extension`
        self.originalFilename = originalFilename
        self.sourceRef = sourceRef
        self.sourceUrl = sourceUrl
        self.sourceHeaders = sourceHeaders
    }

    private enum CodingKeys: String, CodingKey {
        case language, `extension`, originalFilename, sourceRef, sourceUrl, sourceHeaders
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(language, forKey: .language)
        if let ext = `extension`?.trimmingCharacters(in: .whitespacesAndNewlines), !ext.isEmpty {
            try container.encode(ext, forKey: .extension)
        }
        if let originalFilename {
            try container.encode(originalFilename, forKey: .originalFilename)
        }
        if let sourceRef {
            try container.encode(sourceRef, forKey: .sourceRef)
        }
        if let sourceUrl = sourceUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !sourceUrl.isEmpty {
            try container.encode(sourceUrl, forKey: .sourceUrl)
        }
        if let sourceHeaders, !sourceHeaders.isEmpty {
            try container.encode(sourceHeaders, forKey: .sourceHeaders)
        }
    }
}

// MARK: - Download DTOs

struct DownloadDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let requestId: Int?
    let requestItemId: Int?
    let mediaType: CatalogMediaType
    let imdbId: String
    let title: String
    let seasonKey: Int
    let episodeKey: Int
    var status: DownloadStatus
    let aria2Gid: String?
    let sourceUrlRedacted: String?
    let sourceFingerprint: [String: JSONValue]?
    let sourceProvider: DownloadSourceProvider
    let fileRole: DownloadFileRole
    let destinationRoot: String
    let destinationBaseDir: String?
    let destinationPath: String
    let stagingDir: String
    let collisionPolicy: CollisionPolicy
    let jellyfinNaming: Bool
    let expectedBytes: Int64?
    var downloadedBytes: Int64
    var totalBytes: Int64
    var speedBytes: Int64
    var etaSeconds: Double?
    let errorMessage: String?
    let createdBy: Int?
    let createdAt: Int64
    var updatedAt: Int64
    let completedAt: Int64?

    init(
        id: Int,
        requestId: Int?,
        requestItemId: Int?,
        mediaType: CatalogMediaType,
        imdbId: String,
        title: String,
        seasonKey: Int,
        episodeKey: Int,
        status: DownloadStatus,
        aria2Gid: String?,
        sourceUrlRedacted: String?,
        sourceFingerprint: [String: JSONValue]?,
        destinationRoot: String,
        destinationBaseDir: String? = nil,
        destinationPath: String,
        stagingDir: String,
        collisionPolicy: CollisionPolicy,
        jellyfinNaming: Bool,
        expectedBytes: Int64?,
        downloadedBytes: Int64,
        totalBytes: Int64,
        speedBytes: Int64,
        etaSeconds: Double?,
        errorMessage: String?,
        createdBy: Int?,
        createdAt: Int64,
        updatedAt: Int64,
        completedAt: Int64?,
        sourceProvider: DownloadSourceProvider = .aiostreams,
        fileRole: DownloadFileRole = .video
    ) {
        self.id = id
        self.requestId = requestId
        self.requestItemId = requestItemId
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.title = title
        self.seasonKey = seasonKey
        self.episodeKey = episodeKey
        self.status = status
        self.aria2Gid = aria2Gid
        self.sourceUrlRedacted = sourceUrlRedacted
        self.sourceFingerprint = sourceFingerprint
        self.sourceProvider = sourceProvider
        self.fileRole = fileRole
        self.destinationRoot = destinationRoot
        self.destinationBaseDir = destinationBaseDir
        self.destinationPath = destinationPath
        self.stagingDir = stagingDir
        self.collisionPolicy = collisionPolicy
        self.jellyfinNaming = jellyfinNaming
        self.expectedBytes = expectedBytes
        self.downloadedBytes = downloadedBytes
        self.totalBytes = totalBytes
        self.speedBytes = speedBytes
        self.etaSeconds = etaSeconds
        self.errorMessage = errorMessage
        self.createdBy = createdBy
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, requestId, requestItemId, mediaType, imdbId, title
        case seasonKey, episodeKey, status, aria2Gid, sourceUrlRedacted
        case sourceFingerprint, sourceProvider, fileRole
        case destinationRoot, destinationBaseDir, destinationPath
        case stagingDir, collisionPolicy, jellyfinNaming, expectedBytes
        case downloadedBytes, totalBytes, speedBytes, etaSeconds
        case errorMessage, createdBy, createdAt, updatedAt, completedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        requestId = try container.decodeIfPresent(Int.self, forKey: .requestId)
        requestItemId = try container.decodeIfPresent(Int.self, forKey: .requestItemId)
        mediaType = try container.decode(CatalogMediaType.self, forKey: .mediaType)
        imdbId = try container.decode(String.self, forKey: .imdbId)
        title = try container.decode(String.self, forKey: .title)
        seasonKey = (try? container.decodeIfPresent(Int.self, forKey: .seasonKey)) ?? -1
        episodeKey = (try? container.decodeIfPresent(Int.self, forKey: .episodeKey)) ?? -1
        status = try container.decode(DownloadStatus.self, forKey: .status)
        aria2Gid = try container.decodeIfPresent(String.self, forKey: .aria2Gid)
        sourceUrlRedacted = try container.decodeIfPresent(String.self, forKey: .sourceUrlRedacted)
        sourceFingerprint = try? container.decodeIfPresent([String: JSONValue].self, forKey: .sourceFingerprint)
        sourceProvider = (try? container.decodeIfPresent(DownloadSourceProvider.self, forKey: .sourceProvider)) ?? .aiostreams
        fileRole = (try? container.decodeIfPresent(DownloadFileRole.self, forKey: .fileRole)) ?? .video
        destinationRoot = (try? container.decodeIfPresent(String.self, forKey: .destinationRoot)) ?? ""
        destinationBaseDir = try container.decodeIfPresent(String.self, forKey: .destinationBaseDir)
        destinationPath = (try? container.decodeIfPresent(String.self, forKey: .destinationPath)) ?? ""
        stagingDir = (try? container.decodeIfPresent(String.self, forKey: .stagingDir)) ?? ""
        collisionPolicy = (try? container.decodeIfPresent(CollisionPolicy.self, forKey: .collisionPolicy)) ?? .error
        jellyfinNaming = (try? container.decodeIfPresent(Bool.self, forKey: .jellyfinNaming)) ?? true
        expectedBytes = try container.decodeIfPresent(Int64.self, forKey: .expectedBytes)
        downloadedBytes = (try? container.decodeIfPresent(Int64.self, forKey: .downloadedBytes)) ?? 0
        totalBytes = (try? container.decodeIfPresent(Int64.self, forKey: .totalBytes)) ?? 0
        speedBytes = (try? container.decodeIfPresent(Int64.self, forKey: .speedBytes)) ?? 0
        etaSeconds = try container.decodeIfPresent(Double.self, forKey: .etaSeconds)
        errorMessage = try container.decodeIfPresent(String.self, forKey: .errorMessage)
        createdBy = try container.decodeIfPresent(Int.self, forKey: .createdBy)
        createdAt = (try? container.decodeIfPresent(Int64.self, forKey: .createdAt)) ?? 0
        updatedAt = (try? container.decodeIfPresent(Int64.self, forKey: .updatedAt)) ?? 0
        completedAt = try container.decodeIfPresent(Int64.self, forKey: .completedAt)
    }
}

struct DownloadsListResponse: Codable, Equatable, Sendable {
    let downloads: [DownloadDTO]
    let pagination: PaginationMeta?
}

struct DownloadResponse: Codable, Equatable, Sendable {
    let download: DownloadDTO
    let request: RequestDTO?
    let subtitleWarnings: [SubtitleWarningDTO]?

    init(
        download: DownloadDTO,
        request: RequestDTO? = nil,
        subtitleWarnings: [SubtitleWarningDTO]? = nil
    ) {
        self.download = download
        self.request = request
        self.subtitleWarnings = subtitleWarnings
    }
}

struct BatchDownloadResponse: Codable, Equatable, Sendable {
    let downloads: [DownloadDTO]
    let requests: [RequestDTO]?
    let subtitleWarnings: [SubtitleWarningDTO]?

    init(
        downloads: [DownloadDTO],
        requests: [RequestDTO]? = nil,
        subtitleWarnings: [SubtitleWarningDTO]? = nil
    ) {
        self.downloads = downloads
        self.requests = requests
        self.subtitleWarnings = subtitleWarnings
    }
}

// MARK: - Enqueue & Retry Payloads

struct EnqueueDownloadPayload: Encodable, Equatable, Sendable {
    let requestId: Int?
    let requestItemId: Int?
    let mediaType: CatalogMediaType
    let imdbId: String
    let title: String
    let year: String?
    let posterUrl: String?
    let season: Int?
    let episode: Int?
    let episodeTitle: String?
    let sourceUrl: String?
    let sourceRef: DownloadSourceRef?
    let sourceProvider: DownloadSourceProvider?
    let fileRole: DownloadFileRole?
    let skipRedirectResolve: Bool?
    let splitOverride: Int?
    let sourceHeaders: [String: String]?
    let sourceFingerprint: [String: JSONValue]?
    let destinationBaseDir: String
    let originalFilename: String?
    let `extension`: String?
    let useJellyfinNaming: Bool?
    let smartNaming: Bool?
    let collisionPolicy: CollisionPolicy?
    let expectedBytes: Int64?
    let subtitles: [SubtitleSelectionInput]?
    let externalSubtitles: [ExternalSubtitleInputPayload]?

    init(
        requestId: Int?,
        requestItemId: Int?,
        mediaType: CatalogMediaType,
        imdbId: String,
        title: String,
        year: String?,
        posterUrl: String? = nil,
        season: Int?,
        episode: Int?,
        episodeTitle: String?,
        sourceUrl: String? = nil,
        sourceHeaders: [String: String]?,
        sourceFingerprint: [String: JSONValue]?,
        destinationBaseDir: String,
        originalFilename: String?,
        extension: String?,
        useJellyfinNaming: Bool?,
        smartNaming: Bool?,
        collisionPolicy: CollisionPolicy?,
        expectedBytes: Int64?,
        subtitles: [SubtitleSelectionInput]? = nil,
        sourceRef: DownloadSourceRef? = nil,
        sourceProvider: DownloadSourceProvider? = nil,
        fileRole: DownloadFileRole? = nil,
        skipRedirectResolve: Bool? = nil,
        splitOverride: Int? = nil,
        externalSubtitles: [ExternalSubtitleInputPayload]? = nil
    ) {
        self.requestId = requestId
        self.requestItemId = requestItemId
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.title = title
        self.year = year
        self.posterUrl = posterUrl
        self.season = season
        self.episode = episode
        self.episodeTitle = episodeTitle
        self.sourceUrl = sourceUrl
        self.sourceRef = sourceRef
        self.sourceProvider = sourceProvider
        self.fileRole = fileRole
        self.skipRedirectResolve = skipRedirectResolve
        self.splitOverride = splitOverride
        self.sourceHeaders = sourceHeaders
        self.sourceFingerprint = sourceFingerprint
        self.destinationBaseDir = destinationBaseDir
        self.originalFilename = originalFilename
        self.extension = `extension`
        self.useJellyfinNaming = useJellyfinNaming
        self.smartNaming = smartNaming
        self.collisionPolicy = collisionPolicy
        self.expectedBytes = expectedBytes
        self.subtitles = subtitles
        self.externalSubtitles = externalSubtitles
    }

    private enum CodingKeys: String, CodingKey {
        case requestId, requestItemId, mediaType, imdbId, title, year, posterUrl
        case season, episode, episodeTitle, sourceUrl, sourceRef, sourceProvider
        case fileRole, skipRedirectResolve, splitOverride
        case sourceHeaders, sourceFingerprint
        case destinationBaseDir, originalFilename, `extension`
        case useJellyfinNaming, smartNaming, collisionPolicy, expectedBytes
        case subtitles, externalSubtitles
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let requestId { try container.encode(requestId, forKey: .requestId) }
        if let requestItemId { try container.encode(requestItemId, forKey: .requestItemId) }
        try container.encode(mediaType, forKey: .mediaType)
        try container.encode(imdbId, forKey: .imdbId)
        try container.encode(title, forKey: .title)
        if let year { try container.encode(year, forKey: .year) }
        if let posterUrl = posterUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !posterUrl.isEmpty {
            try container.encode(posterUrl, forKey: .posterUrl)
        }
        if let season { try container.encode(season, forKey: .season) }
        if let episode { try container.encode(episode, forKey: .episode) }
        if let episodeTitle { try container.encode(episodeTitle, forKey: .episodeTitle) }
        if let sourceUrl = sourceUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !sourceUrl.isEmpty {
            try container.encode(sourceUrl, forKey: .sourceUrl)
        }
        if let sourceRef { try container.encode(sourceRef, forKey: .sourceRef) }
        if let sourceProvider { try container.encode(sourceProvider, forKey: .sourceProvider) }
        if let fileRole { try container.encode(fileRole, forKey: .fileRole) }
        if let skipRedirectResolve { try container.encode(skipRedirectResolve, forKey: .skipRedirectResolve) }
        if let splitOverride { try container.encode(splitOverride, forKey: .splitOverride) }
        if let sourceHeaders { try container.encode(sourceHeaders, forKey: .sourceHeaders) }
        if let sourceFingerprint { try container.encode(sourceFingerprint, forKey: .sourceFingerprint) }
        try container.encode(destinationBaseDir, forKey: .destinationBaseDir)
        if let originalFilename { try container.encode(originalFilename, forKey: .originalFilename) }
        if let ext = `extension` { try container.encode(ext, forKey: .extension) }
        if let useJellyfinNaming { try container.encode(useJellyfinNaming, forKey: .useJellyfinNaming) }
        if let smartNaming { try container.encode(smartNaming, forKey: .smartNaming) }
        if let collisionPolicy { try container.encode(collisionPolicy, forKey: .collisionPolicy) }
        if let expectedBytes, expectedBytes > 0 { try container.encode(expectedBytes, forKey: .expectedBytes) }
        if fileRole != .uncategorized {
            if let subtitles, !subtitles.isEmpty { try container.encode(subtitles, forKey: .subtitles) }
            if let externalSubtitles, !externalSubtitles.isEmpty {
                try container.encode(externalSubtitles, forKey: .externalSubtitles)
            }
        }
    }
}

struct BatchEnqueueDownloadPayload: Encodable, Equatable, Sendable {
    let items: [EnqueueDownloadPayload]
}

struct RetryDownloadPayload: Encodable, Equatable, Sendable {
    let url: String?
    let headers: [String: String]?
    let expectedBytes: Int64?
    let collisionPolicy: CollisionPolicy?
    let sourceFingerprint: [String: JSONValue]?
    let skipRedirectResolve: Bool?
    let splitOverride: Int?

    init(
        url: String? = nil,
        headers: [String: String]? = nil,
        expectedBytes: Int64? = nil,
        collisionPolicy: CollisionPolicy? = nil,
        sourceFingerprint: [String: JSONValue]? = nil,
        skipRedirectResolve: Bool? = nil,
        splitOverride: Int? = nil
    ) {
        self.url = url
        self.headers = headers
        self.expectedBytes = expectedBytes
        self.collisionPolicy = collisionPolicy
        self.sourceFingerprint = sourceFingerprint
        self.skipRedirectResolve = skipRedirectResolve
        self.splitOverride = splitOverride
    }

    private enum CodingKeys: String, CodingKey {
        case url, headers, expectedBytes, collisionPolicy, sourceFingerprint
        case skipRedirectResolve, splitOverride
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let url = url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty {
            try container.encode(url, forKey: .url)
        }
        if let headers { try container.encode(headers, forKey: .headers) }
        if let expectedBytes, expectedBytes > 0 { try container.encode(expectedBytes, forKey: .expectedBytes) }
        if let collisionPolicy { try container.encode(collisionPolicy, forKey: .collisionPolicy) }
        if let sourceFingerprint { try container.encode(sourceFingerprint, forKey: .sourceFingerprint) }
        if let skipRedirectResolve { try container.encode(skipRedirectResolve, forKey: .skipRedirectResolve) }
        if let splitOverride { try container.encode(splitOverride, forKey: .splitOverride) }
    }
}

// MARK: - SSE Progress Payload

struct DownloadProgressSSEPayload: Decodable, Equatable, Sendable {
    let downloadId: Int
    let requestId: Int?
    let requestItemId: Int?
    let downloadedBytes: Int64
    let totalBytes: Int64
    let speedBytes: Int64
    let etaSeconds: Double?
}

// MARK: - Fulfillment Conflict Discrimination & Idempotency Tracker

enum FulfillConflictKind: Equatable, Sendable {
    case idempotencyConflict(message: String)
    case destinationExists(message: String)
    case versionConflict(message: String)
    case transitionConflict(message: String)

    var message: String {
        switch self {
        case .idempotencyConflict(let message),
             .destinationExists(let message),
             .versionConflict(let message),
             .transitionConflict(let message):
            message
        }
    }

    static func classify(_ error: Error) -> FulfillConflictKind? {
        guard let apiError = error as? APIError,
              case .http(let statusCode, let message, let code, _, _) = apiError,
              statusCode == 409 else {
            return nil
        }
        switch code {
        case "IDEMPOTENCY_CONFLICT":
            return .idempotencyConflict(message: message)
        case "DESTINATION_EXISTS":
            return .destinationExists(message: message)
        case "VERSION_CONFLICT":
            return .versionConflict(message: message)
        default:
            return .transitionConflict(message: message)
        }
    }
}

struct FulfillDownloadIdempotencyTracker: Sendable {
    private var activeSignature: String?
    private var activeKey: String?

    mutating func key(for requestID: Int, payload: FulfillRequestPayload) -> String {
        let signature = Self.signature(requestID: requestID, payload: payload)
        if activeSignature == signature, let activeKey {
            return activeKey
        }
        let fresh = "fulfill-\(UUID().uuidString.lowercased())"
        activeSignature = signature
        activeKey = fresh
        return fresh
    }

    mutating func finish(with error: Error?) {
        guard let error else {
            reset()
            return
        }
        if let apiError = error as? APIError, apiError.isTransientOfflineOrServerError {
            // Preserve the key so retrying the identical payload after a timeout/5xx is deduplicated.
            return
        }
        // Reset on 4xx / IDEMPOTENCY_CONFLICT / VERSION_CONFLICT / DESTINATION_EXISTS.
        reset()
    }

    mutating func reset() {
        activeSignature = nil
        activeKey = nil
    }

    private static func signature(requestID: Int, payload: FulfillRequestPayload) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payloadData = (try? encoder.encode(payload)) ?? Data()
        let digest = SHA256.hash(data: payloadData)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(requestID):\(hex)"
    }
}

enum DownloadsSubmissionError: Error, Equatable, LocalizedError, Sendable {
    case alreadySubmitting
    case sessionUnavailable

    var errorDescription: String? {
        switch self {
        case .alreadySubmitting:
            "A download submission is already in flight."
        case .sessionUnavailable:
            "Session unavailable. Please sign in again."
        }
    }
}

// MARK: - Pure Download Helpers

enum DownloadUtils: Sendable {
    static let activeStatusQuery = "queued,downloading,paused,validating,moving"
    static let historyStatusQuery = "completed,failed,cancelled"
    static let defaultHistoryPageSize = 20
    static let activeListLimit = 500

    static func computePercent(for download: DownloadDTO) -> Int {
        if download.status == .completed {
            return 100
        }
        let denominator: Int64 = download.totalBytes > 0 ? download.totalBytes : (download.expectedBytes ?? 0)
        guard denominator > 0 else { return 0 }
        let ratio = (Double(download.downloadedBytes) / Double(denominator)) * 100.0
        return max(0, min(100, Int(ratio.rounded())))
    }

    static func statusTelemetry(for download: DownloadDTO) -> String {
        switch download.status {
        case .queued:
            return "Queuing…"
        case .downloading:
            var parts: [String] = []
            if let speed = WatchFormatting.speed(Double(download.speedBytes)) {
                parts.append(speed)
            }
            if let eta = WatchFormatting.eta(download.etaSeconds) {
                parts.append(eta)
            }
            return parts.isEmpty ? "Downloading…" : parts.joined(separator: " · ")
        case .validating:
            return "Validating media container…"
        case .moving:
            return "Moving atomically to library…"
        default:
            return download.status.displayLabel
        }
    }

    static func patchProgress(
        _ payload: DownloadProgressSSEPayload,
        in downloads: [DownloadDTO],
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> (downloads: [DownloadDTO], matched: Bool) {
        var matched = false
        let updated = downloads.map { item -> DownloadDTO in
            guard item.id == payload.downloadId else { return item }
            matched = true
            var copy = item
            if copy.status == .queued {
                copy.status = .downloading
            }
            copy.downloadedBytes = payload.downloadedBytes
            if payload.totalBytes > 0 {
                copy.totalBytes = payload.totalBytes
            }
            copy.speedBytes = payload.speedBytes
            copy.etaSeconds = payload.etaSeconds
            copy.updatedAt = nowMs
            return copy
        }
        return (updated, matched)
    }

    static func upsertDownload(
        _ updated: DownloadDTO,
        into list: [DownloadDTO]
    ) -> [DownloadDTO] {
        var next = list
        if let index = next.firstIndex(where: { $0.id == updated.id }) {
            next[index] = updated
        } else {
            next.insert(updated, at: 0)
        }
        return next
    }

    static func mergeHistoryPaginated(
        existing: [DownloadDTO],
        incoming: [DownloadDTO]
    ) -> [DownloadDTO] {
        var byID: [Int: DownloadDTO] = [:]
        for item in existing {
            byID[item.id] = item
        }
        for item in incoming {
            byID[item.id] = item
        }
        return byID.values.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.id > rhs.id
        }
    }
}
