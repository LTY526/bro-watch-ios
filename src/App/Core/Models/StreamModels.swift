import Foundation

// MARK: - Stream & Batch Match Enums

enum CacheStatus: Equatable, Hashable, Sendable, Codable {
    case cached
    case uncached
    case unknown
    case other(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "cached": self = .cached
        case "uncached": self = .uncached
        case "unknown": self = .unknown
        default: self = .other(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .cached: "cached"
        case .uncached: "uncached"
        case .unknown: "unknown"
        case .other(let value): value
        }
    }

    var displayBadge: String {
        switch self {
        case .cached: "CACHED"
        case .uncached: "UNCACHED"
        case .unknown: "UNKNOWN"
        case .other(let value): value.uppercased()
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

enum UnsupportedReason: Equatable, Hashable, Sendable, Codable {
    case infoHash
    case nzb
    case youtube
    case external
    case archive
    case errorRow
    case invalidURL
    case unknown(String)

    init(rawValue: String) {
        switch rawValue {
        case "infoHash": self = .infoHash
        case "nzb": self = .nzb
        case "youtube": self = .youtube
        case "external": self = .external
        case "archive": self = .archive
        case "error_row": self = .errorRow
        case "invalid_url": self = .invalidURL
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .infoHash: "infoHash"
        case .nzb: "nzb"
        case .youtube: "youtube"
        case .external: "external"
        case .archive: "archive"
        case .errorRow: "error_row"
        case .invalidURL: "invalid_url"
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

enum BatchConfidence: Equatable, Hashable, Sendable, Codable {
    case high
    case medium
    case none
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "high": self = .high
        case "medium": self = .medium
        case "none": self = .none
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .high: "high"
        case .medium: "medium"
        case .none: "none"
        case .unknown(let value): value
        }
    }

    var displayBadge: String {
        switch self {
        case .high: "HIGH"
        case .medium: "MEDIUM"
        case .none: "NONE"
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

// MARK: - Stream DTOs

struct SourceFingerprint: Codable, Equatable, Hashable, Sendable {
    let releaseGroup: String?
    let resolution: String?
    let codec: String?
    let hdr: [String]
    let audio: [String]
    let sizeBytes: Int64?
    let bingeGroup: String?
    let filename: String?
    let cacheStatus: CacheStatus?

    init(
        releaseGroup: String? = nil,
        resolution: String? = nil,
        codec: String? = nil,
        hdr: [String] = [],
        audio: [String] = [],
        sizeBytes: Int64? = nil,
        bingeGroup: String? = nil,
        filename: String? = nil,
        cacheStatus: CacheStatus? = nil
    ) {
        self.releaseGroup = releaseGroup
        self.resolution = resolution
        self.codec = codec
        self.hdr = hdr
        self.audio = audio
        self.sizeBytes = sizeBytes
        self.bingeGroup = bingeGroup
        self.filename = filename
        self.cacheStatus = cacheStatus
    }

    private enum CodingKeys: String, CodingKey {
        case releaseGroup, resolution, codec, hdr, audio, sizeBytes, bingeGroup, filename, cacheStatus
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        releaseGroup = try container.decodeIfPresent(String.self, forKey: .releaseGroup)
        resolution = try container.decodeIfPresent(String.self, forKey: .resolution)
        codec = try container.decodeIfPresent(String.self, forKey: .codec)
        hdr = (try? container.decodeIfPresent([String].self, forKey: .hdr)) ?? []
        audio = (try? container.decodeIfPresent([String].self, forKey: .audio)) ?? []
        sizeBytes = try container.decodeIfPresent(Int64.self, forKey: .sizeBytes)
        bingeGroup = try container.decodeIfPresent(String.self, forKey: .bingeGroup)
        filename = try container.decodeIfPresent(String.self, forKey: .filename)
        cacheStatus = try container.decodeIfPresent(CacheStatus.self, forKey: .cacheStatus)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(releaseGroup, forKey: .releaseGroup)
        try container.encode(resolution, forKey: .resolution)
        try container.encode(codec, forKey: .codec)
        try container.encode(hdr, forKey: .hdr)
        try container.encode(audio, forKey: .audio)
        try container.encode(sizeBytes, forKey: .sizeBytes)
        try container.encode(bingeGroup, forKey: .bingeGroup)
        try container.encode(filename, forKey: .filename)
        if let cacheStatus {
            switch cacheStatus {
            case .cached, .uncached, .unknown:
                try container.encode(cacheStatus, forKey: .cacheStatus)
            case .other:
                break
            }
        }
    }

    var asJSONObject: [String: JSONValue] {
        var dict: [String: JSONValue] = [
            "releaseGroup": releaseGroup.map(JSONValue.string) ?? .null,
            "resolution": resolution.map(JSONValue.string) ?? .null,
            "codec": codec.map(JSONValue.string) ?? .null,
            "hdr": .array(hdr.map(JSONValue.string)),
            "audio": .array(audio.map(JSONValue.string)),
            "sizeBytes": sizeBytes.map(JSONValue.int) ?? .null,
            "bingeGroup": bingeGroup.map(JSONValue.string) ?? .null,
            "filename": filename.map(JSONValue.string) ?? .null,
        ]
        if let cacheStatus {
            dict["cacheStatus"] = .string(cacheStatus.rawValue)
        }
        return dict
    }
}

struct ParsedStreamDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let playable: Bool
    let unsupportedReason: UnsupportedReason?
    let url: String?
    let proxyHeaders: [String: String]?
    let rejectedHeaders: [String]
    let filename: String?
    let sizeBytes: Int64?
    let resolution: String?
    let codec: String?
    let hdr: [String]
    let audio: [String]
    let audioChannels: [String]
    let languages: [String]
    let subtitles: [String]
    let releaseGroup: String?
    let bingeGroup: String?
    let cacheStatus: CacheStatus
    let addonName: String?
    let rawName: String
    let rawDescription: String
    let sourceFingerprint: SourceFingerprint

    init(
        id: String,
        playable: Bool,
        unsupportedReason: UnsupportedReason? = nil,
        url: String? = nil,
        proxyHeaders: [String: String]? = nil,
        rejectedHeaders: [String] = [],
        filename: String? = nil,
        sizeBytes: Int64? = nil,
        resolution: String? = nil,
        codec: String? = nil,
        hdr: [String] = [],
        audio: [String] = [],
        audioChannels: [String] = [],
        languages: [String] = [],
        subtitles: [String] = [],
        releaseGroup: String? = nil,
        bingeGroup: String? = nil,
        cacheStatus: CacheStatus = .unknown,
        addonName: String? = nil,
        rawName: String = "",
        rawDescription: String = "",
        sourceFingerprint: SourceFingerprint = SourceFingerprint()
    ) {
        self.id = id
        self.playable = playable
        self.unsupportedReason = unsupportedReason
        self.url = url
        self.proxyHeaders = proxyHeaders
        self.rejectedHeaders = rejectedHeaders
        self.filename = filename
        self.sizeBytes = sizeBytes
        self.resolution = resolution
        self.codec = codec
        self.hdr = hdr
        self.audio = audio
        self.audioChannels = audioChannels
        self.languages = languages
        self.subtitles = subtitles
        self.releaseGroup = releaseGroup
        self.bingeGroup = bingeGroup
        self.cacheStatus = cacheStatus
        self.addonName = addonName
        self.rawName = rawName
        self.rawDescription = rawDescription
        self.sourceFingerprint = sourceFingerprint
    }

    private enum CodingKeys: String, CodingKey {
        case id, playable, unsupportedReason, url, proxyHeaders, rejectedHeaders
        case filename, sizeBytes, resolution, codec, hdr, audio, audioChannels
        case languages, subtitles, releaseGroup, bingeGroup, cacheStatus, addonName
        case rawName, rawDescription, sourceFingerprint
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        playable = try container.decode(Bool.self, forKey: .playable)
        unsupportedReason = try container.decodeIfPresent(UnsupportedReason.self, forKey: .unsupportedReason)
        url = try container.decodeIfPresent(String.self, forKey: .url)
        proxyHeaders = try container.decodeIfPresent([String: String].self, forKey: .proxyHeaders)
        rejectedHeaders = (try? container.decodeIfPresent([String].self, forKey: .rejectedHeaders)) ?? []
        filename = try container.decodeIfPresent(String.self, forKey: .filename)
        sizeBytes = try container.decodeIfPresent(Int64.self, forKey: .sizeBytes)
        resolution = try container.decodeIfPresent(String.self, forKey: .resolution)
        codec = try container.decodeIfPresent(String.self, forKey: .codec)
        hdr = (try? container.decodeIfPresent([String].self, forKey: .hdr)) ?? []
        audio = (try? container.decodeIfPresent([String].self, forKey: .audio)) ?? []
        audioChannels = (try? container.decodeIfPresent([String].self, forKey: .audioChannels)) ?? []
        languages = (try? container.decodeIfPresent([String].self, forKey: .languages)) ?? []
        subtitles = (try? container.decodeIfPresent([String].self, forKey: .subtitles)) ?? []
        releaseGroup = try container.decodeIfPresent(String.self, forKey: .releaseGroup)
        bingeGroup = try container.decodeIfPresent(String.self, forKey: .bingeGroup)
        cacheStatus = (try? container.decodeIfPresent(CacheStatus.self, forKey: .cacheStatus)) ?? .unknown
        addonName = try container.decodeIfPresent(String.self, forKey: .addonName)
        rawName = (try? container.decodeIfPresent(String.self, forKey: .rawName)) ?? ""
        rawDescription = (try? container.decodeIfPresent(String.self, forKey: .rawDescription)) ?? ""
        sourceFingerprint = (try? container.decodeIfPresent(SourceFingerprint.self, forKey: .sourceFingerprint)) ?? SourceFingerprint()
    }
}

struct StreamsResponse: Codable, Equatable, Sendable {
    let type: CatalogMediaType
    let id: String
    let streams: [ParsedStreamDTO]
}

struct BatchMatchRequestPayload: Encodable, Equatable, Sendable {
    let imdbId: String
    let season: Int
    let anchorEpisode: Int
    let anchorFingerprint: SourceFingerprint
    let anchorBingeGroup: String?
    let targetEpisodes: [Int]
    let preferCached: Bool?

    private enum CodingKeys: String, CodingKey {
        case imdbId, season, anchorEpisode, anchorFingerprint, anchorBingeGroup, targetEpisodes, preferCached
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(imdbId, forKey: .imdbId)
        try container.encode(season, forKey: .season)
        try container.encode(anchorEpisode, forKey: .anchorEpisode)
        try container.encode(anchorFingerprint, forKey: .anchorFingerprint)
        if let anchorBingeGroup {
            try container.encode(anchorBingeGroup, forKey: .anchorBingeGroup)
        }
        try container.encode(targetEpisodes, forKey: .targetEpisodes)
        if let preferCached {
            try container.encode(preferCached, forKey: .preferCached)
        }
    }
}

struct BatchMatchEpisodeResult: Codable, Equatable, Sendable {
    let episode: Int
    let confidence: BatchConfidence
    let matchedStream: ParsedStreamDTO?
    let alternatives: [ParsedStreamDTO]
    let error: String?

    init(
        episode: Int,
        confidence: BatchConfidence,
        matchedStream: ParsedStreamDTO?,
        alternatives: [ParsedStreamDTO],
        error: String? = nil
    ) {
        self.episode = episode
        self.confidence = confidence
        self.matchedStream = matchedStream
        self.alternatives = alternatives
        self.error = error
    }

    private enum CodingKeys: String, CodingKey {
        case episode, confidence, matchedStream, alternatives, error
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        episode = try container.decode(Int.self, forKey: .episode)
        confidence = try container.decode(BatchConfidence.self, forKey: .confidence)
        matchedStream = try container.decodeIfPresent(ParsedStreamDTO.self, forKey: .matchedStream)
        alternatives = (try? container.decodeIfPresent([ParsedStreamDTO].self, forKey: .alternatives)) ?? []
        error = try container.decodeIfPresent(String.self, forKey: .error)
    }
}

struct BatchMatchResponse: Codable, Equatable, Sendable {
    let results: [BatchMatchEpisodeResult]
}

// MARK: - Request Fulfillment with Download Payloads

enum FulfillAction: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case download
    case external
    case decline
    case pending

    var displayLabel: String {
        switch self {
        case .download: "Download"
        case .external: "External"
        case .decline: "Decline"
        case .pending: "Keep Pending"
        }
    }
}

struct FulfillStreamPayload: Codable, Equatable, Hashable, Sendable {
    let url: String?
    let sourceRef: DownloadSourceRef?
    let sourceProvider: DownloadSourceProvider?
    let skipRedirectResolve: Bool?
    let splitOverride: Int?
    let headers: [String: String]?
    let sourceName: String?
    let expectedBytes: Int64?
    let fingerprint: [String: JSONValue]?
    let originalFilename: String?
    let `extension`: String?

    init(
        url: String? = nil,
        headers: [String: String]? = nil,
        sourceName: String? = nil,
        expectedBytes: Int64? = nil,
        fingerprint: [String: JSONValue]? = nil,
        originalFilename: String? = nil,
        extension: String? = nil,
        sourceRef: DownloadSourceRef? = nil,
        sourceProvider: DownloadSourceProvider? = nil,
        skipRedirectResolve: Bool? = nil,
        splitOverride: Int? = nil
    ) {
        self.url = url
        self.sourceRef = sourceRef
        self.sourceProvider = sourceProvider
        self.skipRedirectResolve = skipRedirectResolve
        self.splitOverride = splitOverride
        self.headers = headers
        self.sourceName = sourceName
        self.expectedBytes = expectedBytes
        self.fingerprint = fingerprint
        self.originalFilename = originalFilename
        self.extension = `extension`
    }

    private enum CodingKeys: String, CodingKey {
        case url, sourceRef, sourceProvider, skipRedirectResolve, splitOverride
        case headers, sourceName, expectedBytes, fingerprint, originalFilename
        case `extension`
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let url = url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty {
            try container.encode(url, forKey: .url)
        }
        if let sourceRef {
            try container.encode(sourceRef, forKey: .sourceRef)
        }
        if let sourceProvider {
            try container.encode(sourceProvider, forKey: .sourceProvider)
        }
        if let skipRedirectResolve {
            try container.encode(skipRedirectResolve, forKey: .skipRedirectResolve)
        }
        if let splitOverride {
            try container.encode(splitOverride, forKey: .splitOverride)
        }
        if let headers {
            try container.encode(headers, forKey: .headers)
        }
        if let sourceName {
            try container.encode(sourceName, forKey: .sourceName)
        }
        if let expectedBytes, expectedBytes > 0 {
            try container.encode(expectedBytes, forKey: .expectedBytes)
        }
        if let fingerprint {
            try container.encode(fingerprint, forKey: .fingerprint)
        }
        if let originalFilename {
            try container.encode(originalFilename, forKey: .originalFilename)
        }
        if let ext = `extension` {
            try container.encode(ext, forKey: .extension)
        }
    }
}

struct FulfillDestinationPayload: Codable, Equatable, Hashable, Sendable {
    let dir: String
    let useJellyfinNaming: Bool?
    let smartNaming: Bool?
    let collisionPolicy: CollisionPolicy?

    init(
        dir: String,
        useJellyfinNaming: Bool? = nil,
        smartNaming: Bool? = nil,
        collisionPolicy: CollisionPolicy? = nil
    ) {
        self.dir = dir
        self.useJellyfinNaming = useJellyfinNaming
        self.smartNaming = smartNaming
        self.collisionPolicy = collisionPolicy
    }

    private enum CodingKeys: String, CodingKey {
        case dir, useJellyfinNaming, smartNaming, collisionPolicy
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(dir, forKey: .dir)
        if let useJellyfinNaming {
            try container.encode(useJellyfinNaming, forKey: .useJellyfinNaming)
        }
        if let smartNaming {
            try container.encode(smartNaming, forKey: .smartNaming)
        }
        if let collisionPolicy {
            try container.encode(collisionPolicy, forKey: .collisionPolicy)
        }
    }
}

struct FulfillDispositionPayload: Codable, Equatable, Hashable, Sendable {
    let requestItemId: Int
    let action: FulfillAction
    let stream: FulfillStreamPayload?
    let destination: FulfillDestinationPayload?
    let subtitles: [SubtitleSelectionInput]?
    let externalSubtitles: [ExternalSubtitleInputPayload]?
    let note: String?
    let reason: String?

    init(
        requestItemId: Int,
        action: FulfillAction,
        stream: FulfillStreamPayload?,
        destination: FulfillDestinationPayload?,
        subtitles: [SubtitleSelectionInput]? = nil,
        externalSubtitles: [ExternalSubtitleInputPayload]? = nil,
        note: String?,
        reason: String?
    ) {
        self.requestItemId = requestItemId
        self.action = action
        self.stream = stream
        self.destination = destination
        self.subtitles = subtitles
        self.externalSubtitles = externalSubtitles
        self.note = note
        self.reason = reason
    }

    private enum CodingKeys: String, CodingKey {
        case requestItemId, action, stream, destination, subtitles, externalSubtitles, note, reason
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(requestItemId, forKey: .requestItemId)
        try container.encode(action, forKey: .action)
        if let stream {
            try container.encode(stream, forKey: .stream)
        }
        if let destination {
            try container.encode(destination, forKey: .destination)
        }
        if action == .download {
            if let subtitles, !subtitles.isEmpty {
                try container.encode(subtitles, forKey: .subtitles)
            }
            if let externalSubtitles, !externalSubtitles.isEmpty {
                try container.encode(externalSubtitles, forKey: .externalSubtitles)
            }
        }
        if let note {
            try container.encode(note, forKey: .note)
        }
        if let reason {
            try container.encode(reason, forKey: .reason)
        }
    }
}

struct FulfillRequestPayload: Codable, Equatable, Hashable, Sendable {
    let expectedVersion: Int?
    let triggerJellyfinRefresh: Bool?
    let dispositions: [FulfillDispositionPayload]

    private enum CodingKeys: String, CodingKey {
        case expectedVersion, triggerJellyfinRefresh, dispositions
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let expectedVersion {
            try container.encode(expectedVersion, forKey: .expectedVersion)
        }
        if let triggerJellyfinRefresh {
            try container.encode(triggerJellyfinRefresh, forKey: .triggerJellyfinRefresh)
        }
        try container.encode(dispositions, forKey: .dispositions)
    }
}

struct FulfillRequestResponse: Codable, Equatable, Sendable {
    let request: RequestDTO
    let queuedDownloads: [DownloadDTO]
    let subtitleWarnings: [SubtitleWarningDTO]?

    init(
        request: RequestDTO,
        queuedDownloads: [DownloadDTO],
        subtitleWarnings: [SubtitleWarningDTO]? = nil
    ) {
        self.request = request
        self.queuedDownloads = queuedDownloads
        self.subtitleWarnings = subtitleWarnings
    }
}

// MARK: - Source Picker Filtering, Batch Review & Payload Helpers

enum StreamSortOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case addon
    case sizeDesc = "size_desc"
    case sizeAsc = "size_asc"

    var id: String { rawValue }

    var displayLabel: String {
        switch self {
        case .addon: "Addon Order"
        case .sizeDesc: "Size (Largest)"
        case .sizeAsc: "Size (Smallest)"
        }
    }
}

// MARK: - Per-Admin Source Picker Preferences (D06)

enum SourcePickerPreferenceField: Hashable, Sendable {
    case resolution
    case sortOrder
    case cachedOnly
}

struct SourcePickerPreferencesDTO: Codable, Equatable, Sendable {
    let resolution: String
    let sortOrder: StreamSortOrder
    let cachedOnly: Bool
    let isDefault: Bool
    let updatedAt: Int64?

    init(
        resolution: String = "all",
        sortOrder: StreamSortOrder = .addon,
        cachedOnly: Bool = true,
        isDefault: Bool = false,
        updatedAt: Int64? = nil
    ) {
        self.resolution = Self.sanitizeResolution(resolution)
        self.sortOrder = sortOrder
        self.cachedOnly = cachedOnly
        self.isDefault = isDefault
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case resolution, sortOrder, cachedOnly, isDefault, updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawRes = try container.decodeIfPresent(String.self, forKey: .resolution) ?? "all"
        resolution = Self.sanitizeResolution(rawRes)
        if let rawSort = try container.decodeIfPresent(String.self, forKey: .sortOrder),
           let parsedSort = StreamSortOrder(rawValue: rawSort) {
            sortOrder = parsedSort
        } else {
            sortOrder = .addon
        }
        cachedOnly = try container.decodeIfPresent(Bool.self, forKey: .cachedOnly) ?? true
        isDefault = try container.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt)
    }

    static func sanitizeResolution(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed == "all" { return "all" }
        let normalized = SourcePickerUtils.normalizeResolutionTag(trimmed)
        return SourcePickerUtils.resolutionChoices.contains(normalized) ? normalized : "all"
    }
}

struct SourcePickerPreferencesResponse: Codable, Equatable, Sendable {
    let preferences: SourcePickerPreferencesDTO
}

struct UpdateSourcePickerPreferencesPayload: Encodable, Equatable, Sendable {
    let resolution: String
    let sortOrder: StreamSortOrder
    let cachedOnly: Bool

    init(resolution: String, sortOrder: StreamSortOrder, cachedOnly: Bool) {
        self.resolution = SourcePickerPreferencesDTO.sanitizeResolution(resolution)
        self.sortOrder = sortOrder
        self.cachedOnly = cachedOnly
    }
}

struct SourcePickerCachedPreferences: Codable, Equatable, Sendable {
    var resolution: String
    var sortOrder: StreamSortOrder
    var cachedOnly: Bool

    init(resolution: String = "all", sortOrder: StreamSortOrder = .addon, cachedOnly: Bool = true) {
        self.resolution = SourcePickerPreferencesDTO.sanitizeResolution(resolution)
        self.sortOrder = sortOrder
        self.cachedOnly = cachedOnly
    }
}

enum SourcePickerPreferencesCache: Sendable {
    static let keyPrefix = "bro-watch.source-picker-prefs"

    static var defaultStore: UserDefaults {
        if let testStore = ProcessInfo.processInfo.environment["BRO_WATCH_TEST_STORE"],
           !testStore.isEmpty,
           let suite = UserDefaults(suiteName: "bro-watch.test.\(testStore)") {
            return suite
        }
        return .standard
    }

    static func storageKey(serverID: UUID, userID: Int) -> String {
        "\(keyPrefix).\(serverID.uuidString.lowercased()).\(userID)"
    }

    static func load(
        serverID: UUID,
        userID: Int,
        defaults: UserDefaults? = nil
    ) -> SourcePickerCachedPreferences? {
        let store = defaults ?? defaultStore
        let key = storageKey(serverID: serverID, userID: userID)
        guard let data = store.data(forKey: key),
              let decoded = try? JSONDecoder().decode(SourcePickerCachedPreferences.self, from: data) else {
            return nil
        }
        return SourcePickerCachedPreferences(
            resolution: decoded.resolution,
            sortOrder: decoded.sortOrder,
            cachedOnly: decoded.cachedOnly
        )
    }

    static func save(
        _ preferences: SourcePickerCachedPreferences,
        serverID: UUID,
        userID: Int,
        defaults: UserDefaults? = nil
    ) {
        let store = defaults ?? defaultStore
        let sanitized = SourcePickerCachedPreferences(
            resolution: preferences.resolution,
            sortOrder: preferences.sortOrder,
            cachedOnly: preferences.cachedOnly
        )
        let key = storageKey(serverID: serverID, userID: userID)
        if let data = try? JSONEncoder().encode(sanitized) {
            store.set(data, forKey: key)
        }
    }

    static func clear(
        serverID: UUID,
        userID: Int,
        defaults: UserDefaults? = nil
    ) {
        let store = defaults ?? defaultStore
        store.removeObject(forKey: storageKey(serverID: serverID, userID: userID))
    }
}

struct SourcePickerPreferencesCoordinator: Equatable, Sendable {
    private(set) var values: SourcePickerCachedPreferences
    private(set) var editedFields: Set<SourcePickerPreferenceField> = []
    private(set) var hasLocalCache: Bool
    private(set) var hasServerPrefs: Bool = false

    init(
        serverID: UUID? = nil,
        userID: Int? = nil,
        defaults: UserDefaults? = nil
    ) {
        if let serverID, let userID,
           let cached = SourcePickerPreferencesCache.load(serverID: serverID, userID: userID, defaults: defaults) {
            self.values = cached
            self.hasLocalCache = true
        } else {
            self.values = SourcePickerCachedPreferences()
            self.hasLocalCache = false
        }
    }

    mutating func reseed(serverID: UUID, userID: Int?, defaults: UserDefaults? = nil) {
        editedFields.removeAll()
        hasServerPrefs = false
        if let userID,
           let cached = SourcePickerPreferencesCache.load(serverID: serverID, userID: userID, defaults: defaults) {
            values = cached
            hasLocalCache = true
        } else {
            values = SourcePickerCachedPreferences()
            hasLocalCache = false
        }
    }

    @discardableResult
    mutating func recordUserEdit(
        resolution: String? = nil,
        sortOrder: StreamSortOrder? = nil,
        cachedOnly: Bool? = nil,
        serverID: UUID,
        userID: Int?,
        defaults: UserDefaults? = nil
    ) -> UpdateSourcePickerPreferencesPayload {
        if let resolution {
            values.resolution = SourcePickerPreferencesDTO.sanitizeResolution(resolution)
            editedFields.insert(.resolution)
        }
        if let sortOrder {
            values.sortOrder = sortOrder
            editedFields.insert(.sortOrder)
        }
        if let cachedOnly {
            values.cachedOnly = cachedOnly
            editedFields.insert(.cachedOnly)
        }
        if let userID {
            SourcePickerPreferencesCache.save(values, serverID: serverID, userID: userID, defaults: defaults)
            hasLocalCache = true
        }
        return UpdateSourcePickerPreferencesPayload(
            resolution: values.resolution,
            sortOrder: values.sortOrder,
            cachedOnly: values.cachedOnly
        )
    }

    mutating func reconcileServerPreferences(
        _ dto: SourcePickerPreferencesDTO,
        serverID: UUID,
        userID: Int?,
        defaults: UserDefaults? = nil
    ) {
        hasServerPrefs = true
        if !editedFields.contains(.resolution) {
            values.resolution = SourcePickerPreferencesDTO.sanitizeResolution(dto.resolution)
        }
        if !editedFields.contains(.sortOrder) {
            values.sortOrder = dto.sortOrder
        }
        if !editedFields.contains(.cachedOnly) {
            values.cachedOnly = dto.cachedOnly
        }
        if let userID, (!dto.isDefault || !editedFields.isEmpty) {
            SourcePickerPreferencesCache.save(values, serverID: serverID, userID: userID, defaults: defaults)
            hasLocalCache = true
        }
    }

    mutating func applySettingsFallback(cachedOnlyDefault: Bool) {
        guard !hasServerPrefs, !hasLocalCache, !editedFields.contains(.cachedOnly) else {
            return
        }
        values.cachedOnly = cachedOnlyDefault
    }
}

struct StreamFilterCriteria: Equatable, Sendable {
    var resolution: String
    var cachedOnly: Bool
    var playableOnly: Bool
    var query: String
    var sort: StreamSortOrder

    init(
        resolution: String = "all",
        cachedOnly: Bool = true,
        playableOnly: Bool = false,
        query: String = "",
        sort: StreamSortOrder = .addon
    ) {
        self.resolution = resolution
        self.cachedOnly = cachedOnly
        self.playableOnly = playableOnly
        self.query = query
        self.sort = sort
    }
}

struct BatchEpisodeSelection: Equatable, Hashable, Identifiable, Sendable {
    let season: Int
    let episode: Int
    let episodeTitle: String?
    let requestItemId: Int?

    var id: String { "\(season):\(episode):\(requestItemId ?? -1)" }
}

struct BatchReviewRow: Equatable, Identifiable, Sendable {
    let season: Int
    let episode: Int
    let episodeTitle: String
    let requestItemId: Int?
    var confidence: BatchConfidence
    var selectedStream: ParsedStreamDTO?
    var alternatives: [ParsedStreamDTO]
    var action: FulfillAction
    var note: String
    var reason: String
    var loadingStreams: Bool
    var error: String?

    var id: String { "\(season):\(episode)" }
}

enum SourcePickerValidationError: Error, LocalizedError, Equatable, Sendable {
    case missingStream(episodeCode: String)
    case missingDeclineReason(episodeCode: String)
    case emptyDispositions

    var errorDescription: String? {
        switch self {
        case .missingStream(let code):
            "Episode \(code) has no playable stream selected."
        case .missingDeclineReason(let code):
            "Please enter a rejection reason for \(code)."
        case .emptyDispositions:
            "At least one item disposition is required."
        }
    }
}

enum SourcePickerUtils: Sendable {
    static let resolutionChoices = ["all", "2160p", "1080p", "720p", "480p"]
    static let streamBatchSize = 25

    static func playableStreamCount(_ streams: [ParsedStreamDTO]) -> Int {
        streams.filter { $0.playable && $0.url != nil }.count
    }

    static func allowedBatchActions(
        for row: BatchReviewRow,
        isRequestFulfillment: Bool
    ) -> [FulfillAction] {
        let hasPlayableStream = row.selectedStream != nil && row.selectedStream?.url != nil
        if isRequestFulfillment {
            return hasPlayableStream
                ? [.download, .pending, .external, .decline]
                : [.pending, .external, .decline]
        }
        return hasPlayableStream ? [.download, .pending] : [.pending]
    }

    static func dispositionLabel(
        for action: FulfillAction,
        isRequestFulfillment: Bool
    ) -> String {
        switch action {
        case .download:
            "Download"
        case .pending:
            isRequestFulfillment ? "Keep Pending" : "Skip"
        case .external:
            "Fulfill Externally"
        case .decline:
            "Reject with Reason"
        }
    }

    static func normalizeResolutionTag(_ res: String?) -> String {
        guard let res else { return "" }
        let lower = res.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "4k", "uhd", "2160p": return "2160p"
        case "1080p", "fhd": return "1080p"
        case "720p", "hd": return "720p"
        case "480p", "sd": return "480p"
        default: return lower
        }
    }

    static func filterAndSortStreams(
        _ streams: [ParsedStreamDTO],
        criteria: StreamFilterCriteria
    ) -> [ParsedStreamDTO] {
        let targetRes = criteria.resolution == "all" ? "all" : normalizeResolutionTag(criteria.resolution)
        let query = criteria.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filtered = streams.filter { stream in
            if criteria.playableOnly && (!stream.playable || stream.url == nil) {
                return false
            }

            if criteria.cachedOnly && stream.playable && stream.cacheStatus != .cached {
                return false
            }

            if targetRes != "all" {
                if !stream.playable {
                    return false
                }
                if normalizeResolutionTag(stream.resolution) != targetRes {
                    return false
                }
            }

            if !query.isEmpty {
                var parts: [String] = []
                if let filename = stream.filename, !filename.isEmpty { parts.append(filename) }
                if let releaseGroup = stream.releaseGroup, !releaseGroup.isEmpty { parts.append(releaseGroup) }
                if !stream.rawName.isEmpty { parts.append(stream.rawName) }
                if !stream.rawDescription.isEmpty { parts.append(stream.rawDescription) }
                if let addonName = stream.addonName, !addonName.isEmpty { parts.append(addonName) }
                if let resolution = stream.resolution, !resolution.isEmpty { parts.append(resolution) }
                if let codec = stream.codec, !codec.isEmpty { parts.append(codec) }
                parts.append(contentsOf: stream.hdr)
                parts.append(contentsOf: stream.audio)
                parts.append(contentsOf: stream.audioChannels)
                parts.append(contentsOf: stream.languages)
                parts.append(contentsOf: stream.subtitles)

                let haystack = parts.joined(separator: " ").lowercased()
                if !haystack.contains(query) {
                    return false
                }
            }

            return true
        }

        if criteria.sort == .addon {
            return filtered
        }

        return filtered.sorted { a, b in
            if a.playable != b.playable {
                return a.playable
            }
            let sizeA = a.sizeBytes ?? -1
            let sizeB = b.sizeBytes ?? -1
            if sizeA == -1 && sizeB == -1 { return false }
            if sizeA == -1 { return false }
            if sizeB == -1 { return true }
            return criteria.sort == .sizeDesc ? sizeA > sizeB : sizeA < sizeB
        }
    }

    static func requiresUncachedConfirmation(_ stream: ParsedStreamDTO?) -> Bool {
        guard let stream else { return false }
        return stream.playable && stream.cacheStatus == .uncached
    }

    static func formatAudioSummary(_ stream: ParsedStreamDTO) -> String? {
        var parts: [String] = []
        if !stream.audio.isEmpty {
            parts.append(stream.audio.joined(separator: " / "))
        }
        if !stream.audioChannels.isEmpty {
            parts.append(stream.audioChannels.joined(separator: " / "))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func formatMetadataSummary(_ stream: ParsedStreamDTO) -> String? {
        var parts: [String] = []
        if let audio = formatAudioSummary(stream) {
            parts.append(audio)
        }
        if !stream.languages.isEmpty {
            parts.append(stream.languages.joined(separator: ", "))
        }
        if !stream.subtitles.isEmpty {
            parts.append("Sub: \(stream.subtitles.joined(separator: ", "))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func formatUnsupportedReason(_ reason: UnsupportedReason?) -> String {
        switch reason {
        case .infoHash:
            "Direct HTTP stream required (non-HTTP source cannot be queued)"
        case .nzb:
            "Direct HTTP stream required (newsgroup link cannot be queued)"
        case .youtube:
            "External video link cannot be queued as a media file"
        case .external:
            "External web link (not a direct HTTP stream)"
        case .archive:
            "Compressed archive streams are not supported"
        case .errorRow:
            "Stream addon returned an informational or error row"
        case .invalidURL:
            "Missing or invalid HTTP stream URL"
        case .unknown, .none:
            "Unsupported stream entry"
        }
    }

    static func extractFileExtension(_ filename: String?) -> String? {
        guard let filename else { return nil }
        let trimmed = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let dotIndex = trimmed.lastIndex(of: "."),
              dotIndex != trimmed.startIndex,
              dotIndex != trimmed.index(before: trimmed.endIndex) else {
            return nil
        }
        let ext = String(trimmed[trimmed.index(after: dotIndex)...]).lowercased()
        let isValid = ext.count >= 1 && ext.count <= 8 && ext.allSatisfy { ch in
            (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9")
        }
        return isValid ? ext : nil
    }

    static func groupSelectionsBySeason(
        _ selections: [BatchEpisodeSelection]
    ) -> [(season: Int, episodes: [BatchEpisodeSelection])] {
        let sorted = selections.sorted { a, b in
            if a.season != b.season {
                if a.season == 0 { return false }
                if b.season == 0 { return true }
                return a.season < b.season
            }
            return a.episode < b.episode
        }

        var orderedSeasons: [Int] = []
        var grouped: [Int: [BatchEpisodeSelection]] = [:]
        for item in sorted {
            if grouped[item.season] == nil {
                orderedSeasons.append(item.season)
                grouped[item.season] = []
            }
            if !(grouped[item.season]?.contains(where: { $0.episode == item.episode }) ?? false) {
                grouped[item.season]?.append(item)
            }
        }
        return orderedSeasons.map { season in
            (season: season, episodes: grouped[season] ?? [])
        }
    }

    static func createBatchReviewRows(
        season: Int,
        episodes: [BatchEpisodeSelection],
        anchorEpisode: Int,
        anchorStream: ParsedStreamDTO,
        anchorAlternatives: [ParsedStreamDTO],
        matchResults: [BatchMatchEpisodeResult],
        isRequestFulfillment: Bool
    ) -> [BatchReviewRow] {
        var resultMap: [Int: BatchMatchEpisodeResult] = [:]
        for res in matchResults {
            resultMap[res.episode] = res
        }

        return episodes.sorted { $0.episode < $1.episode }.map { ep in
            let epTitle: String = {
                let trimmed = ep.episodeTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return trimmed.isEmpty ? "Episode \(ep.episode)" : trimmed
            }()

            if ep.episode == anchorEpisode {
                let playableAlts = anchorAlternatives.filter { $0.playable && $0.url != nil }
                let dedupedAlts = playableAlts.contains(where: { $0.id == anchorStream.id })
                    ? playableAlts
                    : [anchorStream] + playableAlts
                return BatchReviewRow(
                    season: season,
                    episode: ep.episode,
                    episodeTitle: epTitle,
                    requestItemId: ep.requestItemId,
                    confidence: .high,
                    selectedStream: anchorStream,
                    alternatives: dedupedAlts,
                    action: .download,
                    note: "",
                    reason: "",
                    loadingStreams: false,
                    error: nil
                )
            }

            let match = resultMap[ep.episode]
            let matchedStream: ParsedStreamDTO? = {
                guard let candidate = match?.matchedStream, candidate.playable, candidate.url != nil else {
                    return nil
                }
                return candidate
            }()

            var playableAlts = (match?.alternatives ?? []).filter { $0.playable && $0.url != nil }
            if let matchedStream, !playableAlts.contains(where: { $0.id == matchedStream.id }) {
                playableAlts.insert(matchedStream, at: 0)
            }

            let confidence: BatchConfidence = matchedStream != nil ? (match?.confidence ?? .medium) : .none
            let action: FulfillAction = matchedStream != nil ? .download : .pending

            return BatchReviewRow(
                season: season,
                episode: ep.episode,
                episodeTitle: epTitle,
                requestItemId: ep.requestItemId,
                confidence: confidence,
                selectedStream: matchedStream,
                alternatives: playableAlts,
                action: action,
                note: "",
                reason: "",
                loadingStreams: false,
                error: match?.error
            )
        }
    }

    static func shouldShowAlternativeSelector(_ row: BatchReviewRow) -> Bool {
        row.alternatives.count > 1 || (row.selectedStream == nil && row.alternatives.count == 1)
    }

    static func applyAlternativeSelection(
        row: BatchReviewRow,
        streamID: String
    ) -> BatchReviewRow {
        var updated = row
        let nextStream = streamID.isEmpty ? nil : row.alternatives.first(where: { $0.id == streamID })
        updated.selectedStream = nextStream
        if nextStream != nil {
            updated.action = .download
        } else if updated.action == .download {
            updated.action = .pending
        }
        return updated
    }

    static func buildFulfillRequestPayload(
        rows: [BatchReviewRow],
        expectedVersion: Int?,
        destinationDir: String,
        useJellyfinNaming: Bool,
        smartNaming: Bool?,
        collisionPolicy: CollisionPolicy,
        triggerJellyfinRefresh: Bool?,
        subtitlesByRowKey: [String: [SubtitleSelectionInput]] = [:]
    ) throws -> FulfillRequestPayload {
        var dispositions: [FulfillDispositionPayload] = []

        for row in rows {
            guard let requestItemId = row.requestItemId, requestItemId > 0 else {
                continue
            }
            let code = WatchFormatting.episodeCode(season: row.season, episode: row.episode)

            switch row.action {
            case .download:
                guard let stream = row.selectedStream, let url = stream.url, !url.isEmpty else {
                    throw SourcePickerValidationError.missingStream(episodeCode: code)
                }
                let attached = subtitlesByRowKey[row.id]
                dispositions.append(
                    FulfillDispositionPayload(
                        requestItemId: requestItemId,
                        action: .download,
                        stream: FulfillStreamPayload(
                            url: url,
                            headers: stream.proxyHeaders,
                            sourceName: stream.filename ?? (stream.rawName.isEmpty ? nil : stream.rawName),
                            expectedBytes: stream.sizeBytes,
                            fingerprint: stream.sourceFingerprint.asJSONObject,
                            originalFilename: stream.filename,
                            extension: extractFileExtension(stream.filename)
                        ),
                        destination: FulfillDestinationPayload(
                            dir: destinationDir,
                            useJellyfinNaming: useJellyfinNaming,
                            smartNaming: smartNaming,
                            collisionPolicy: collisionPolicy
                        ),
                        subtitles: (attached?.isEmpty == false) ? attached : nil,
                        note: nil,
                        reason: nil
                    )
                )
            case .external:
                let trimmedNote = row.note.trimmingCharacters(in: .whitespacesAndNewlines)
                dispositions.append(
                    FulfillDispositionPayload(
                        requestItemId: requestItemId,
                        action: .external,
                        stream: nil,
                        destination: nil,
                        note: trimmedNote.isEmpty ? nil : trimmedNote,
                        reason: nil
                    )
                )
            case .decline:
                let trimmedReason = row.reason.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedReason.isEmpty else {
                    throw SourcePickerValidationError.missingDeclineReason(episodeCode: code)
                }
                dispositions.append(
                    FulfillDispositionPayload(
                        requestItemId: requestItemId,
                        action: .decline,
                        stream: nil,
                        destination: nil,
                        note: nil,
                        reason: trimmedReason
                    )
                )
            case .pending:
                dispositions.append(
                    FulfillDispositionPayload(
                        requestItemId: requestItemId,
                        action: .pending,
                        stream: nil,
                        destination: nil,
                        note: nil,
                        reason: nil
                    )
                )
            }
        }

        guard !dispositions.isEmpty else {
            throw SourcePickerValidationError.emptyDispositions
        }

        return FulfillRequestPayload(
            expectedVersion: expectedVersion,
            triggerJellyfinRefresh: triggerJellyfinRefresh,
            dispositions: dispositions
        )
    }

    static func buildDirectDownloadPayloads(
        rows: [BatchReviewRow],
        mediaType: CatalogMediaType,
        imdbId: String,
        title: String,
        year: String?,
        posterUrl: String? = nil,
        destinationDir: String,
        useJellyfinNaming: Bool,
        smartNaming: Bool?,
        collisionPolicy: CollisionPolicy,
        subtitlesByRowKey: [String: [SubtitleSelectionInput]] = [:]
    ) -> [EnqueueDownloadPayload] {
        rows.compactMap { row in
            guard row.action == .download,
                  let stream = row.selectedStream,
                  let url = stream.url,
                  !url.isEmpty else {
                return nil
            }
            let attached = subtitlesByRowKey[row.id]
            return EnqueueDownloadPayload(
                requestId: nil,
                requestItemId: nil,
                mediaType: mediaType,
                imdbId: imdbId,
                title: title,
                year: year,
                posterUrl: posterUrl,
                season: mediaType == .series ? row.season : nil,
                episode: mediaType == .series ? row.episode : nil,
                episodeTitle: mediaType == .series ? row.episodeTitle : nil,
                sourceUrl: url,
                sourceHeaders: stream.proxyHeaders,
                sourceFingerprint: stream.sourceFingerprint.asJSONObject,
                destinationBaseDir: destinationDir,
                originalFilename: stream.filename,
                extension: extractFileExtension(stream.filename),
                useJellyfinNaming: useJellyfinNaming,
                smartNaming: mediaType == .series ? smartNaming : nil,
                collisionPolicy: collisionPolicy,
                expectedBytes: stream.sizeBytes,
                subtitles: (attached?.isEmpty == false) ? attached : nil
            )
        }
    }
}
