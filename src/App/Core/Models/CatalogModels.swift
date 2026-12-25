import CryptoKit
import Foundation

// MARK: - Catalog & Discover DTOs

enum CatalogMediaType: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case movie
    case series

    var displayName: String {
        switch self {
        case .movie: "Movie"
        case .series: "TV Series"
        }
    }

    var pluralDisplayName: String {
        switch self {
        case .movie: "Movies"
        case .series: "TV Series"
        }
    }

    var systemImage: String {
        switch self {
        case .movie: "film"
        case .series: "tv"
        }
    }
}

enum CatalogSearchType: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case all
    case movie
    case series

    var displayLabel: String {
        switch self {
        case .all: "All"
        case .movie: "Movies"
        case .series: "Series"
        }
    }
}

enum DiscoverCatalogId: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case top
    case imdbRating
    case year

    var displayLabel: String {
        switch self {
        case .top: "Popular"
        case .imdbRating: "Featured / Top Rated"
        case .year: "New / By Year"
        }
    }
}

struct CatalogSearchCard: Codable, Equatable, Hashable, Identifiable, Sendable {
    let imdbId: String
    let mediaType: CatalogMediaType
    let title: String
    let year: String?
    let posterUrl: String?
    let overview: String?

    var id: String { "\(mediaType.rawValue):\(imdbId)" }

    init(
        imdbId: String,
        mediaType: CatalogMediaType,
        title: String,
        year: String?,
        posterUrl: String?,
        overview: String? = nil
    ) {
        self.imdbId = imdbId
        self.mediaType = mediaType
        self.title = title
        self.year = year
        self.posterUrl = posterUrl
        self.overview = overview
    }

    private enum CodingKeys: String, CodingKey {
        case imdbId, mediaType, title, year, posterUrl, overview
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        imdbId = try container.decode(String.self, forKey: .imdbId)
        mediaType = try container.decode(CatalogMediaType.self, forKey: .mediaType)
        title = try container.decode(String.self, forKey: .title)
        if let yearString = try? container.decodeIfPresent(String.self, forKey: .year) {
            let trimmed = yearString.trimmingCharacters(in: .whitespacesAndNewlines)
            year = trimmed.isEmpty ? nil : trimmed
        } else if let yearInt = try? container.decodeIfPresent(Int.self, forKey: .year) {
            year = String(yearInt)
        } else {
            year = nil
        }
        let rawPoster = try? container.decodeIfPresent(String.self, forKey: .posterUrl)
        let trimmedPoster = rawPoster?.trimmingCharacters(in: .whitespacesAndNewlines)
        posterUrl = (trimmedPoster?.isEmpty == false) ? trimmedPoster : nil
        overview = try? container.decodeIfPresent(String.self, forKey: .overview)
    }
}

struct CatalogSearchResponse: Codable, Equatable, Sendable {
    let query: String
    let type: CatalogSearchType
    let results: [CatalogSearchCard]
}

struct DiscoverCatalogDefinition: Codable, Equatable, Hashable, Sendable {
    let mediaType: CatalogMediaType
    let catalogId: DiscoverCatalogId
    let name: String
    let requiresGenre: Bool
    let genres: [String]
    let supportsSkip: Bool
}

struct DiscoverManifestResponse: Codable, Equatable, Sendable {
    let catalogs: [DiscoverCatalogDefinition]
}

struct DiscoverBrowseResponse: Codable, Equatable, Sendable {
    let type: CatalogMediaType
    let catalogId: DiscoverCatalogId
    let genre: String?
    let skip: Int
    let items: [CatalogSearchCard]
    let hasMore: Bool
}

struct UserCatalogShelf: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let mediaType: CatalogMediaType
    let catalogId: DiscoverCatalogId
    let genre: String?
    let label: String?
    let enabled: Bool
}

struct UserCatalogPreferences: Codable, Equatable, Sendable {
    let shelves: [UserCatalogShelf]
    let isDefault: Bool
    let updatedAt: Int64?
}

struct CatalogPreferencesResponse: Codable, Equatable, Sendable {
    let preferences: UserCatalogPreferences
}

struct UpdateCatalogPreferencesPayload: Codable, Equatable, Sendable {
    let shelves: [UserCatalogShelf]
}

// MARK: - Title Metadata & Seasons DTOs

struct CatalogEpisodeDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let stremioId: String
    let season: Int
    let episode: Int
    let title: String
    let overview: String?
    let thumbnailUrl: String?
    let released: String?
    let isUnreleased: Bool

    var id: String { stremioId }
    var key: EpisodeKey { EpisodeKey(season: season, episode: episode) }
}

struct CatalogSeasonDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let season: Int
    let label: String
    let isSpecials: Bool
    let episodeCount: Int
    let episodes: [CatalogEpisodeDTO]

    var id: Int { season }
}

