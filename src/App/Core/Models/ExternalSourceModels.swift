import Foundation

// MARK: - OpenList Directory Listing

enum OpenListEntryRole: Equatable, Hashable, Sendable, Codable {
    case directory
    case video
    case subtitle
    case uncategorized
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "directory": self = .directory
        case "video": self = .video
        case "subtitle": self = .subtitle
        case "uncategorized": self = .uncategorized
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .directory: "directory"
        case .video: "video"
        case .subtitle: "subtitle"
        case .uncategorized: "uncategorized"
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

struct OpenListListPayload: Encodable, Equatable, Sendable {
    let path: String
    let refresh: Bool?
    let page: Int?
    let perPage: Int?

    init(
        path: String = "/",
        refresh: Bool? = nil,
        page: Int? = nil,
        perPage: Int? = nil
    ) {
        self.path = path
        self.refresh = refresh
        self.page = page
        self.perPage = perPage
    }

    private enum CodingKeys: String, CodingKey {
        case path, refresh, page, perPage
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(path, forKey: .path)
        if let refresh { try container.encode(refresh, forKey: .refresh) }
        if let page { try container.encode(page, forKey: .page) }
        if let perPage { try container.encode(perPage, forKey: .perPage) }
    }
}

struct OpenListEntryDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let name: String
    let path: String
    let isDir: Bool
    let sizeBytes: Int64
    let modifiedAt: String?
    let `extension`: String?
    let detectedRole: OpenListEntryRole

    var id: String { path }

    init(
        name: String,
        path: String,
        isDir: Bool,
        sizeBytes: Int64 = 0,
        modifiedAt: String? = nil,
        extension: String? = nil,
        detectedRole: OpenListEntryRole? = nil
    ) {
        self.name = name
        self.path = path
        self.isDir = isDir
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
        self.extension = `extension`
        self.detectedRole = detectedRole ?? (isDir ? .directory : .uncategorized)
    }

    private enum CodingKeys: String, CodingKey {
        case name, path, isDir, sizeBytes, modifiedAt, `extension`, detectedRole
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        path = try container.decode(String.self, forKey: .path)
        isDir = (try? container.decodeIfPresent(Bool.self, forKey: .isDir)) ?? false
        sizeBytes = (try? container.decodeIfPresent(Int64.self, forKey: .sizeBytes)) ?? 0
        modifiedAt = try container.decodeIfPresent(String.self, forKey: .modifiedAt)
        `extension` = try container.decodeIfPresent(String.self, forKey: .extension)
        detectedRole = (try? container.decodeIfPresent(OpenListEntryRole.self, forKey: .detectedRole))
            ?? (isDir ? .directory : .uncategorized)
    }
}

struct OpenListListResponse: Codable, Equatable, Sendable {
    let path: String
    let parentPath: String?
    let total: Int
    let entries: [OpenListEntryDTO]

    init(
        path: String,
        parentPath: String? = nil,
        total: Int,
        entries: [OpenListEntryDTO]
    ) {
        self.path = path
        self.parentPath = parentPath
        self.total = total
        self.entries = entries
    }

    private enum CodingKeys: String, CodingKey {
        case path, parentPath, total, entries
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        parentPath = try container.decodeIfPresent(String.self, forKey: .parentPath)
        entries = (try? container.decodeIfPresent([OpenListEntryDTO].self, forKey: .entries)) ?? []
        total = (try? container.decodeIfPresent(Int.self, forKey: .total)) ?? entries.count
    }
}

// MARK: - Canonical Episode Mapper

enum EpisodeMapperRole: Equatable, Hashable, Sendable, Codable {
    case video
    case subtitle
    case uncategorized
    case unknown(String)

