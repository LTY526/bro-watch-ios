import Foundation

// MARK: - Collision Policy

enum CollisionPolicy: Equatable, Hashable, Sendable, Codable {
    case error
    case suffix
    case overwrite
    case unknown(String)

    static let selectableCases: [CollisionPolicy] = [.error, .suffix, .overwrite]

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "error": self = .error
        case "suffix": self = .suffix
        case "overwrite": self = .overwrite
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .error: "error"
        case .suffix: "suffix"
        case .overwrite: "overwrite"
        case .unknown(let value): value
        }
    }

    var displayLabel: String {
        switch self {
        case .error: "No-Clobber (Error)"
        case .suffix: "Keep Both (Suffix)"
        case .overwrite: "Overwrite Existing"
        case .unknown(let value): value.capitalized
        }
    }

    var shortLabel: String {
        switch self {
        case .error: "No-Clobber"
        case .suffix: "Suffix"
        case .overwrite: "Overwrite"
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

// MARK: - Media Roots & Directory Browsing

struct MediaRootInfo: Codable, Equatable, Hashable, Identifiable, Sendable {
    let path: String
    let exists: Bool
    let writable: Bool

    var id: String { path }
}

struct MediaRootsResponse: Codable, Equatable, Sendable {
    let roots: [MediaRootInfo]
    let mode: String?
    let browseFilesystemAllowed: Bool?

    init(
        roots: [MediaRootInfo],
        mode: String? = nil,
        browseFilesystemAllowed: Bool? = nil
    ) {
        self.roots = roots
        self.mode = mode
        self.browseFilesystemAllowed = browseFilesystemAllowed
    }

    var isDynamicMode: Bool {
        mode == "dynamic"
    }

    var canBrowseFilesystem: Bool {
        browseFilesystemAllowed ?? false
    }
}

struct MediaDirEntry: Codable, Equatable, Hashable, Identifiable, Sendable {
    let name: String
    let path: String
    let type: String
    let sizeBytes: Int64?

    var id: String { path }
}

struct FolderBreadcrumb: Equatable, Hashable, Identifiable, Sendable {
    let label: String
    let path: String

    var id: String { path }
}

struct BrowseMediaResult: Codable, Equatable, Sendable {
    let path: String
    let mountRoot: String
    let parentPath: String?
    let directories: [MediaDirEntry]
    let files: [MediaDirEntry]

    var visibleDirectories: [MediaDirEntry] {
        directories.filter { $0.name != ".incomplete" }
    }

    var breadcrumbs: [FolderBreadcrumb] {
        var segments: [FolderBreadcrumb] = [
            FolderBreadcrumb(label: mountRoot, path: mountRoot)
        ]
        if path == mountRoot {
            return segments
        }
        guard path.hasPrefix(mountRoot) else {
            return segments
        }
        let remainder = path.dropFirst(mountRoot.count).drop(while: { $0 == "/" })
        guard !remainder.isEmpty else {
            return segments
        }
        var acc = mountRoot
        while acc.count > 1 && acc.hasSuffix("/") {
            acc.removeLast()
        }
        for part in remainder.split(separator: "/").map(String.init) where !part.isEmpty {
            acc = acc == "/" ? "/\(part)" : "\(acc)/\(part)"
            segments.append(FolderBreadcrumb(label: part, path: acc))
        }
        return segments
    }
}

struct CreateMediaDirPayload: Encodable, Equatable, Sendable {
    let parentPath: String
    let name: String
}

struct CreatedMediaDirResult: Codable, Equatable, Sendable {
    let path: String
    let mountRoot: String
    let name: String
}

// MARK: - Path Preview & Last Destination

struct DetectedSeriesNamingSummary: Codable, Equatable, Sendable {
    let style: String
    let seasonFolderPattern: String
    let sampleFilename: String
    let sampleCount: Int
    let summary: String
}

struct PreviewPathPayload: Encodable, Equatable, Sendable {
    let baseDir: String
    let mediaType: CatalogMediaType
    let title: String
    let year: String?
    let season: Int?
    let episode: Int?
    let episodeTitle: String?
    let originalFilename: String?
    let `extension`: String?
    let useJellyfinNaming: Bool
    let smartNaming: Bool?
    let collisionPolicy: CollisionPolicy
    let fileRole: DownloadFileRole?

    init(
        baseDir: String,
        mediaType: CatalogMediaType,
        title: String,
        year: String?,
        season: Int?,
        episode: Int?,
        episodeTitle: String?,
        originalFilename: String?,
        extension: String?,
        useJellyfinNaming: Bool,
        smartNaming: Bool?,
        collisionPolicy: CollisionPolicy,
        fileRole: DownloadFileRole? = nil
    ) {
        self.baseDir = baseDir
        self.mediaType = mediaType
        self.title = title
        self.year = year
        self.season = season
        self.episode = episode
        self.episodeTitle = episodeTitle
        self.originalFilename = originalFilename
        self.extension = `extension`
        self.useJellyfinNaming = useJellyfinNaming
        self.smartNaming = smartNaming
        self.collisionPolicy = collisionPolicy
        self.fileRole = fileRole
    }

    private enum CodingKeys: String, CodingKey {
        case baseDir, mediaType, title, year, season, episode, episodeTitle
        case originalFilename, `extension`, useJellyfinNaming, smartNaming, collisionPolicy
        case fileRole
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(baseDir, forKey: .baseDir)
        try container.encode(mediaType, forKey: .mediaType)
        try container.encode(title, forKey: .title)
        if let year {
            try container.encode(year, forKey: .year)
        }
        if let season {
            try container.encode(season, forKey: .season)
        }
        if let episode {
            try container.encode(episode, forKey: .episode)
        }
        if let episodeTitle {
            try container.encode(episodeTitle, forKey: .episodeTitle)
        }
        if let originalFilename {
            try container.encode(originalFilename, forKey: .originalFilename)
        }
        if let ext = `extension` {
            try container.encode(ext, forKey: .extension)
        }
        try container.encode(useJellyfinNaming, forKey: .useJellyfinNaming)
        if let smartNaming {
            try container.encode(smartNaming, forKey: .smartNaming)
        }
        try container.encode(collisionPolicy, forKey: .collisionPolicy)
        if let fileRole {
            try container.encode(fileRole, forKey: .fileRole)
        }
    }
}

struct PreviewPathResponse: Codable, Equatable, Sendable {
    let mountRoot: String
    let baseDir: String
    let directoryPath: String
    let filename: String
    let fullPath: String
    let relativePath: String
    let exists: Bool
    let collision: Bool
    let resolvedPath: String
    let detectedNaming: DetectedSeriesNamingSummary?
}

struct LastDestinationInfo: Codable, Equatable, Sendable {
    let destinationBaseDir: String
    let useJellyfinNaming: Bool
    let smartNaming: Bool?
    let updatedAt: Int64
}

struct LastDestinationResponse: Codable, Equatable, Sendable {
    let lastDestination: LastDestinationInfo?
}

// MARK: - Narrow Read-Only Settings Subset (Conflict-Isolated from T08)

struct DownloadLibraryRootPreset: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let label: String
    let containerPath: String
    let jellyfinPath: String?
}

struct DownloadDefaultsSettings: Codable, Equatable, Sendable {
    let cachedOnlyDefault: Bool
    let jellyfinNamingEnabled: Bool
    let jellyfinEnabled: Bool
    let libraryRoots: [DownloadLibraryRootPreset]
    let hasOpensubtitlesApiKey: Bool
    let subtitlePreferredLanguages: [String]
    let hasAIOStreamsUrl: Bool
    let openlistEnabled: Bool
    let openlistUrl: String?
    let openlistDownloadMode: OpenListDownloadMode

    init(
        cachedOnlyDefault: Bool = true,
        jellyfinNamingEnabled: Bool = true,
        jellyfinEnabled: Bool = false,
        libraryRoots: [DownloadLibraryRootPreset] = [],
        hasOpensubtitlesApiKey: Bool = false,
        subtitlePreferredLanguages: [String] = SettingsPayloadBuilder.defaultSubtitlePreferredLanguages,
        hasAIOStreamsUrl: Bool = false,
        openlistEnabled: Bool = false,
        openlistUrl: String? = nil,
        openlistDownloadMode: OpenListDownloadMode = .proxy
    ) {
        self.cachedOnlyDefault = cachedOnlyDefault
        self.jellyfinNamingEnabled = jellyfinNamingEnabled
        self.jellyfinEnabled = jellyfinEnabled
        self.libraryRoots = libraryRoots
        self.hasOpensubtitlesApiKey = hasOpensubtitlesApiKey
        self.subtitlePreferredLanguages = subtitlePreferredLanguages
        self.hasAIOStreamsUrl = hasAIOStreamsUrl
        self.openlistEnabled = openlistEnabled
        self.openlistUrl = openlistUrl
        self.openlistDownloadMode = openlistDownloadMode
    }

    private enum CodingKeys: String, CodingKey {
        case cachedOnlyDefault, jellyfinNamingEnabled, jellyfinEnabled, libraryRoots
        case hasOpensubtitlesApiKey, subtitlePreferredLanguages
        case hasAIOStreamsUrl, openlistEnabled, openlistUrl, openlistDownloadMode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cachedOnlyDefault = (try? container.decodeIfPresent(Bool.self, forKey: .cachedOnlyDefault)) ?? true
        jellyfinNamingEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .jellyfinNamingEnabled)) ?? true
        jellyfinEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .jellyfinEnabled)) ?? false
        libraryRoots = (try? container.decodeIfPresent([DownloadLibraryRootPreset].self, forKey: .libraryRoots)) ?? []
        hasOpensubtitlesApiKey = (try? container.decodeIfPresent(Bool.self, forKey: .hasOpensubtitlesApiKey)) ?? false
        subtitlePreferredLanguages = (try? container.decodeIfPresent([String].self, forKey: .subtitlePreferredLanguages))
            ?? SettingsPayloadBuilder.defaultSubtitlePreferredLanguages
        hasAIOStreamsUrl = (try? container.decodeIfPresent(Bool.self, forKey: .hasAIOStreamsUrl)) ?? false
        openlistEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .openlistEnabled)) ?? false
        openlistUrl = try? container.decodeIfPresent(String.self, forKey: .openlistUrl)
        openlistDownloadMode = (try? container.decodeIfPresent(OpenListDownloadMode.self, forKey: .openlistDownloadMode)) ?? .proxy
    }
}

struct DownloadDefaultsSettingsResponse: Codable, Equatable, Sendable {
    let settings: DownloadDefaultsSettings
}