struct CatalogMetaDTO: Codable, Equatable, Sendable {
    let imdbId: String
    let mediaType: CatalogMediaType
    let title: String
    let year: String?
    let posterUrl: String?
    let backgroundUrl: String?
    let overview: String?
    let genres: [String]
    let imdbRating: String?
    let runtime: String?
    let status: String?
    let country: String?
    let awards: String?
    let cast: [String]
    let directors: [String]
    let writers: [String]
    let seasons: [CatalogSeasonDTO]?
    let warnings: [String]?

    var totalEpisodeCount: Int {
        TitleCatalogUtils.totalEpisodeCount(in: seasons)
    }

    var hasEpisodes: Bool {
        totalEpisodeCount > 0
    }

    private enum CodingKeys: String, CodingKey {
        case imdbId, mediaType, title, year, posterUrl, backgroundUrl, overview
        case genres, imdbRating, runtime, status, country, awards
        case cast, directors, writers, seasons, warnings
    }

    init(
        imdbId: String,
        mediaType: CatalogMediaType,
        title: String,
        year: String?,
        posterUrl: String?,
        backgroundUrl: String?,
        overview: String?,
        genres: [String],
        imdbRating: String?,
        runtime: String?,
        status: String?,
        country: String?,
        awards: String?,
        cast: [String],
        directors: [String],
        writers: [String],
        seasons: [CatalogSeasonDTO]? = nil,
        warnings: [String]? = nil
    ) {
        self.imdbId = imdbId
        self.mediaType = mediaType
        self.title = title
        self.year = year
        self.posterUrl = posterUrl
        self.backgroundUrl = backgroundUrl
        self.overview = overview
        self.genres = genres
        self.imdbRating = imdbRating
        self.runtime = runtime
        self.status = status
        self.country = country
        self.awards = awards
        self.cast = cast
        self.directors = directors
        self.writers = writers
        self.seasons = seasons
        self.warnings = warnings
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        imdbId = try container.decode(String.self, forKey: .imdbId)
        mediaType = try container.decode(CatalogMediaType.self, forKey: .mediaType)
        title = try container.decode(String.self, forKey: .title)
        if let yearString = try? container.decodeIfPresent(String.self, forKey: .year) {
            let trimmed = yearString.trimmingCharacters(in: .whitespacesAndNewlines)
            year = trimmed.isEmpty ? nil : trimmed
        } else if let yearInt = try? container.decodeIfPresent(Int.self, forKey: .year) {
            year = String(yearInt)
        } else {
            year = nil
        }
        posterUrl = try container.decodeIfPresent(String.self, forKey: .posterUrl)
        backgroundUrl = try container.decodeIfPresent(String.self, forKey: .backgroundUrl)
        overview = try container.decodeIfPresent(String.self, forKey: .overview)
        genres = (try? container.decodeIfPresent([String].self, forKey: .genres)) ?? []
        imdbRating = try container.decodeIfPresent(String.self, forKey: .imdbRating)
        runtime = try container.decodeIfPresent(String.self, forKey: .runtime)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        country = try container.decodeIfPresent(String.self, forKey: .country)
        awards = try container.decodeIfPresent(String.self, forKey: .awards)
        cast = (try? container.decodeIfPresent([String].self, forKey: .cast)) ?? []
        directors = (try? container.decodeIfPresent([String].self, forKey: .directors)) ?? []
        writers = (try? container.decodeIfPresent([String].self, forKey: .writers)) ?? []
        seasons = try container.decodeIfPresent([CatalogSeasonDTO].self, forKey: .seasons)
        warnings = try container.decodeIfPresent([String].self, forKey: .warnings)
    }
}

struct CatalogMetaResponse: Codable, Equatable, Sendable {
    let meta: CatalogMetaDTO
}

// MARK: - Library Availability DTOs

struct EpisodeKey: Hashable, Equatable, Sendable {
    let season: Int
    let episode: Int
}

struct AvailableEpisode: Codable, Equatable, Hashable, Sendable {
    let season: Int
    let episode: Int

    var key: EpisodeKey { EpisodeKey(season: season, episode: episode) }
}

enum LibraryAvailabilitySource: Equatable, Hashable, Sendable, Codable {
    case jellyfin
    case local
    case hybrid
    case unknown(String)