    static let selectableCases: [EpisodeMapperRole] = [.video, .subtitle, .uncategorized]

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "video": self = .video
        case "subtitle": self = .subtitle
        case "uncategorized": self = .uncategorized
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .video: "video"
        case .subtitle: "subtitle"
        case .uncategorized: "uncategorized"
        case .unknown(let value): value
        }
    }

    var displayLabel: String {
        switch self {
        case .video: "Video"
        case .subtitle: "Subtitle"
        case .uncategorized: "Uncategorized"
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

enum EpisodeMapperAction: Equatable, Hashable, Sendable, Codable {
    case download
    case remove
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "download": self = .download
        case "remove": self = .remove
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .download: "download"
        case .remove: "remove"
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

enum EpisodeMapperConfidence: Equatable, Hashable, Sendable, Codable {
    case high
    case medium
    case low
    case none
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "high": self = .high
        case "medium": self = .medium
        case "low": self = .low
        case "none": self = .none
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .high: "high"
        case .medium: "medium"
        case .low: "low"
        case .none: "none"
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

enum EpisodeMapperSkipReason: Equatable, Hashable, Sendable, Codable {
    case inLibrary
    case alreadyDownloaded
    case uncategorized
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "in_library": self = .inLibrary
        case "already_downloaded": self = .alreadyDownloaded
        case "uncategorized": self = .uncategorized
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .inLibrary: "in_library"
        case .alreadyDownloaded: "already_downloaded"
        case .uncategorized: "uncategorized"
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

struct MapEpisodesFileInput: Encodable, Equatable, Hashable, Sendable {
    let id: String
    let filename: String
    let sizeBytes: Int64?
    let `extension`: String?

    init(
        id: String,
        filename: String,
        sizeBytes: Int64? = nil,
        extension: String? = nil
    ) {
        self.id = id
        self.filename = filename
        self.sizeBytes = sizeBytes
        self.extension = `extension`
    }

    private enum CodingKeys: String, CodingKey {
        case id, filename, sizeBytes, `extension`
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(filename, forKey: .filename)
        if let sizeBytes { try container.encode(sizeBytes, forKey: .sizeBytes) }
        if let ext = `extension` { try container.encode(ext, forKey: .extension) }
    }
}

struct MapEpisodesTargetEpisode: Encodable, Equatable, Hashable, Sendable {
    let season: Int
    let episode: Int
    let title: String?
    let requestItemId: Int?
    let inLibrary: Bool?

    init(
        season: Int,
        episode: Int,
        title: String? = nil,
        requestItemId: Int? = nil,
        inLibrary: Bool? = nil
    ) {
        self.season = season
        self.episode = episode
        self.title = title
        self.requestItemId = requestItemId
        self.inLibrary = inLibrary
    }

    private enum CodingKeys: String, CodingKey {
        case season, episode, title, requestItemId, inLibrary
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(season, forKey: .season)
        try container.encode(episode, forKey: .episode)
        if let title { try container.encode(title, forKey: .title) }
        if let requestItemId { try container.encode(requestItemId, forKey: .requestItemId) }
        if let inLibrary { try container.encode(inLibrary, forKey: .inLibrary) }
    }
}

struct MapEpisodesPayload: Encodable, Equatable, Sendable {
    let mediaType: CatalogMediaType
    let imdbId: String
    let seasonHint: Int?
    let episodeOffset: Int?
    let files: [MapEpisodesFileInput]
    let targetEpisodes: [MapEpisodesTargetEpisode]?

    init(
        mediaType: CatalogMediaType,
        imdbId: String,
        seasonHint: Int? = nil,
        episodeOffset: Int? = nil,
        files: [MapEpisodesFileInput],
        targetEpisodes: [MapEpisodesTargetEpisode]? = nil
    ) {
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.seasonHint = seasonHint
        self.episodeOffset = episodeOffset
        self.files = files
        self.targetEpisodes = targetEpisodes
    }

    private enum CodingKeys: String, CodingKey {
        case mediaType, imdbId, seasonHint, episodeOffset, files, targetEpisodes
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mediaType, forKey: .mediaType)
        try container.encode(imdbId, forKey: .imdbId)
        if let seasonHint { try container.encode(seasonHint, forKey: .seasonHint) }
        if let episodeOffset { try container.encode(episodeOffset, forKey: .episodeOffset) }
        try container.encode(files, forKey: .files)
        if let targetEpisodes { try container.encode(targetEpisodes, forKey: .targetEpisodes) }
    }
}

struct MappedEpisodeItemDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let filename: String
    let sizeBytes: Int64?
    let `extension`: String?
    let role: EpisodeMapperRole
    let season: Int?
    let episode: Int?
    let rawParsedEpisode: Int?
    let subtitleLanguage: String?
    let requestItemId: Int?
    let confidence: EpisodeMapperConfidence
    let inLibrary: Bool
    let alreadyDownloaded: Bool
    let skipReason: EpisodeMapperSkipReason?
    let action: EpisodeMapperAction

    init(
        id: String,
        filename: String,
        sizeBytes: Int64? = nil,
        extension: String? = nil,
        role: EpisodeMapperRole,
        season: Int? = nil,
        episode: Int? = nil,
        rawParsedEpisode: Int? = nil,
        subtitleLanguage: String? = nil,
        requestItemId: Int? = nil,
        confidence: EpisodeMapperConfidence = .none,
        inLibrary: Bool = false,
        alreadyDownloaded: Bool = false,
        skipReason: EpisodeMapperSkipReason? = nil,
        action: EpisodeMapperAction = .download
    ) {
        self.id = id
        self.filename = filename
        self.sizeBytes = sizeBytes
        self.extension = `extension`
        self.role = role
        self.season = season
        self.episode = episode
        self.rawParsedEpisode = rawParsedEpisode
        self.subtitleLanguage = subtitleLanguage
        self.requestItemId = requestItemId
        self.confidence = confidence
        self.inLibrary = inLibrary
        self.alreadyDownloaded = alreadyDownloaded
        self.skipReason = skipReason
        self.action = action
    }

    private enum CodingKeys: String, CodingKey {
        case id, filename, sizeBytes, `extension`, role, season, episode
        case rawParsedEpisode, subtitleLanguage, requestItemId, confidence
        case inLibrary, alreadyDownloaded, skipReason, action
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        filename = try container.decode(String.self, forKey: .filename)
        sizeBytes = try container.decodeIfPresent(Int64.self, forKey: .sizeBytes)
        `extension` = try container.decodeIfPresent(String.self, forKey: .extension)
        role = (try? container.decodeIfPresent(EpisodeMapperRole.self, forKey: .role)) ?? .uncategorized
        season = try container.decodeIfPresent(Int.self, forKey: .season)
        episode = try container.decodeIfPresent(Int.self, forKey: .episode)
        rawParsedEpisode = try container.decodeIfPresent(Int.self, forKey: .rawParsedEpisode)
        subtitleLanguage = try container.decodeIfPresent(String.self, forKey: .subtitleLanguage)
        requestItemId = try container.decodeIfPresent(Int.self, forKey: .requestItemId)
        confidence = (try? container.decodeIfPresent(EpisodeMapperConfidence.self, forKey: .confidence)) ?? .none
        inLibrary = (try? container.decodeIfPresent(Bool.self, forKey: .inLibrary)) ?? false
        alreadyDownloaded = (try? container.decodeIfPresent(Bool.self, forKey: .alreadyDownloaded)) ?? false
        skipReason = try? container.decodeIfPresent(EpisodeMapperSkipReason.self, forKey: .skipReason)
        action = (try? container.decodeIfPresent(EpisodeMapperAction.self, forKey: .action)) ?? .remove
    }
}

struct MapEpisodesResponse: Codable, Equatable, Sendable {
    let mediaType: CatalogMediaType
    let imdbId: String
    let seasonHint: Int?
    let episodeOffset: Int
    let items: [MappedEpisodeItemDTO]

    init(
        mediaType: CatalogMediaType,
        imdbId: String,
        seasonHint: Int? = nil,
        episodeOffset: Int = 0,
        items: [MappedEpisodeItemDTO]
    ) {
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.seasonHint = seasonHint
        self.episodeOffset = episodeOffset
        self.items = items
    }

    private enum CodingKeys: String, CodingKey {
        case mediaType, imdbId, seasonHint, episodeOffset, items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mediaType = try container.decode(CatalogMediaType.self, forKey: .mediaType)
        imdbId = try container.decode(String.self, forKey: .imdbId)
        seasonHint = try container.decodeIfPresent(Int.self, forKey: .seasonHint)
        episodeOffset = (try? container.decodeIfPresent(Int.self, forKey: .episodeOffset)) ?? 0
        items = (try? container.decodeIfPresent([MappedEpisodeItemDTO].self, forKey: .items)) ?? []
    }
}

// MARK: - Direct URL Probe

struct ProbeURLItemInput: Encodable, Equatable, Hashable, Sendable {
    let id: String
    let url: String
    let headers: [String: String]?

    init(
        id: String,
        url: String,
        headers: [String: String]? = nil
    ) {
        self.id = id
        self.url = url
        self.headers = headers
    }

    private enum CodingKeys: String, CodingKey {
        case id, url, headers
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(url, forKey: .url)
        if let headers, !headers.isEmpty {
            try container.encode(headers, forKey: .headers)
        }
    }
}

struct ProbeURLsPayload: Encodable, Equatable, Sendable {
    let items: [ProbeURLItemInput]
}

struct ProbeURLItemResultDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let ok: Bool
    let filename: String?
    let `extension`: String?
    let sizeBytes: Int64?
    let contentType: String?
    let error: String?
}

struct ProbeURLsResponse: Codable, Equatable, Sendable {
    let results: [ProbeURLItemResultDTO]
}

// MARK: - Standalone External Subtitles

enum StandaloneExternalSubtitleStatus: Equatable, Hashable, Sendable, Codable {
    case saved
    case failed
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "saved": self = .saved
        case "failed": self = .failed
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .saved: "saved"
        case .failed: "failed"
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

struct StandaloneExternalSubtitleItemPayload: Encodable, Equatable, Hashable, Sendable {
    let season: Int?
    let episode: Int?
    let episodeTitle: String?
    let language: String
    let `extension`: String?
    let originalFilename: String?
    let sourceRef: DownloadSourceRef?
    let sourceUrl: String?
    let sourceHeaders: [String: String]?

    init(
        season: Int? = nil,
        episode: Int? = nil,
        episodeTitle: String? = nil,
        language: String,
        extension: String? = nil,
        originalFilename: String? = nil,
        sourceRef: DownloadSourceRef? = nil,
        sourceUrl: String? = nil,
        sourceHeaders: [String: String]? = nil
    ) {
        self.season = season
        self.episode = episode
        self.episodeTitle = episodeTitle
        self.language = language
        self.extension = `extension`
        self.originalFilename = originalFilename
        self.sourceRef = sourceRef
        self.sourceUrl = sourceUrl
        self.sourceHeaders = sourceHeaders
    }

    private enum CodingKeys: String, CodingKey {
        case season, episode, episodeTitle, language, `extension`
        case originalFilename, sourceRef, sourceUrl, sourceHeaders
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let season { try container.encode(season, forKey: .season) }
        if let episode { try container.encode(episode, forKey: .episode) }
        if let episodeTitle { try container.encode(episodeTitle, forKey: .episodeTitle) }
        try container.encode(language, forKey: .language)
        if let ext = `extension`?.trimmingCharacters(in: .whitespacesAndNewlines), !ext.isEmpty {
            try container.encode(ext, forKey: .extension)
        }
        if let originalFilename { try container.encode(originalFilename, forKey: .originalFilename) }
        if let sourceRef { try container.encode(sourceRef, forKey: .sourceRef) }
        if let sourceUrl = sourceUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !sourceUrl.isEmpty {
            try container.encode(sourceUrl, forKey: .sourceUrl)
        }
        if let sourceHeaders, !sourceHeaders.isEmpty {
            try container.encode(sourceHeaders, forKey: .sourceHeaders)
        }
    }
}

struct InstallExternalSubtitlesPayload: Encodable, Equatable, Sendable {
    let mediaType: CatalogMediaType
    let imdbId: String
    let title: String
    let year: String?
    let destinationBaseDir: String
    let useJellyfinNaming: Bool?
    let smartNaming: Bool?
    let items: [StandaloneExternalSubtitleItemPayload]

    init(
        mediaType: CatalogMediaType,
        imdbId: String,
        title: String,
        year: String? = nil,
        destinationBaseDir: String,
        useJellyfinNaming: Bool? = nil,
        smartNaming: Bool? = nil,
        items: [StandaloneExternalSubtitleItemPayload]
    ) {
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.title = title
        self.year = year
        self.destinationBaseDir = destinationBaseDir
        self.useJellyfinNaming = useJellyfinNaming
        self.smartNaming = smartNaming
        self.items = items
    }

    private enum CodingKeys: String, CodingKey {
        case mediaType, imdbId, title, year, destinationBaseDir
        case useJellyfinNaming, smartNaming, items
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mediaType, forKey: .mediaType)
        try container.encode(imdbId, forKey: .imdbId)
        try container.encode(title, forKey: .title)
        if let year { try container.encode(year, forKey: .year) }
        try container.encode(destinationBaseDir, forKey: .destinationBaseDir)
        if let useJellyfinNaming { try container.encode(useJellyfinNaming, forKey: .useJellyfinNaming) }
        if let smartNaming { try container.encode(smartNaming, forKey: .smartNaming) }
        try container.encode(items, forKey: .items)
    }
}

struct StandaloneExternalSubtitleItemResultDTO: Codable, Equatable, Hashable, Sendable {
    let status: StandaloneExternalSubtitleStatus
    let season: Int?
    let episode: Int?
    let language: String
    let `extension`: String?
    let matchedExistingVideo: Bool?
    let finalPath: String?
    let filename: String?
    let code: String?
    let error: String?
}

struct InstallExternalSubtitlesResponse: Codable, Equatable, Sendable {
    let results: [StandaloneExternalSubtitleItemResultDTO]
    let warnings: [SubtitleWarningDTO]

    init(
        results: [StandaloneExternalSubtitleItemResultDTO],
        warnings: [SubtitleWarningDTO] = []
    ) {
        self.results = results
        self.warnings = warnings
    }

    private enum CodingKeys: String, CodingKey {
        case results, warnings
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        results = (try? container.decodeIfPresent([StandaloneExternalSubtitleItemResultDTO].self, forKey: .results)) ?? []
        warnings = (try? container.decodeIfPresent([SubtitleWarningDTO].self, forKey: .warnings)) ?? []
    }
}
