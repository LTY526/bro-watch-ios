import Foundation

// MARK: - Subtitle Target & Staged Enums

enum SubtitleTargetSource: Equatable, Hashable, Sendable, Codable {
    case downloading
    case jellyfin
    case local
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "downloading": self = .downloading
        case "jellyfin": self = .jellyfin
        case "local": self = .local
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .downloading: "downloading"
        case .jellyfin: "jellyfin"
        case .local: "local"
        case .unknown(let value): value
        }
    }

    var displayBadge: String {
        switch self {
        case .downloading: "DOWNLOADING"
        case .jellyfin: "IN JELLYFIN"
        case .local: "ON DISK"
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

enum StagedSubtitleStatus: Equatable, Hashable, Sendable, Codable {
    case staged
    case moved
    case failed
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "staged": self = .staged
        case "moved": self = .moved
        case "failed": self = .failed
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .staged: "staged"
        case .moved: "moved"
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

enum DownloadSubtitleItemStatus: Equatable, Hashable, Sendable, Codable {
    case saved
    case staged
    case failed
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "saved": self = .saved
        case "staged": self = .staged
        case "failed": self = .failed
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .saved: "saved"
        case .staged: "staged"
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

// MARK: - Subtitle Targets DTOs

struct SubtitleMultiEpisodeRange: Codable, Equatable, Hashable, Sendable {
    let start: Int
    let end: Int
}

struct ExistingSidecarSubtitleDTO: Codable, Equatable, Hashable, Sendable {
    let filename: String
    let language: String?
    let `extension`: String

    init(filename: String, language: String?, extension: String) {
        self.filename = filename
        self.language = language
        self.extension = `extension`
    }

    private enum CodingKeys: String, CodingKey {
        case filename, language
        case `extension`
    }
}

struct StagedSubtitleDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: Int
    let provider: String
    let providerFileId: String
    let language: String
    let `extension`: String
    let releaseName: String?
    let status: StagedSubtitleStatus
    let finalPath: String?
    let errorMessage: String?

    init(
        id: Int,
        provider: String,
        providerFileId: String,
        language: String,
        extension: String,
        releaseName: String? = nil,
        status: StagedSubtitleStatus,
        finalPath: String? = nil,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.provider = provider
        self.providerFileId = providerFileId
        self.language = language
        self.extension = `extension`
        self.releaseName = releaseName
        self.status = status
        self.finalPath = finalPath
        self.errorMessage = errorMessage
    }

    private enum CodingKeys: String, CodingKey {
        case id, provider, providerFileId, language
        case `extension`
        case releaseName, status, finalPath, errorMessage
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? "opensubtitles"
        if let strId = try? c.decode(String.self, forKey: .providerFileId) {
            providerFileId = strId
        } else if let intId = try? c.decode(Int.self, forKey: .providerFileId) {
            providerFileId = String(intId)
        } else {
            providerFileId = ""
        }
        language = try c.decode(String.self, forKey: .language)
        `extension` = try c.decodeIfPresent(String.self, forKey: .extension) ?? ".srt"
        releaseName = try c.decodeIfPresent(String.self, forKey: .releaseName)
        status = try c.decode(StagedSubtitleStatus.self, forKey: .status)
        finalPath = try c.decodeIfPresent(String.self, forKey: .finalPath)
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
    }
}

struct SubtitleTargetDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let targetKey: String
    let mediaType: CatalogMediaType
    let imdbId: String
    let season: Int?
    let episode: Int?
    let multiEpisodeRange: SubtitleMultiEpisodeRange?
    let source: SubtitleTargetSource
    let downloadId: Int?
    let downloadStatus: DownloadStatus?
    let videoPath: String?

    var sourceBadgeLabel: String {
        if source == .downloading, let downloadStatus {
            return downloadStatus.displayLabel.uppercased()
        }
        return source.displayBadge
    }
    let videoFilename: String?
    let pathResolved: Bool
    let pathResolutionReason: String?
    let existingSubtitles: [ExistingSidecarSubtitleDTO]
    let stagedSubtitles: [StagedSubtitleDTO]

    var id: String { targetKey }

    init(
        targetKey: String,
        mediaType: CatalogMediaType,
        imdbId: String,
        season: Int? = nil,
        episode: Int? = nil,
        multiEpisodeRange: SubtitleMultiEpisodeRange? = nil,
        source: SubtitleTargetSource,
        downloadId: Int? = nil,
        downloadStatus: DownloadStatus? = nil,
        videoPath: String? = nil,
        videoFilename: String? = nil,
        pathResolved: Bool,
        pathResolutionReason: String? = nil,
        existingSubtitles: [ExistingSidecarSubtitleDTO] = [],
        stagedSubtitles: [StagedSubtitleDTO] = []
    ) {
        self.targetKey = targetKey
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.season = season
        self.episode = episode
        self.multiEpisodeRange = multiEpisodeRange
        self.source = source
        self.downloadId = downloadId
        self.downloadStatus = downloadStatus
        self.videoPath = videoPath
        self.videoFilename = videoFilename
        self.pathResolved = pathResolved
        self.pathResolutionReason = pathResolutionReason
        self.existingSubtitles = existingSubtitles
        self.stagedSubtitles = stagedSubtitles
    }

    private enum CodingKeys: String, CodingKey {
        case targetKey, mediaType, imdbId, season, episode, multiEpisodeRange
        case source, downloadId, downloadStatus, videoPath, videoFilename
        case pathResolved, pathResolutionReason, existingSubtitles, stagedSubtitles
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        targetKey = try c.decode(String.self, forKey: .targetKey)
        mediaType = try c.decode(CatalogMediaType.self, forKey: .mediaType)
        imdbId = try c.decode(String.self, forKey: .imdbId)
        season = try c.decodeIfPresent(Int.self, forKey: .season)
        episode = try c.decodeIfPresent(Int.self, forKey: .episode)
        multiEpisodeRange = try c.decodeIfPresent(SubtitleMultiEpisodeRange.self, forKey: .multiEpisodeRange)
        source = try c.decode(SubtitleTargetSource.self, forKey: .source)
        downloadId = try c.decodeIfPresent(Int.self, forKey: .downloadId)
        downloadStatus = try c.decodeIfPresent(DownloadStatus.self, forKey: .downloadStatus)
        videoPath = try c.decodeIfPresent(String.self, forKey: .videoPath)
        videoFilename = try c.decodeIfPresent(String.self, forKey: .videoFilename)
        pathResolved = try c.decodeIfPresent(Bool.self, forKey: .pathResolved) ?? false
        pathResolutionReason = try c.decodeIfPresent(String.self, forKey: .pathResolutionReason)
        existingSubtitles = (try? c.decodeIfPresent([ExistingSidecarSubtitleDTO].self, forKey: .existingSubtitles)) ?? []
        stagedSubtitles = (try? c.decodeIfPresent([StagedSubtitleDTO].self, forKey: .stagedSubtitles)) ?? []
    }
}

struct SubtitleTargetsResponse: Codable, Equatable, Sendable {
    let mediaType: CatalogMediaType
    let imdbId: String
    let hasConfiguredProvider: Bool
    let preferredLanguages: [String]
    let targets: [SubtitleTargetDTO]
    let jellyfinWarning: String?

    init(
        mediaType: CatalogMediaType,
        imdbId: String,
        hasConfiguredProvider: Bool,
        preferredLanguages: [String] = SettingsPayloadBuilder.defaultSubtitlePreferredLanguages,
        targets: [SubtitleTargetDTO] = [],
        jellyfinWarning: String? = nil
    ) {
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.hasConfiguredProvider = hasConfiguredProvider
        self.preferredLanguages = preferredLanguages
        self.targets = targets
        self.jellyfinWarning = jellyfinWarning
    }

    private enum CodingKeys: String, CodingKey {
        case mediaType, imdbId, hasConfiguredProvider, preferredLanguages, targets, jellyfinWarning
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mediaType = try c.decode(CatalogMediaType.self, forKey: .mediaType)
        imdbId = try c.decode(String.self, forKey: .imdbId)
        hasConfiguredProvider = try c.decodeIfPresent(Bool.self, forKey: .hasConfiguredProvider) ?? false
        preferredLanguages = (try? c.decodeIfPresent([String].self, forKey: .preferredLanguages)) ?? SettingsPayloadBuilder.defaultSubtitlePreferredLanguages
        targets = (try? c.decodeIfPresent([SubtitleTargetDTO].self, forKey: .targets)) ?? []
        jellyfinWarning = try c.decodeIfPresent(String.self, forKey: .jellyfinWarning)
    }
}

// MARK: - Search, Candidate, Quota & Selection DTOs

struct SubtitleQuotaInfo: Codable, Equatable, Hashable, Sendable {
    let remaining: Int?
    let resetTimeUtc: String?
    let allowedDownloads: Int?
    let userLevel: String?

    init(
        remaining: Int? = nil,
        resetTimeUtc: String? = nil,
        allowedDownloads: Int? = nil,
        userLevel: String? = nil
    ) {
        self.remaining = remaining
        self.resetTimeUtc = resetTimeUtc
        self.allowedDownloads = allowedDownloads
        self.userLevel = userLevel
    }
}

struct SubtitleCandidateDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let provider: String
    let providerFileId: String
    let fileName: String
    let release: String
    let language: String
    let `extension`: String
    let downloadCount: Int
    let rating: Double
    let fromTrusted: Bool
    let hearingImpaired: Bool
    let foreignPartsOnly: Bool
    let aiTranslated: Bool
    let machineTranslated: Bool
    let fps: Double?
    let uploader: String?
    let matchScore: Double
    let bestMatch: Bool

    var id: String { "\(provider):\(providerFileId)" }

    init(
        provider: String = "opensubtitles",
        providerFileId: String,
        fileName: String,
        release: String,
        language: String,
        extension: String = ".srt",
        downloadCount: Int = 0,
        rating: Double = 0,
        fromTrusted: Bool = false,
        hearingImpaired: Bool = false,
        foreignPartsOnly: Bool = false,
        aiTranslated: Bool = false,
        machineTranslated: Bool = false,
        fps: Double? = nil,
        uploader: String? = nil,
        matchScore: Double = 0,
        bestMatch: Bool = false
    ) {
        self.provider = provider
        self.providerFileId = providerFileId
        self.fileName = fileName
        self.release = release
        self.language = language
        self.extension = `extension`
        self.downloadCount = downloadCount
        self.rating = rating
        self.fromTrusted = fromTrusted
        self.hearingImpaired = hearingImpaired
        self.foreignPartsOnly = foreignPartsOnly
        self.aiTranslated = aiTranslated
        self.machineTranslated = machineTranslated
        self.fps = fps
        self.uploader = uploader
        self.matchScore = matchScore
        self.bestMatch = bestMatch
    }

    private enum CodingKeys: String, CodingKey {
        case provider, providerFileId, fileName, release, language
        case `extension`
        case downloadCount, rating, fromTrusted, hearingImpaired, foreignPartsOnly
        case aiTranslated, machineTranslated, fps, uploader, matchScore, bestMatch
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? "opensubtitles"
        if let strId = try? c.decode(String.self, forKey: .providerFileId) {
            providerFileId = strId
        } else if let intId = try? c.decode(Int.self, forKey: .providerFileId) {
            providerFileId = String(intId)
        } else {
            throw DecodingError.keyNotFound(
                CodingKeys.providerFileId,
                DecodingError.Context(codingPath: c.codingPath, debugDescription: "Missing providerFileId")
            )
        }
        fileName = try c.decodeIfPresent(String.self, forKey: .fileName) ?? ""
        release = try c.decodeIfPresent(String.self, forKey: .release) ?? fileName
        language = try c.decode(String.self, forKey: .language)
        `extension` = try c.decodeIfPresent(String.self, forKey: .extension) ?? ".srt"
        downloadCount = try c.decodeIfPresent(Int.self, forKey: .downloadCount) ?? 0
        rating = try c.decodeIfPresent(Double.self, forKey: .rating) ?? 0
        fromTrusted = try c.decodeIfPresent(Bool.self, forKey: .fromTrusted) ?? false
        hearingImpaired = try c.decodeIfPresent(Bool.self, forKey: .hearingImpaired) ?? false
        foreignPartsOnly = try c.decodeIfPresent(Bool.self, forKey: .foreignPartsOnly) ?? false
        aiTranslated = try c.decodeIfPresent(Bool.self, forKey: .aiTranslated) ?? false
        machineTranslated = try c.decodeIfPresent(Bool.self, forKey: .machineTranslated) ?? false
        fps = try c.decodeIfPresent(Double.self, forKey: .fps)
        uploader = try c.decodeIfPresent(String.self, forKey: .uploader)
        matchScore = try c.decodeIfPresent(Double.self, forKey: .matchScore) ?? 0
        bestMatch = try c.decodeIfPresent(Bool.self, forKey: .bestMatch) ?? false
    }
}

struct SubtitleSelectionInput: Codable, Equatable, Hashable, Sendable {
    let provider: String
    let providerFileId: String
    let language: String
    let releaseName: String?

    init(
        provider: String = "opensubtitles",
        providerFileId: String,
        language: String,
        releaseName: String? = nil
    ) {
        self.provider = provider
        self.providerFileId = providerFileId
        self.language = language
        self.releaseName = releaseName
    }

    private enum CodingKeys: String, CodingKey {
        case provider, providerFileId, language, releaseName
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(provider, forKey: .provider)
        try c.encode(providerFileId, forKey: .providerFileId)
        try c.encode(language, forKey: .language)
        if let releaseName, !releaseName.isEmpty {
            try c.encode(releaseName, forKey: .releaseName)
        }
    }
}

struct SubtitleWarningDTO: Codable, Equatable, Hashable, Sendable {
    let downloadId: Int?
    let requestItemId: Int?
    let provider: String
    let providerFileId: String
    let language: String
    let code: String
    let message: String

    init(
        downloadId: Int? = nil,
        requestItemId: Int? = nil,
        provider: String = "opensubtitles",
        providerFileId: String,
        language: String,
        code: String,
        message: String
    ) {
        self.downloadId = downloadId
        self.requestItemId = requestItemId
        self.provider = provider
        self.providerFileId = providerFileId
        self.language = language
        self.code = code
        self.message = message
    }

    private enum CodingKeys: String, CodingKey {
        case downloadId, requestItemId, provider, providerFileId, language, code, message
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        downloadId = try c.decodeIfPresent(Int.self, forKey: .downloadId)
        requestItemId = try c.decodeIfPresent(Int.self, forKey: .requestItemId)
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? "opensubtitles"
        if let strId = try? c.decode(String.self, forKey: .providerFileId) {
            providerFileId = strId
        } else if let intId = try? c.decode(Int.self, forKey: .providerFileId) {
            providerFileId = String(intId)
        } else {
            providerFileId = ""
        }
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? ""
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? "SUBTITLE_ERROR"
        message = try c.decode(String.self, forKey: .message)
    }
}

// MARK: - Search & Batch Match Payloads / Responses

struct SubtitleSearchRequestPayload: Encodable, Equatable, Sendable {
    let mediaType: CatalogMediaType
    let imdbId: String?
    let season: Int?
    let episode: Int?
    let query: String?
    let matchImdb: Bool?
    let languages: [String]?
    let videoFilename: String?

    init(
        mediaType: CatalogMediaType,
        imdbId: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        query: String? = nil,
        matchImdb: Bool? = nil,
        languages: [String]? = nil,
        videoFilename: String? = nil
    ) {
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.season = season
        self.episode = episode
        self.query = query
        self.matchImdb = matchImdb
        self.languages = languages
        self.videoFilename = videoFilename
    }

    private enum CodingKeys: String, CodingKey {
        case mediaType, imdbId, season, episode, query, matchImdb, languages, videoFilename
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(mediaType, forKey: .mediaType)
        if let imdbId, !imdbId.isEmpty { try c.encode(imdbId, forKey: .imdbId) }
        if let season { try c.encode(season, forKey: .season) }
        if let episode { try c.encode(episode, forKey: .episode) }
        if let query, !query.isEmpty { try c.encode(query, forKey: .query) }
        if let matchImdb { try c.encode(matchImdb, forKey: .matchImdb) }
        if let languages, !languages.isEmpty { try c.encode(languages, forKey: .languages) }
        if let videoFilename, !videoFilename.isEmpty { try c.encode(videoFilename, forKey: .videoFilename) }
    }
}

struct SubtitleSearchResponse: Codable, Equatable, Sendable {
    let provider: String
    let languages: [String]
    let matchImdb: Bool
    let queryUsed: String?
    let results: [SubtitleCandidateDTO]

    init(
        provider: String = "opensubtitles",
        languages: [String] = [],
        matchImdb: Bool = true,
        queryUsed: String? = nil,
        results: [SubtitleCandidateDTO] = []
    ) {
        self.provider = provider
        self.languages = languages
        self.matchImdb = matchImdb
        self.queryUsed = queryUsed
        self.results = results
    }

    private enum CodingKeys: String, CodingKey {
        case provider, languages, matchImdb, queryUsed, results
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? "opensubtitles"
        languages = (try? c.decodeIfPresent([String].self, forKey: .languages)) ?? []
        matchImdb = try c.decodeIfPresent(Bool.self, forKey: .matchImdb) ?? true
        queryUsed = try c.decodeIfPresent(String.self, forKey: .queryUsed)
        results = (try? c.decodeIfPresent([SubtitleCandidateDTO].self, forKey: .results)) ?? []
    }
}

struct BatchSubtitleEpisodeInput: Encodable, Equatable, Sendable {
    let episode: Int
    let videoFilename: String?
    let targetKey: String?
    let downloadId: Int?
    let videoPath: String?

    init(
        episode: Int,
        videoFilename: String? = nil,
        targetKey: String? = nil,
        downloadId: Int? = nil,
        videoPath: String? = nil
    ) {
        self.episode = episode
        self.videoFilename = videoFilename
        self.targetKey = targetKey
        self.downloadId = downloadId
        self.videoPath = videoPath
    }

    private enum CodingKeys: String, CodingKey {
        case episode, videoFilename, targetKey, downloadId, videoPath
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(episode, forKey: .episode)
        if let videoFilename, !videoFilename.isEmpty { try c.encode(videoFilename, forKey: .videoFilename) }
        if let targetKey, !targetKey.isEmpty { try c.encode(targetKey, forKey: .targetKey) }
        if let downloadId, downloadId > 0 { try c.encode(downloadId, forKey: .downloadId) }
        if let videoPath, !videoPath.isEmpty { try c.encode(videoPath, forKey: .videoPath) }
    }
}

struct BatchSubtitleMatchRequestPayload: Encodable, Equatable, Sendable {
    let imdbId: String
    let season: Int
    let languages: [String]?
    let releaseHint: String?
    let matchImdb: Bool?
    let episodes: [BatchSubtitleEpisodeInput]

    init(
        imdbId: String,
        season: Int,
        languages: [String]? = nil,
        releaseHint: String? = nil,
        matchImdb: Bool? = nil,
        episodes: [BatchSubtitleEpisodeInput]
    ) {
        self.imdbId = imdbId
        self.season = season
        self.languages = languages
        self.releaseHint = releaseHint
        self.matchImdb = matchImdb
        self.episodes = episodes
    }

    private enum CodingKeys: String, CodingKey {
        case imdbId, season, languages, releaseHint, matchImdb, episodes
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(imdbId, forKey: .imdbId)
        try c.encode(season, forKey: .season)
        if let languages, !languages.isEmpty { try c.encode(languages, forKey: .languages) }
        if let releaseHint, !releaseHint.isEmpty { try c.encode(releaseHint, forKey: .releaseHint) }
        if let matchImdb { try c.encode(matchImdb, forKey: .matchImdb) }
        try c.encode(episodes, forKey: .episodes)
    }
}

struct BatchSubtitleEpisodeResult: Codable, Equatable, Sendable {
    let episode: Int
    let targetKey: String?
    let matchedSubtitle: SubtitleCandidateDTO?
    let matchedByLanguage: [String: SubtitleCandidateDTO?]
    let alternatives: [SubtitleCandidateDTO]
    let error: String?

    init(
        episode: Int,
        targetKey: String? = nil,
        matchedSubtitle: SubtitleCandidateDTO? = nil,
        matchedByLanguage: [String: SubtitleCandidateDTO?] = [:],
        alternatives: [SubtitleCandidateDTO] = [],
        error: String? = nil
    ) {
        self.episode = episode
        self.targetKey = targetKey
        self.matchedSubtitle = matchedSubtitle
        self.matchedByLanguage = matchedByLanguage
        self.alternatives = alternatives
        self.error = error
    }

    private enum CodingKeys: String, CodingKey {
        case episode, targetKey, matchedSubtitle, matchedByLanguage, alternatives, error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        episode = try c.decode(Int.self, forKey: .episode)
        targetKey = try c.decodeIfPresent(String.self, forKey: .targetKey)
        matchedSubtitle = try c.decodeIfPresent(SubtitleCandidateDTO.self, forKey: .matchedSubtitle)
        matchedByLanguage = (try? c.decodeIfPresent([String: SubtitleCandidateDTO?].self, forKey: .matchedByLanguage)) ?? [:]
        alternatives = (try? c.decodeIfPresent([SubtitleCandidateDTO].self, forKey: .alternatives)) ?? []
        error = try c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct BatchSubtitleMatchResponse: Codable, Equatable, Sendable {
    let provider: String
    let imdbId: String
    let season: Int
    let languages: [String]
    let results: [BatchSubtitleEpisodeResult]
    let totalMatched: Int
    let quota: SubtitleQuotaInfo

    init(
        provider: String = "opensubtitles",
        imdbId: String,
        season: Int,
        languages: [String],
        results: [BatchSubtitleEpisodeResult],
        totalMatched: Int,
        quota: SubtitleQuotaInfo = SubtitleQuotaInfo()
    ) {
        self.provider = provider
        self.imdbId = imdbId
        self.season = season
        self.languages = languages
        self.results = results
        self.totalMatched = totalMatched
        self.quota = quota
    }

    private enum CodingKeys: String, CodingKey {
        case provider, imdbId, season, languages, results, totalMatched, quota
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? "opensubtitles"
        imdbId = try c.decode(String.self, forKey: .imdbId)
        season = try c.decode(Int.self, forKey: .season)
        languages = (try? c.decodeIfPresent([String].self, forKey: .languages)) ?? []
        results = (try? c.decodeIfPresent([BatchSubtitleEpisodeResult].self, forKey: .results)) ?? []
        totalMatched = try c.decodeIfPresent(Int.self, forKey: .totalMatched) ?? 0
        quota = (try? c.decodeIfPresent(SubtitleQuotaInfo.self, forKey: .quota)) ?? SubtitleQuotaInfo()
    }
}

// MARK: - Standalone Subtitle Download Payloads / Responses

struct DownloadSubtitleItemPayload: Encodable, Equatable, Sendable {
    let provider: String
    let providerFileId: String
    let language: String
    let releaseName: String?
    let videoPath: String?
    let downloadId: Int?

    init(
        provider: String = "opensubtitles",
        providerFileId: String,
        language: String,
        releaseName: String? = nil,
        videoPath: String? = nil,
        downloadId: Int? = nil
    ) {
        self.provider = provider
        self.providerFileId = providerFileId
        self.language = language
        self.releaseName = releaseName
        self.videoPath = videoPath
        self.downloadId = downloadId
    }

    private enum CodingKeys: String, CodingKey {
        case provider, providerFileId, language, releaseName, videoPath, downloadId
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(provider, forKey: .provider)
        try c.encode(providerFileId, forKey: .providerFileId)
        try c.encode(language, forKey: .language)
        if let releaseName, !releaseName.isEmpty { try c.encode(releaseName, forKey: .releaseName) }
        if let videoPath, !videoPath.isEmpty { try c.encode(videoPath, forKey: .videoPath) }
        if let downloadId, downloadId > 0 { try c.encode(downloadId, forKey: .downloadId) }
    }
}

struct DownloadSubtitlesBatchPayload: Encodable, Equatable, Sendable {
    let items: [DownloadSubtitleItemPayload]
}

struct DownloadSubtitleItemResult: Codable, Equatable, Sendable {
    let status: DownloadSubtitleItemStatus
    let provider: String
    let providerFileId: String
    let language: String
    let `extension`: String?
    let downloadId: Int?
    let finalPath: String?
    let filename: String?
    let stagedPath: String?
    let deduplicated: Bool?
    let error: String?
    let code: String?

    init(
        status: DownloadSubtitleItemStatus,
        provider: String = "opensubtitles",
        providerFileId: String,
        language: String,
        extension: String? = nil,
        downloadId: Int? = nil,
        finalPath: String? = nil,
        filename: String? = nil,
        stagedPath: String? = nil,
        deduplicated: Bool? = nil,
        error: String? = nil,
        code: String? = nil
    ) {
        self.status = status
        self.provider = provider
        self.providerFileId = providerFileId
        self.language = language
        self.extension = `extension`
        self.downloadId = downloadId
        self.finalPath = finalPath
        self.filename = filename
        self.stagedPath = stagedPath
        self.deduplicated = deduplicated
        self.error = error
        self.code = code
    }

    private enum CodingKeys: String, CodingKey {
        case status, provider, providerFileId, language
        case `extension`
        case downloadId, finalPath, filename, stagedPath, deduplicated, error, code
    }
}

struct DownloadSubtitleSingleResponse: Codable, Equatable, Sendable {
    let result: DownloadSubtitleItemResult
    let quota: SubtitleQuotaInfo

    init(result: DownloadSubtitleItemResult, quota: SubtitleQuotaInfo = SubtitleQuotaInfo()) {
        self.result = result
        self.quota = quota
    }

    private enum CodingKeys: String, CodingKey {
        case result, quota
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        result = try c.decode(DownloadSubtitleItemResult.self, forKey: .result)
        quota = (try? c.decodeIfPresent(SubtitleQuotaInfo.self, forKey: .quota)) ?? SubtitleQuotaInfo()
    }
}

struct DownloadSubtitleBatchResponse: Codable, Equatable, Sendable {
    let results: [DownloadSubtitleItemResult]
    let warnings: [SubtitleWarningDTO]
    let quota: SubtitleQuotaInfo

    init(
        results: [DownloadSubtitleItemResult],
        warnings: [SubtitleWarningDTO] = [],
        quota: SubtitleQuotaInfo = SubtitleQuotaInfo()
    ) {
        self.results = results
        self.warnings = warnings
        self.quota = quota
    }

    private enum CodingKeys: String, CodingKey {
        case results, warnings, quota
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        results = (try? c.decodeIfPresent([DownloadSubtitleItemResult].self, forKey: .results)) ?? []
        warnings = (try? c.decodeIfPresent([SubtitleWarningDTO].self, forKey: .warnings)) ?? []
        quota = (try? c.decodeIfPresent(SubtitleQuotaInfo.self, forKey: .quota)) ?? SubtitleQuotaInfo()
    }
}