    init(rawValue: String) {
        switch rawValue {
        case "jellyfin": self = .jellyfin
        case "local": self = .local
        case "hybrid": self = .hybrid
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .jellyfin: "jellyfin"
        case .local: "local"
        case .hybrid: "hybrid"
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

struct LibraryAvailabilityResult: Codable, Equatable, Sendable {
    let imdbId: String
    let inLibrary: Bool
    let movieAvailable: Bool
    let episodes: [AvailableEpisode]
    let source: LibraryAvailabilitySource
}

// MARK: - Request Creation DTOs

struct CreateRequestEpisodePayload: Codable, Equatable, Hashable, Sendable {
    let season: Int
    let episode: Int
    let episodeTitle: String?

    private enum CodingKeys: String, CodingKey {
        case season, episode, episodeTitle
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(season, forKey: .season)
        try container.encode(episode, forKey: .episode)
        if let episodeTitle, !episodeTitle.isEmpty {
            try container.encode(episodeTitle, forKey: .episodeTitle)
        }
    }
}

struct CreateRequestNotifyTargetPayload: Codable, Equatable, Hashable, Sendable {
    let channel: String
    let target: String
}

struct CreateRequestPayload: Codable, Equatable, Sendable {
    let mediaType: CatalogMediaType
    let imdbId: String
    let title: String
    let year: String?
    let posterUrl: String?
    let note: String?
    let episodes: [CreateRequestEpisodePayload]?
    let notifyTargets: [CreateRequestNotifyTargetPayload]?

    static func movie(
        imdbId: String,
        title: String,
        year: String?,
        posterUrl: String?,
        note: String?,
        notifyTargets: [CreateRequestNotifyTargetPayload]?
    ) -> CreateRequestPayload {
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedNote = (trimmedNote?.isEmpty == false) ? String(trimmedNote!.prefix(1000)) : nil
        let normalizedTargets = (notifyTargets?.isEmpty == false) ? notifyTargets : nil
        return CreateRequestPayload(
            mediaType: .movie,
            imdbId: imdbId.trimmingCharacters(in: .whitespacesAndNewlines),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            year: year?.trimmingCharacters(in: .whitespacesAndNewlines),
            posterUrl: sanitizedHttpURL(posterUrl),
            note: normalizedNote,
            episodes: nil,
            notifyTargets: normalizedTargets
        )
    }

    static func series(
        imdbId: String,
        title: String,
        year: String?,
        posterUrl: String?,
        note: String?,
        episodes: [CreateRequestEpisodePayload],
        notifyTargets: [CreateRequestNotifyTargetPayload]?
    ) -> CreateRequestPayload {
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedNote = (trimmedNote?.isEmpty == false) ? String(trimmedNote!.prefix(1000)) : nil
        let normalizedTargets = (notifyTargets?.isEmpty == false) ? notifyTargets : nil
        return CreateRequestPayload(
            mediaType: .series,
            imdbId: imdbId.trimmingCharacters(in: .whitespacesAndNewlines),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            year: year?.trimmingCharacters(in: .whitespacesAndNewlines),
            posterUrl: sanitizedHttpURL(posterUrl),
            note: normalizedNote,
            episodes: episodes,
            notifyTargets: normalizedTargets
        )
    }

    private enum CodingKeys: String, CodingKey {
        case mediaType, imdbId, title, year, posterUrl, note, episodes, notifyTargets
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mediaType, forKey: .mediaType)
        try container.encode(imdbId, forKey: .imdbId)
        try container.encode(title, forKey: .title)
        if let year, !year.isEmpty {
            try container.encode(year, forKey: .year)
        }
        if let posterUrl, !posterUrl.isEmpty {
            try container.encode(posterUrl, forKey: .posterUrl)
        }
        if let note, !note.isEmpty {
            try container.encode(note, forKey: .note)
        }
        if let episodes {
            try container.encode(episodes, forKey: .episodes)
        }
        if let notifyTargets, !notifyTargets.isEmpty {
            try container.encode(notifyTargets, forKey: .notifyTargets)
        }
    }

    private static func sanitizedHttpURL(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return trimmed
    }
}

/// Lightweight subset of the server's `RequestDTO` returned inside `CreateRequestResponse`.
/// Avoids duplicating `T06`'s full `RequestDTO` type while tolerating extra server fields and `null`.
struct CreatedRequestSummaryDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let mediaType: CatalogMediaType
    let imdbId: String
    let title: String
    let status: String
    let version: Int?
}

struct CreateRequestResponse: Codable, Equatable, Sendable {
    let request: CreatedRequestSummaryDTO?
    let addedCount: Int
    let skippedDuplicateCount: Int
    let skippedLibraryCount: Int
    let creditSummary: CreditSummaryDTO?
}

// MARK: - Catalog Shelf Utilities (Mirrors server catalog-preferences.ts + web discover.utils.ts)

enum AddCustomShelfError: Error, Equatable, LocalizedError, Sendable {
    case maxShelvesReached(Int)
    case duplicateShelf
    case invalidGenre
    case invalidLabel

    var errorDescription: String? {
        switch self {
        case .maxShelvesReached(let max):
            "You can configure at most \(max) shelves."
        case .duplicateShelf:
            "This catalog shelf is already in your list."
        case .invalidGenre:
            "Select a valid genre or 4-digit year (1880-2100)."
        case .invalidLabel:
            "Custom label must be at most \(CatalogShelfUtils.maxLabelLength) characters without control characters."
        }
    }
}

enum AddCustomShelfResult: Equatable, Sendable {
    case success(shelves: [UserCatalogShelf], added: UserCatalogShelf)
    case failure(AddCustomShelfError)
}

struct ManifestGenreOption: Equatable, Hashable, Identifiable, Sendable {
    let value: String
    let label: String

    var id: String { value }
}

enum CatalogShelfUtils: Sendable {
    static let discoverShelfPreviewLimit = 15
    static let minShelves = 1
    static let maxShelves = 12
    static let maxShelfIDLength = 64
    static let maxLabelLength = 80
    static let maxGenreLength = 100
    static let minCatalogYear = 1880
    static let maxCatalogYear = 2100

    static func areShelvesEqual(_ lhs: [UserCatalogShelf], _ rhs: [UserCatalogShelf]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (left, right) in zip(lhs, rhs) {
            let leftGenre = left.genre?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rightGenre = right.genre?.trimmingCharacters(in: .whitespacesAndNewlines)
            let leftLabel = left.label?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rightLabel = right.label?.trimmingCharacters(in: .whitespacesAndNewlines)
            let normLeftGenre = (leftGenre?.isEmpty == false) ? leftGenre : nil
            let normRightGenre = (rightGenre?.isEmpty == false) ? rightGenre : nil
            let normLeftLabel = (leftLabel?.isEmpty == false) ? leftLabel : nil
            let normRightLabel = (rightLabel?.isEmpty == false) ? rightLabel : nil

            if left.id != right.id
                || left.mediaType != right.mediaType
                || left.catalogId != right.catalogId
                || normLeftGenre != normRightGenre
                || normLeftLabel != normRightLabel
                || left.enabled != right.enabled {
                return false
            }
        }
        return true
    }

    static func shelfSubtitle(for shelf: UserCatalogShelf) -> String {
        let catalogName = shelf.catalogId.displayLabel
        let trimmedGenre = shelf.genre?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if shelf.catalogId == .year {
            if trimmedGenre.isEmpty || trimmedGenre.lowercased() == "current" {
                return "\(catalogName) · Current Year"
            }
            return "\(catalogName) · \(trimmedGenre)"
        }
        return trimmedGenre.isEmpty ? "\(catalogName) · All Genres" : "\(catalogName) · \(trimmedGenre)"
    }

    static func resolveShelfTitle(_ shelf: UserCatalogShelf, resolvedYear: String? = nil) -> String {
        if let customLabel = shelf.label?.trimmingCharacters(in: .whitespacesAndNewlines), !customLabel.isEmpty {
            return customLabel
        }

        let mediaNoun = shelf.mediaType.pluralDisplayName
        let genre = shelf.genre?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedGenre = (genre?.isEmpty == false) ? genre : nil

        switch shelf.catalogId {
        case .year:
            if normalizedGenre == nil || normalizedGenre?.lowercased() == "current" {
                if let resolved = resolvedYear?.trimmingCharacters(in: .whitespacesAndNewlines),
                   isValidCatalogYear(resolved) {
                    return "New \(mediaNoun) (\(resolved))"
                }
                return "New \(mediaNoun)"
            }
            return "\(mediaNoun) (\(normalizedGenre!))"
        case .imdbRating:
            if let normalizedGenre {
                return "Top Rated \(normalizedGenre) \(mediaNoun)"
            }
            return "Top Rated \(mediaNoun)"
        case .top:
            if let normalizedGenre {
                return "\(normalizedGenre) \(mediaNoun)"
            }
            return "Popular \(mediaNoun)"
        }
    }

    static func enabledShelves(_ shelves: [UserCatalogShelf]) -> [UserCatalogShelf] {
        shelves.filter(\.enabled)
    }

    static func filterShelves(_ shelves: [UserCatalogShelf], by filter: CatalogSearchType) -> [UserCatalogShelf] {
        switch filter {
        case .all: shelves
        case .movie: shelves.filter { $0.mediaType == .movie }
        case .series: shelves.filter { $0.mediaType == .series }
        }
    }

    static func shelfQueryKey(
        mediaType: CatalogMediaType,
        catalogId: DiscoverCatalogId,
        genre: String?
    ) -> String {
        let normalizedGenre = genre?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return "\(mediaType.rawValue)::\(catalogId.rawValue)::\(normalizedGenre)"
    }

    static func hasDuplicateShelf(
        in shelves: [UserCatalogShelf],
        mediaType: CatalogMediaType,
        catalogId: DiscoverCatalogId,
        genre: String?
    ) -> Bool {
        let candidate = shelfQueryKey(mediaType: mediaType, catalogId: catalogId, genre: genre)
        return shelves.contains {
            shelfQueryKey(mediaType: $0.mediaType, catalogId: $0.catalogId, genre: $0.genre) == candidate
        }
    }

    static func isValidCatalogYear(_ value: String) -> Bool {
        guard value.count == 4, value.allSatisfy(\.isASCII), value.allSatisfy(\.isNumber),
              let numeric = Int(value) else {
            return false
        }
        return numeric >= minCatalogYear && numeric <= maxCatalogYear
    }

    static func containsControlCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (scalar.value < 0x20) || (scalar.value == 0x7F)
        }
    }

    static func reorderShelf(_ shelves: [UserCatalogShelf], fromIndex: Int, toIndex: Int) -> [UserCatalogShelf] {
        guard fromIndex >= 0, toIndex >= 0, fromIndex < shelves.count, toIndex < shelves.count, fromIndex != toIndex else {
            return shelves
        }
        var next = shelves
        let moved = next.remove(at: fromIndex)
        next.insert(moved, at: toIndex)
        return next
    }

    static func moveShelves(_ shelves: [UserCatalogShelf], fromOffsets: IndexSet, toOffset: Int) -> [UserCatalogShelf] {
        var next = shelves
        var moved: [UserCatalogShelf] = []
        for index in fromOffsets.sorted(by: >) {
            moved.insert(next.remove(at: index), at: 0)
        }
        let adjustedDestination = toOffset - fromOffsets.filter { $0 < toOffset }.count
        let clampedDestination = max(0, min(adjustedDestination, next.count))
        next.insert(contentsOf: moved, at: clampedDestination)
        return next
    }

    static func toggleShelfEnabled(_ shelves: [UserCatalogShelf], id: String, enabled: Bool? = nil) -> [UserCatalogShelf] {
        shelves.map { shelf in
            guard shelf.id == id else { return shelf }
            return UserCatalogShelf(
                id: shelf.id,
                mediaType: shelf.mediaType,
                catalogId: shelf.catalogId,
                genre: shelf.genre,
                label: shelf.label,
                enabled: enabled ?? !shelf.enabled
            )
        }
    }

    static func removeShelf(_ shelves: [UserCatalogShelf], id: String, minCount: Int = minShelves) -> [UserCatalogShelf] {
        guard shelves.count > max(0, minCount), shelves.contains(where: { $0.id == id }) else {
            return shelves
        }
        return shelves.filter { $0.id != id }
    }

    static func generateCustomShelfId(
        existingShelves: [UserCatalogShelf],
        mediaType: CatalogMediaType,
        catalogId: DiscoverCatalogId,
        genre: String?
    ) -> String {
        let existingIDs = Set(existingShelves.map { $0.id.trimmingCharacters(in: .whitespacesAndNewlines) })
        let rawGenre = genre?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let genreSlug = rawGenre
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))

        let rawBase = genreSlug.isEmpty
            ? "custom-\(mediaType.rawValue)-\(catalogId.rawValue)"
            : "custom-\(mediaType.rawValue)-\(catalogId.rawValue)-\(genreSlug)"
        let trimmedBase = String(rawBase.prefix(maxShelfIDLength))
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let base = trimmedBase.isEmpty ? "custom-shelf" : trimmedBase

        if !existingIDs.contains(base) {
            return base
        }

        for suffix in 2..<10_000 {
            let suffixText = "-\(suffix)"
            let prefix = String(base.prefix(max(1, maxShelfIDLength - suffixText.count)))
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            let candidate = "\(prefix.isEmpty ? "custom" : prefix)\(suffixText)"
            if !existingIDs.contains(candidate) {
                return candidate
            }
        }
        return "custom-\(UUID().uuidString.prefix(12).lowercased())"
    }

    static func addCustomShelf(
        to shelves: [UserCatalogShelf],
        mediaType: CatalogMediaType,
        catalogId: DiscoverCatalogId,
        genre: String?,
        label: String?,
        enabled: Bool = true,
        maxCount: Int = maxShelves
    ) -> AddCustomShelfResult {
        let safeMax = max(minShelves, maxCount)
        if shelves.count >= safeMax {
            return .failure(.maxShelvesReached(safeMax))
        }

        if let genre, containsControlCharacters(genre) {
            return .failure(.invalidGenre)
        }
        let trimmedGenre = genre?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var normalizedGenre: String? = trimmedGenre.isEmpty ? nil : trimmedGenre

        if let g = normalizedGenre, g.count > maxGenreLength {
            return .failure(.invalidGenre)
        }

        if catalogId == .year {
            guard let g = normalizedGenre else {
                return .failure(.invalidGenre)
            }
            if g.lowercased() == "current" {
                normalizedGenre = "current"
            } else if !isValidCatalogYear(g) {
                return .failure(.invalidGenre)
            }
        }

        if let label, containsControlCharacters(label) {
            return .failure(.invalidLabel)
        }
        let trimmedLabel = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalizedLabel: String? = trimmedLabel.isEmpty ? nil : trimmedLabel
        if let l = normalizedLabel, l.count > maxLabelLength {
            return .failure(.invalidLabel)
        }

        if hasDuplicateShelf(in: shelves, mediaType: mediaType, catalogId: catalogId, genre: normalizedGenre) {
            return .failure(.duplicateShelf)
        }

        let added = UserCatalogShelf(
            id: generateCustomShelfId(
                existingShelves: shelves,
                mediaType: mediaType,
                catalogId: catalogId,
                genre: normalizedGenre
            ),
            mediaType: mediaType,
            catalogId: catalogId,
            genre: normalizedGenre,
            label: normalizedLabel,
            enabled: enabled
        )
        return .success(shelves: shelves + [added], added: added)
    }

    static func buildManifestGenreOptions(for catalog: DiscoverCatalogDefinition) -> [ManifestGenreOption] {
        var seen = Set<String>()
        var options: [ManifestGenreOption] = []

        if catalog.catalogId == .year || catalog.requiresGenre {
            options.append(ManifestGenreOption(value: "current", label: "Current Year (Dynamic)"))
            seen.insert("current")
            for raw in catalog.genres {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard isValidCatalogYear(trimmed), !seen.contains(trimmed) else { continue }
                seen.insert(trimmed)
                options.append(ManifestGenreOption(value: trimmed, label: trimmed))
            }
            return options
        }

        options.append(ManifestGenreOption(value: "", label: "All Genres"))
        seen.insert("")
        for raw in catalog.genres {
            guard !containsControlCharacters(raw) else { continue }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= maxGenreLength else { continue }
            let key = trimmed.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            options.append(ManifestGenreOption(value: trimmed, label: trimmed))
        }
        return options
    }

    static func buildPreferencesPayload(from shelves: [UserCatalogShelf]) -> UpdateCatalogPreferencesPayload {
        UpdateCatalogPreferencesPayload(
            shelves: shelves.map { shelf in
                let trimmedGenre = shelf.genre?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let normalizedGenre: String? = trimmedGenre.isEmpty
                    ? nil
                    : (shelf.catalogId == .year && trimmedGenre.lowercased() == "current" ? "current" : trimmedGenre)
                let trimmedLabel = shelf.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return UserCatalogShelf(
                    id: shelf.id.trimmingCharacters(in: .whitespacesAndNewlines),
                    mediaType: shelf.mediaType,
                    catalogId: shelf.catalogId,
                    genre: normalizedGenre,
                    label: trimmedLabel.isEmpty ? nil : trimmedLabel,
                    enabled: shelf.enabled
                )
            }
        )
    }

    static func mergeBrowseItems(
        existing: [CatalogSearchCard],
        incoming: [CatalogSearchCard]
    ) -> (items: [CatalogSearchCard], addedCount: Int) {
        var seen = Set<String>()
        var merged: [CatalogSearchCard] = []
        for item in existing {
            if seen.insert(item.imdbId).inserted {
                merged.append(item)
            }
        }
        var addedCount = 0
        for item in incoming {
            if seen.insert(item.imdbId).inserted {
                merged.append(item)
                addedCount += 1
            }
        }
        return (merged, addedCount)
    }
}

// MARK: - Title Detail & Season Helpers

enum TitleCatalogUtils: Sendable {
    static func sortedSeasons(_ seasons: [CatalogSeasonDTO]) -> [CatalogSeasonDTO] {
        seasons.sorted { lhs, rhs in
            if lhs.season == 0 && rhs.season != 0 { return false }
            if rhs.season == 0 && lhs.season != 0 { return true }
            return lhs.season < rhs.season
        }
    }

    static func sortedEpisodes(_ episodes: [CatalogEpisodeDTO]) -> [CatalogEpisodeDTO] {
        episodes.sorted { lhs, rhs in
            if lhs.season != rhs.season {
                if lhs.season == 0 { return false }
                if rhs.season == 0 { return true }
                return lhs.season < rhs.season
            }
            return lhs.episode < rhs.episode
        }
    }

    static func totalEpisodeCount(in seasons: [CatalogSeasonDTO]?) -> Int {
        (seasons ?? []).reduce(0) { $0 + $1.episodes.count }
    }

    static func imdbURL(for imdbId: String) -> URL? {
        let trimmed = imdbId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: #"^tt\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil else {
            return nil
        }
        return URL(string: "https://www.imdb.com/title/\(trimmed)/")
    }

    static func availableEpisodeKeys(from availability: LibraryAvailabilityResult?) -> Set<EpisodeKey> {
        guard let availability else { return [] }
        return Set(availability.episodes.map(\.key))
    }

    static func formatReleaseDate(_ raw: String?, locale: Locale = .current) -> String {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return "TBA"
        }

        let utc = TimeZone(secondsFromGMT: 0)!
        let date: Date?
        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = isoFractional.date(from: raw) {
            date = parsed
        } else if let parsed = ISO8601DateFormatter().date(from: raw) {
            date = parsed
        } else {
            let calendarParser = DateFormatter()
            calendarParser.locale = Locale(identifier: "en_US_POSIX")
            calendarParser.timeZone = utc
            calendarParser.dateFormat = "yyyy-MM-dd"
            date = calendarParser.date(from: String(raw.prefix(10)))
        }

        guard let date else {
            return String(raw.prefix(10))
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = utc
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}

// MARK: - Request Scope Picker, Credit Calculator, Email Selection & Idempotency Coordinator

enum RequestScopeMode: String, CaseIterable, Identifiable, Sendable {
    case entireSeries
    case wholeSeasons
    case individualEpisodes

    var id: String { rawValue }

    var label: String {
        switch self {
        case .entireSeries: "Entire Series"
        case .wholeSeasons: "Seasons"
        case .individualEpisodes: "Episodes"
        }
    }
}

struct EntireSeriesScopeSummary: Equatable, Sendable {
    let totalCandidateEpisodes: Int
    let missingCount: Int
    let skippedInLibraryCount: Int
    let usesSpecialsFallback: Bool
}

enum RequestScopeSelector: Sendable {
    static let maxEpisodesPerRequest = 500

    static func entireSeriesSummary(
        seasons: [CatalogSeasonDTO],
        inLibrary: Set<EpisodeKey>
    ) -> EntireSeriesScopeSummary {
        let ordered = TitleCatalogUtils.sortedSeasons(seasons)
        let regular = ordered.filter { $0.season > 0 }
        let usesSpecialsFallback = regular.isEmpty && !ordered.isEmpty
        let candidates = regular.isEmpty ? ordered : regular
        var total = 0
        var missing = 0
        for season in candidates {
            for ep in season.episodes {
                total += 1
                if !inLibrary.contains(ep.key) {
                    missing += 1
                }
            }
        }
        return EntireSeriesScopeSummary(
            totalCandidateEpisodes: total,
            missingCount: missing,
            skippedInLibraryCount: max(0, total - missing),
            usesSpecialsFallback: usesSpecialsFallback
        )
    }

    static func defaultSelectedSeasons(
        seasons: [CatalogSeasonDTO],
        inLibrary: Set<EpisodeKey>
    ) -> Set<Int> {
        let ordered = TitleCatalogUtils.sortedSeasons(seasons)
        if let firstEligible = ordered.first(where: { season in
            season.episodes.contains { !inLibrary.contains($0.key) }
        }) {
            return [firstEligible.season]
        }
        return []
    }

    static func selectedEpisodes(
        mode: RequestScopeMode,
        seasons: [CatalogSeasonDTO],
        inLibrary: Set<EpisodeKey>,
        selectedSeasons: Set<Int>,
        selectedEpisodeKeys: Set<EpisodeKey>
    ) -> [CreateRequestEpisodePayload] {
        let orderedSeasons = TitleCatalogUtils.sortedSeasons(seasons)
        let candidateSeasons: [CatalogSeasonDTO]

        switch mode {
        case .entireSeries:
            let regular = orderedSeasons.filter { $0.season > 0 }
            candidateSeasons = regular.isEmpty ? orderedSeasons : regular
        case .wholeSeasons:
            candidateSeasons = orderedSeasons.filter { selectedSeasons.contains($0.season) }
        case .individualEpisodes:
            candidateSeasons = orderedSeasons
        }

        var rawEpisodes: [CatalogEpisodeDTO] = []
        for season in candidateSeasons {
            for ep in season.episodes {
                if inLibrary.contains(ep.key) {
                    continue
                }
                if mode == .individualEpisodes && !selectedEpisodeKeys.contains(ep.key) {
                    continue
                }
                rawEpisodes.append(ep)
            }
        }

        let sorted = TitleCatalogUtils.sortedEpisodes(rawEpisodes)
        return sorted.map { ep in
            CreateRequestEpisodePayload(
                season: ep.season,
                episode: ep.episode,
                episodeTitle: ep.title
            )
        }
    }

    static func validationError(
        selectedCount: Int,
        totalEpisodeCount: Int? = nil,
        mode: RequestScopeMode
    ) -> String? {
        if let totalEpisodeCount, totalEpisodeCount <= 0 {
            return "No episodes are available for this series."
        }
        if selectedCount <= 0 {
            switch mode {
            case .entireSeries:
                return "All episodes are already in your library."
            case .wholeSeasons:
                return "Select at least one season with episodes not already in your library."
            case .individualEpisodes:
                return "Select at least one episode to request."
            }
        }
        if selectedCount > maxEpisodesPerRequest {
            return "A single request can include at most \(maxEpisodesPerRequest) episodes (\(selectedCount) selected). Narrow your selection."
        }
        return nil
    }
}

enum RequestCostCalculator: Sendable {
    /// Mirrors `isRequestBlockedByCredits` in `bro-watch/web/src/app/core/credits.utils.ts`.
    static func isRequestBlockedByCredits(_ summary: CreditSummaryDTO?) -> Bool {
        guard let summary, summary.enabled, !summary.unlimited else {
            return false
        }
        return (summary.balance ?? 0) < 1
    }

    static func costHeadline(for summary: CreditSummaryDTO) -> String {
        summary.unlimited ? "Request cost: Unlimited" : "Request cost: 1 credit"
    }

    static func costFootnote(for summary: CreditSummaryDTO) -> String {
        if summary.unlimited {
            return "Administrator accounts have unlimited request credits."
        }
        return "1 credit covers this entire request. Duplicates and items already in your library cost 0 credits."
    }

    /// Mirrors `formatDedupeRequestSummary` in `bro-watch/web/src/app/features/requests/requests.utils.ts`.
    static func formatDedupeSummary(_ response: CreateRequestResponse) -> String {
        let added = response.addedCount
        let dupes = response.skippedDuplicateCount
        let library = response.skippedLibraryCount

        if added > 0 {
            let noun = added == 1 ? "request" : "requests"
            var skippedParts: [String] = []
            if dupes > 0 {
                skippedParts.append("\(dupes) already requested")
            }
            if library > 0 {
                skippedParts.append("\(library) already in Jellyfin")
            }
            let suffix = skippedParts.isEmpty ? "" : " (\(skippedParts.joined(separator: ", ")))"
            return "Added \(added) \(noun)\(suffix)"
        }

        if dupes > 0 && library > 0 {
            return "Added 0 new requests (\(dupes) already requested, \(library) already in Jellyfin)"
        }
        if dupes > 0 {
            return "Added 0 new requests (all already requested)"
        }
        if library > 0 {
            return "Added 0 new requests (all already in Jellyfin)"
        }
        return "No new items were added to your requests"
    }
}

struct InitialNotifyTargetSelection: Equatable, Sendable {
    let enabled: Bool
    let selectedEmails: [String]
}

enum RequestNotificationSelectionUtils: Sendable {
    static func computeInitialSelection(from targets: [NotificationTargetDTO]) -> InitialNotifyTargetSelection {
        let defaults = targets
            .filter { $0.channel.lowercased() == "email" && $0.isDefault }
            .map(\.target)
        return InitialNotifyTargetSelection(enabled: !defaults.isEmpty, selectedEmails: defaults)
    }

    static func isSelected(_ email: String, in selectedEmails: [String]) -> Bool {
        let needle = NotificationUtils.normalizeEmail(email)
        return selectedEmails.contains { NotificationUtils.normalizeEmail($0) == needle }
    }

    static func toggle(_ email: String, in selectedEmails: [String]) -> [String] {
        let needle = NotificationUtils.normalizeEmail(email)
        if selectedEmails.contains(where: { NotificationUtils.normalizeEmail($0) == needle }) {
            return selectedEmails.filter { NotificationUtils.normalizeEmail($0) != needle }
        }
        return selectedEmails + [email]
    }

    static func effectiveNotifyTargets(
        emailEnabled: Bool,
        notifyByEmail: Bool,
        selectedEmails: [String],
        savedTargets: [NotificationTargetDTO]
    ) -> [CreateRequestNotifyTargetPayload]? {
        guard emailEnabled else { return nil }
        return buildNotifyTargets(
            enabled: notifyByEmail,
            selectedEmails: selectedEmails,
            savedTargets: savedTargets
        )
    }

    static func buildNotifyTargets(
        enabled: Bool,
        selectedEmails: [String],
        savedTargets: [NotificationTargetDTO]
    ) -> [CreateRequestNotifyTargetPayload]? {
        guard enabled, !selectedEmails.isEmpty else { return nil }

        var canonicalByNormalized: [String: String] = [:]
        for item in savedTargets where item.channel.lowercased() == "email" {
            canonicalByNormalized[NotificationUtils.normalizeEmail(item.target)] = item.target
        }

        var seen = Set<String>()
        var result: [CreateRequestNotifyTargetPayload] = []
        for raw in selectedEmails {
            let key = NotificationUtils.normalizeEmail(raw)
            guard !seen.contains(key), let canonical = canonicalByNormalized[key] else { continue }
            seen.insert(key)
            result.append(CreateRequestNotifyTargetPayload(channel: "email", target: canonical))
        }
        return result.isEmpty ? nil : result
    }
}

/// Manages `Idempotency-Key` lifecycle for `POST /api/requests`:
/// - Reuses the exact same key when retrying an identical payload after a transport/timeout error.
/// - Generates a fresh UUID-backed key whenever the payload changes, after a completed submission,
///   or after a server `409 IDEMPOTENCY_CONFLICT`.
struct RequestIdempotencyCoordinator: Sendable {
    private var lastFingerprint: String?
    private var lastKey: String?
    private var canReuseLastKey: Bool = false

    init() {}

    mutating func keyForSubmission(of payload: CreateRequestPayload) -> String {
        let fingerprint = Self.fingerprint(of: payload)
        if canReuseLastKey, let existingKey = lastKey, lastFingerprint == fingerprint {
            return existingKey
        }
        let freshKey = "req-\(UUID().uuidString.lowercased())"
        lastFingerprint = fingerprint
        lastKey = freshKey
        canReuseLastKey = false
        return freshKey
    }

    mutating func recordFailure(_ error: APIError) {
        switch error {
        case .transport:
            // Preserve the active key so an identical retry after timeout/drop is deduplicated safely.
            canReuseLastKey = (lastKey != nil)
        case .http(let statusCode, _, let code, _, _):
            if statusCode == 409 && code == "IDEMPOTENCY_CONFLICT" {
                reset()
            } else if statusCode >= 500 {
                canReuseLastKey = (lastKey != nil)
            } else {
                // Client validation or business rejection (e.g. 400/409 INSUFFICIENT_CREDITS): next attempt gets a fresh key.
                reset()
            }
        case .invalidURL, .decoding, .serverIncompatible:
            reset()
        }
    }

    mutating func recordSuccess() {
        reset()
    }

    mutating func reset() {
        lastFingerprint = nil
        lastKey = nil
        canReuseLastKey = false
    }

    static func fingerprint(of payload: CreateRequestPayload) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(payload)) ?? Data()
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
