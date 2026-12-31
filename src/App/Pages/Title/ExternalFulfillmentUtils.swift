import Foundation

// MARK: - Multi-Source Fulfillment Enums & Pure Models

struct DownloadProviderBadgeInfo: Equatable, Hashable, Sendable {
    let providerId: String
    let label: String
    let sfSymbolName: String
    let accentToken: String
}

struct DownloadsProviderFilterOption: Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let label: String
    let sfSymbolName: String
    let activeCount: Int
}

enum DirectURLProbeStatus: String, Equatable, Sendable {
    case idle
    case ok
    case error
}

enum ExternalSubtitlePairingMode: String, Equatable, Sendable {
    case paired
    case standalone

    var badgeLabel: String {
        switch self {
        case .paired: "PAIRED"
        case .standalone: "STANDALONE"
        }
    }
}

struct ExternalSourceCandidate: Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let sourceProvider: DownloadSourceProvider
    let filename: String
    let sizeBytes: Int64?
    let `extension`: String?
    let sourceRef: DownloadSourceRef?
    let sourceUrl: String?
    let sourceHeaders: [String: String]?
    let skipRedirectResolve: Bool
    let splitOverride: Int?
    let detectedRole: EpisodeMapperRole?

    init(
        id: String,
        sourceProvider: DownloadSourceProvider,
        filename: String,
        sizeBytes: Int64? = nil,
        extension: String? = nil,
        sourceRef: DownloadSourceRef? = nil,
        sourceUrl: String? = nil,
        sourceHeaders: [String: String]? = nil,
        skipRedirectResolve: Bool = true,
        splitOverride: Int? = nil,
        detectedRole: EpisodeMapperRole? = nil
    ) {
        self.id = id
        self.sourceProvider = sourceProvider
        self.filename = filename
        self.sizeBytes = sizeBytes
        self.extension = `extension`
        self.sourceRef = sourceRef
        self.sourceUrl = sourceUrl
        self.sourceHeaders = sourceHeaders
        self.skipRedirectResolve = skipRedirectResolve
        self.splitOverride = splitOverride
        self.detectedRole = detectedRole
    }
}

struct DirectURLDraftEntry: Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let lineNumber: Int
    let url: String
    let explicitLabel: String?
    var filename: String
    var `extension`: String?
    var extensionOverride: String?
    var sizeBytes: Int64?
    var contentType: String?
    var probeStatus: DirectURLProbeStatus
    var probeError: String?

    init(
        id: String,
        lineNumber: Int,
        url: String,
        explicitLabel: String? = nil,
        filename: String,
        extension: String? = nil,
        extensionOverride: String? = nil,
        sizeBytes: Int64? = nil,
        contentType: String? = nil,
        probeStatus: DirectURLProbeStatus = .idle,
        probeError: String? = nil
    ) {
        self.id = id
        self.lineNumber = lineNumber
        self.url = url
        self.explicitLabel = explicitLabel
        self.filename = filename
        self.extension = `extension`
        self.extensionOverride = extensionOverride
        self.sizeBytes = sizeBytes
        self.contentType = contentType
        self.probeStatus = probeStatus
        self.probeError = probeError
    }
}

struct DirectURLParseResult: Equatable, Sendable {
    let entries: [DirectURLDraftEntry]
    let errors: [String]
}

struct ParsedHeadersResult: Equatable, Sendable {
    let headers: [String: String]?
    let errors: [String]
}

struct OpenListBreadcrumb: Equatable, Hashable, Identifiable, Sendable {
    let label: String
    let path: String

    var id: String { path }
}

struct EditableExternalMapperRow: Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let sourceProvider: DownloadSourceProvider
    let sourceRef: DownloadSourceRef?
    let sourceUrl: String?
    let sourceHeaders: [String: String]?
    let skipRedirectResolve: Bool
    let splitOverride: Int?
    let filename: String
    let sizeBytes: Int64?
    var `extension`: String?
    var role: EpisodeMapperRole
    var season: Int?
    var episode: Int?
    let rawParsedEpisode: Int?
    var subtitleLanguage: String?
    var requestItemId: Int?
    let confidence: EpisodeMapperConfidence
    let inLibrary: Bool
    let alreadyDownloaded: Bool
    var skipReason: EpisodeMapperSkipReason?
    var action: EpisodeMapperAction

    init(
        id: String,
        sourceProvider: DownloadSourceProvider,
        sourceRef: DownloadSourceRef? = nil,
        sourceUrl: String? = nil,
        sourceHeaders: [String: String]? = nil,
        skipRedirectResolve: Bool = true,
        splitOverride: Int? = nil,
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
        self.sourceProvider = sourceProvider
        self.sourceRef = sourceRef
        self.sourceUrl = sourceUrl
        self.sourceHeaders = sourceHeaders
        self.skipRedirectResolve = skipRedirectResolve
        self.splitOverride = splitOverride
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
}

struct ExternalMapperSubmissionOptions: Equatable, Sendable {
    let destinationDir: String
    let useJellyfinNaming: Bool
    let smartNaming: Bool?
    let collisionPolicy: CollisionPolicy

    init(
        destinationDir: String,
        useJellyfinNaming: Bool,
        smartNaming: Bool? = nil,
        collisionPolicy: CollisionPolicy = .error
    ) {
        self.destinationDir = destinationDir
        self.useJellyfinNaming = useJellyfinNaming
        self.smartNaming = smartNaming
        self.collisionPolicy = collisionPolicy
    }
}

struct ExternalMapperCounts: Equatable, Sendable {
    let keptVideos: Int
    let pairedSubtitles: Int
    let standaloneSubtitles: Int
    let keptUncategorized: Int
    let removed: Int
    let actionableTotal: Int
}

struct ExternalMapperSubmissionPlan: Equatable, Sendable {
    var fulfillPayload: FulfillRequestPayload?
    var directDownloads: [EnqueueDownloadPayload]
    var standaloneSubtitlesRequest: InstallExternalSubtitlesPayload?
    let counts: ExternalMapperCounts
    let errors: [String]
}

struct DirectURLRetryDraft: Equatable, Sendable {
    var url: String
    var userAgent: String
    var cookie: String
    var referer: String
    var customHeaders: String
    var skipRedirectResolve: Bool

    init(
        url: String = "",
        userAgent: String = "",
        cookie: String = "",
        referer: String = "",
        customHeaders: String = "",
        skipRedirectResolve: Bool = true
    ) {
        self.url = url
        self.userAgent = userAgent
        self.cookie = cookie
        self.referer = referer
        self.customHeaders = customHeaders
        self.skipRedirectResolve = skipRedirectResolve
    }
}

// MARK: - Pure External Fulfillment Helpers (1:1 parity with Web external-fulfillment.utils.ts)

enum ExternalFulfillmentUtils: Sendable {
    static let allowedVideoExtensions: Set<String> = [
        ".mkv", ".mp4", ".m4v", ".avi", ".mov", ".webm", ".ts",
        ".m2ts", ".mpg", ".mpeg", ".flv", ".wmv", ".ogv", ".3gp",
    ]

    static let allowedSubtitleExtensions: Set<String> = [
        ".srt", ".ass", ".ssa", ".vtt", ".sub",
    ]

    static let directURLVideoExtensionChoices: [String] = [
        ".mp4", ".mkv", ".webm", ".mov", ".ts", ".avi",
    ]

    static let subtitleExtensionChoices: [String] = [
        ".srt", ".ass", ".ssa", ".vtt", ".sub",
    ]

    static let externalSubtitleLanguageChoices: [String] = [
        "zh-cn", "zh-tw", "zh", "en", "ja", "ko", "fr", "de", "es", "pt", "ru", "it",
    ]

    static let maxProbeURLBatch = 50
    static let maxDirectDownloadBatch = 100
    static let maxStandaloneSubtitleBatch = 100
    static let maxMapEpisodesFiles = 500
    static let maxExternalSubtitlesPerVideo = 20

    private static let headerNamePattern = #"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$"#
    private static let subtitleLanguagePattern = #"^[a-z]{2,3}(?:-[a-z0-9]{2,4})?$"#
    private static let extensionPattern = #"^\.[a-z0-9]{1,10}$"#

    // MARK: - Normalization & Validation

    static func normalizeExtensionWithDot(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        let withDot = trimmed.hasPrefix(".") ? trimmed : ".\(trimmed)"
        guard withDot.range(of: extensionPattern, options: .regularExpression) != nil else {
            return nil
        }
        return withDot
    }

    static func extractDotExtension(_ filename: String?) -> String? {
        guard let filename else { return nil }
        let trimmed = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let leaf: Substring
        if let slashIdx = trimmed.lastIndex(where: { $0 == "/" || $0 == "\\" }) {
            leaf = trimmed[trimmed.index(after: slashIdx)...]
        } else {
            leaf = trimmed[...]
        }
        guard let dotIdx = leaf.lastIndex(of: "."),
              dotIdx > leaf.startIndex,
              dotIdx < leaf.index(before: leaf.endIndex) else {
            return nil
        }
        return normalizeExtensionWithDot(String(leaf[dotIdx...]))
    }

    static func isAllowedVideoExtension(_ ext: String?) -> Bool {
        guard let normalized = normalizeExtensionWithDot(ext) else { return false }
        return allowedVideoExtensions.contains(normalized)
    }

    static func isAllowedSubtitleExtension(_ ext: String?) -> Bool {
        guard let normalized = normalizeExtensionWithDot(ext) else { return false }
        return allowedSubtitleExtensions.contains(normalized)
    }

    static func isValidSubtitleLanguageCode(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.count >= 2 && trimmed.count <= 12 else { return false }
        return trimmed.range(of: subtitleLanguagePattern, options: .regularExpression) != nil
    }

    static func isValidHttpURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("\r"),
              !trimmed.contains("\n"),
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    static func extractFilenameFromHttpURL(_ rawURL: String) -> String? {
        guard let components = URLComponents(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        let segments = components.percentEncodedPath.split(separator: "/").filter { !$0.isEmpty }
        guard let last = segments.last else { return nil }
        let rawSegment = String(last)
        let decoded = rawSegment.removingPercentEncoding?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let decoded, !decoded.isEmpty {
            return decoded
        }
        let fallback = rawSegment.trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? nil : fallback
    }

    static func toPositiveExpectedBytes(_ sizeBytes: Int64?) -> Int64? {
        guard let sizeBytes, sizeBytes > 0 else { return nil }
        return sizeBytes
    }

    static func chunkArray<T>(_ items: [T], maxChunkSize: Int) -> [[T]] {
        let size = max(1, maxChunkSize)
        guard !items.isEmpty else { return [] }
        var chunks: [[T]] = []
        chunks.reserveCapacity((items.count + size - 1) / size)
        var index = 0
        while index < items.count {
            let end = min(index + size, items.count)
            chunks.append(Array(items[index..<end]))
            index = end
        }
        return chunks
    }

    // MARK: - Direct URL & Header Parsing

    static func getEffectiveDirectURLExtension(_ entry: DirectURLDraftEntry) -> String? {
        normalizeExtensionWithDot(entry.extensionOverride)
            ?? normalizeExtensionWithDot(entry.extension)
            ?? extractDotExtension(entry.filename)
    }

    static func directURLNeedsVideoExtensionWarning(_ entry: DirectURLDraftEntry) -> Bool {
        getEffectiveDirectURLExtension(entry) == nil
    }

    static func parseDirectURLLines(_ rawText: String) -> DirectURLParseResult {
        let normalizedNewlines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalizedNewlines.split(separator: "\n", omittingEmptySubsequences: false)
        var entries: [DirectURLDraftEntry] = []
        var errors: [String] = []

        for (index, rawSub) in lines.enumerated() {
            let rawLine = rawSub.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawLine.isEmpty else { continue }
            let lineNumber = index + 1

            var explicitLabel: String? = nil
            var urlPart = rawLine

            if let pipeIdx = rawLine.firstIndex(of: "|"), pipeIdx > rawLine.startIndex {
                let left = rawLine[..<pipeIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                let right = rawLine[rawLine.index(after: pipeIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
                if isValidHttpURL(right) {
                    explicitLabel = left.isEmpty ? nil : left
                    urlPart = right
                }
            }

            guard isValidHttpURL(urlPart) else {
                errors.append("Line \(lineNumber): Enter a valid http:// or https:// URL (or \"filename | url\").")
                continue
            }

            let derivedFromURL = extractFilenameFromHttpURL(urlPart)
            let filename = explicitLabel ?? derivedFromURL ?? "direct-file-\(entries.count + 1)"
            let ext = extractDotExtension(explicitLabel) ?? extractDotExtension(derivedFromURL)

            entries.append(
                DirectURLDraftEntry(
                    id: "url-\(lineNumber)-\(entries.count + 1)",
                    lineNumber: lineNumber,
                    url: urlPart,
                    explicitLabel: explicitLabel,
                    filename: filename,
                    extension: ext
                )
            )
        }

        return DirectURLParseResult(entries: entries, errors: errors)
    }

    static func parseHeaderLines(
        userAgent: String? = nil,
        cookie: String? = nil,
        referer: String? = nil,
        customLines: String? = nil
    ) -> ParsedHeadersResult {
        var headers: [String: String] = [:]
        var errors: [String] = []

        func setSimple(_ name: String, _ rawValue: String?) {
            guard let rawValue else { return }
            let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if trimmed.contains("\r") || trimmed.contains("\n") {
                errors.append("\(name) header must not contain line breaks.")
                return
            }
            headers[name] = trimmed
        }

        setSimple("User-Agent", userAgent)
        setSimple("Cookie", cookie)
        setSimple("Referer", referer)

        if let customLines, !customLines.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let normalized = customLines
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
            for (index, rawSub) in lines.enumerated() {
                let trimmed = rawSub.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                guard let colonIdx = trimmed.firstIndex(of: ":"), colonIdx > trimmed.startIndex else {
                    errors.append("Header line \(index + 1): expected \"Header-Name: value\".")
                    continue
                }
                let name = trimmed[..<colonIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                let value = trimmed[trimmed.index(after: colonIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
                guard name.range(of: headerNamePattern, options: .regularExpression) != nil else {
                    errors.append("Header line \(index + 1): invalid header name \"\(name)\".")
                    continue
                }
                guard !value.isEmpty else {
                    errors.append("Header line \(index + 1): header \"\(name)\" value cannot be empty.")
                    continue
                }
                headers[name] = value
            }
        }

        return ParsedHeadersResult(
            headers: headers.isEmpty ? nil : headers,
            errors: errors
        )
    }

    static func chunkProbeURLItems(
        entries: [DirectURLDraftEntry],
        headers: [String: String]?,
        maxBatchSize: Int = maxProbeURLBatch
    ) -> [[ProbeURLItemInput]] {
        let effectiveSize = max(1, min(maxProbeURLBatch, maxBatchSize))
        let normalizedHeaders = (headers?.isEmpty == false) ? headers : nil
        let items = entries.map { entry in
            ProbeURLItemInput(id: entry.id, url: entry.url, headers: normalizedHeaders)
        }
        return chunkArray(items, maxChunkSize: effectiveSize)
    }

    static func applyProbeResults(
        to entries: [DirectURLDraftEntry],
        results: [ProbeURLItemResultDTO]
    ) -> [DirectURLDraftEntry] {
        var byID: [String: ProbeURLItemResultDTO] = [:]
        byID.reserveCapacity(results.count)
        for result in results {
            byID[result.id] = result
        }

        return entries.map { entry in
            guard let result = byID[entry.id] else { return entry }
            var copy = entry
            if !result.ok {
                copy.probeStatus = .error
                copy.probeError = result.error ?? "Probe failed"
                return copy
            }

            if entry.explicitLabel == nil,
               let probedName = result.filename?.trimmingCharacters(in: .whitespacesAndNewlines),
               !probedName.isEmpty {
                copy.filename = probedName
            }
            copy.extension = normalizeExtensionWithDot(result.extension)
                ?? extractDotExtension(result.filename)
                ?? entry.extension
            copy.sizeBytes = toPositiveExpectedBytes(result.sizeBytes) ?? entry.sizeBytes
            copy.contentType = result.contentType ?? entry.contentType
            copy.probeStatus = .ok
            copy.probeError = nil
            return copy
        }
    }

    // MARK: - Candidate Builders & Remote Browser Breadcrumbs

    static func buildDirectURLCandidates(
        entries: [DirectURLDraftEntry],
        headers: [String: String]?,
        skipRedirectResolve: Bool,
        sourceProvider: DownloadSourceProvider = .directUrl
    ) -> [ExternalSourceCandidate] {
        let normalizedHeaders = (headers?.isEmpty == false) ? headers : nil
        return entries.map { entry in
            ExternalSourceCandidate(
                id: entry.id,
                sourceProvider: sourceProvider,
                filename: entry.filename,
                sizeBytes: toPositiveExpectedBytes(entry.sizeBytes),
                extension: getEffectiveDirectURLExtension(entry),
                sourceRef: nil,
                sourceUrl: entry.url,
                sourceHeaders: normalizedHeaders,
                skipRedirectResolve: skipRedirectResolve
            )
        }
    }

    static func buildRemoteBrowserCandidates(
        entries: [OpenListEntryDTO],
        providerID: String
    ) -> [ExternalSourceCandidate] {
        let trimmedProvider = providerID.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedID = trimmedProvider.isEmpty ? "openlist" : trimmedProvider
        let providerEnum = DownloadSourceProvider(rawValue: resolvedID)
        let refKind = DownloadSourceRefKind(rawValue: resolvedID)
        let idPrefix = resolvedID == "openlist" ? "ol" : resolvedID
        let fileEntries = entries.filter { !$0.isDir }

        return fileEntries.enumerated().map { index, entry in
            let compactLeaf = String(
                entry.name.unicodeScalars.map { scalar -> Character in
                    let isAllowed = CharacterSet.alphanumerics.contains(scalar)
                        || scalar == "." || scalar == "_" || scalar == "-"
                    return isAllowed ? Character(scalar) : "_"
                }
            ).prefix(64)
            let id = "\(idPrefix)-\(index + 1)-\(compactLeaf.isEmpty ? "file" : String(compactLeaf))"
            let detectedRole: EpisodeMapperRole = switch entry.detectedRole {
            case .video: .video
            case .subtitle: .subtitle
            case .directory, .uncategorized, .unknown: .uncategorized
            }
            return ExternalSourceCandidate(
                id: id,
                sourceProvider: providerEnum,
                filename: entry.name,
                sizeBytes: toPositiveExpectedBytes(entry.sizeBytes),
                extension: normalizeExtensionWithDot(entry.extension) ?? extractDotExtension(entry.name),
                sourceRef: DownloadSourceRef(kind: refKind, path: entry.path),
                sourceUrl: nil,
                sourceHeaders: nil,
                skipRedirectResolve: true,
                detectedRole: detectedRole
            )
        }
    }

    static func buildOpenListCandidates(
        entries: [OpenListEntryDTO]
    ) -> [ExternalSourceCandidate] {
        buildRemoteBrowserCandidates(entries: entries, providerID: "openlist")
    }

    static func buildOpenListBreadcrumbs(_ currentPath: String) -> [OpenListBreadcrumb] {
        let trimmed = currentPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)"
        let segments = normalized.split(separator: "/").filter { !$0.isEmpty }
        var crumbs: [OpenListBreadcrumb] = [OpenListBreadcrumb(label: "/", path: "/")]
        var acc = ""
        for seg in segments {
            acc += "/\(seg)"
            crumbs.append(OpenListBreadcrumb(label: String(seg), path: acc))
        }
        return crumbs
    }

    // MARK: - Episode Mapper Requests & Row Transforms

    static func buildEpisodeMapRequests(
        context: SourcePickerContext,
        candidates: [ExternalSourceCandidate],
        seasonHint: Int? = nil,
        episodeOffset: Int? = nil,
        maxFilesPerRequest: Int = maxMapEpisodesFiles
    ) -> [MapEpisodesPayload] {
        let targetEpisodes: [MapEpisodesTargetEpisode]? = {
            if context.mediaType == .movie {
                if let movieItemId = context.episodes.first?.requestItemId, movieItemId > 0 {
                    return [
                        MapEpisodesTargetEpisode(
                            season: 0,
                            episode: 0,
                            title: context.title,
                            requestItemId: movieItemId
                        )
                    ]
                }
                return nil
            }
            var validTargets: [MapEpisodesTargetEpisode] = []
            for ep in context.episodes where ep.season >= 0 && ep.episode >= 0 {
                validTargets.append(
                    MapEpisodesTargetEpisode(
                        season: ep.season,
                        episode: ep.episode,
                        title: ep.episodeTitle,
                        requestItemId: (ep.requestItemId ?? 0) > 0 ? ep.requestItemId : nil
                    )
                )
            }
            return validTargets.isEmpty ? nil : validTargets
        }()

        let resolvedSeasonHint: Int? = {
            guard context.mediaType == .series, let seasonHint, seasonHint >= 0 else { return nil }
            return seasonHint
        }()

        let resolvedOffset: Int? = {
            guard let episodeOffset, episodeOffset >= -9999 && episodeOffset <= 9999 else { return nil }
            return episodeOffset
        }()

        let cap = max(1, min(maxMapEpisodesFiles, maxFilesPerRequest))
        let candidateChunks = chunkArray(candidates, maxChunkSize: cap)
        return candidateChunks.map { chunk in
            let files = chunk.map { cand in
                MapEpisodesFileInput(
                    id: cand.id,
                    filename: cand.filename,
                    sizeBytes: toPositiveExpectedBytes(cand.sizeBytes),
                    extension: cand.extension
                )
            }
            return MapEpisodesPayload(
                mediaType: context.mediaType,
                imdbId: context.imdbId,
                seasonHint: resolvedSeasonHint,
                episodeOffset: resolvedOffset,
                files: files,
                targetEpisodes: targetEpisodes
            )
        }
    }

    static func mergeMappedEpisodeRows(
        candidates: [ExternalSourceCandidate],
        responses: [MapEpisodesResponse]
    ) -> [EditableExternalMapperRow] {
        var candidateByID: [String: ExternalSourceCandidate] = [:]
        candidateByID.reserveCapacity(candidates.count)
        for cand in candidates {
            candidateByID[cand.id] = cand
        }

        let allItems = responses.flatMap(\.items)
        return allItems.map { item in
            let cand = candidateByID[item.id]
            let effectiveExt = normalizeExtensionWithDot(item.extension)
                ?? normalizeExtensionWithDot(cand?.extension)
                ?? extractDotExtension(item.filename)
            return EditableExternalMapperRow(
                id: item.id,
                sourceProvider: cand?.sourceProvider ?? .directUrl,
                sourceRef: cand?.sourceRef,
                sourceUrl: cand?.sourceUrl,
                sourceHeaders: cand?.sourceHeaders,
                skipRedirectResolve: cand?.skipRedirectResolve ?? true,
                splitOverride: cand?.splitOverride,
                filename: item.filename,
                sizeBytes: toPositiveExpectedBytes(item.sizeBytes) ?? toPositiveExpectedBytes(cand?.sizeBytes),
                extension: effectiveExt,
                role: item.role,
                season: item.season,
                episode: item.episode,
                rawParsedEpisode: item.rawParsedEpisode,
                subtitleLanguage: item.subtitleLanguage,
                requestItemId: item.requestItemId,
                confidence: item.confidence,
                inLibrary: item.inLibrary,
                alreadyDownloaded: item.alreadyDownloaded,
                skipReason: item.skipReason,
                action: item.action
            )
        }
    }

    static func applyMapperRowRoleChange(
        _ row: EditableExternalMapperRow,
        to nextRole: EpisodeMapperRole,
        mediaType: CatalogMediaType,
        defaultSubtitleLanguage: String? = nil,
        defaultSeason: Int? = nil
    ) -> EditableExternalMapperRow {
        let fallbackLang: String
        if let defaultSubtitleLanguage, isValidSubtitleLanguageCode(defaultSubtitleLanguage) {
            fallbackLang = defaultSubtitleLanguage.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        } else {
            fallbackLang = "zh-cn"
        }

        var copy = row
        switch nextRole {
        case .uncategorized, .unknown:
            copy.role = .uncategorized
            copy.action = .remove
            copy.skipReason = .uncategorized
            return copy

        case .subtitle:
            copy.role = .subtitle
            copy.action = .download
            if !isValidSubtitleLanguageCode(copy.subtitleLanguage) {
                copy.subtitleLanguage = fallbackLang
            }
            if mediaType == .series {
                copy.season = copy.season ?? defaultSeason ?? 1
            } else {
                copy.season = nil
                copy.episode = nil
            }
            copy.skipReason = nil
            return copy

        case .video:
            copy.role = .video
            copy.action = .download
            if mediaType == .series {
                copy.season = copy.season ?? defaultSeason ?? 1
            } else {
                copy.season = nil
                copy.episode = nil
            }
            if copy.inLibrary {
                copy.skipReason = .inLibrary
            } else if copy.alreadyDownloaded {
                copy.skipReason = .alreadyDownloaded
            } else {
                copy.skipReason = nil
            }
            return copy
        }
    }

    static func hasValidSourceRef(_ ref: DownloadSourceRef?) -> Bool {
        guard let ref else { return false }
        let kind = ref.kind.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let path = ref.path.trimmingCharacters(in: .whitespacesAndNewlines)
        return !kind.isEmpty && !path.isEmpty
    }

    static func buildExternalSubtitleInput(_ row: EditableExternalMapperRow) -> ExternalSubtitleInputPayload {
        let language = (row.subtitleLanguage ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ext = normalizeExtensionWithDot(row.extension) ?? extractDotExtension(row.filename)
        if let ref = row.sourceRef, hasValidSourceRef(ref) {
            return ExternalSubtitleInputPayload(
                language: language,
                extension: ext,
                originalFilename: row.filename,
                sourceRef: ref,
                sourceUrl: nil,
                sourceHeaders: nil
            )
        }
        return ExternalSubtitleInputPayload(
            language: language,
            extension: ext,
            originalFilename: row.filename,
            sourceRef: nil,
            sourceUrl: row.sourceUrl,
            sourceHeaders: (row.sourceHeaders?.isEmpty == false) ? row.sourceHeaders : nil
        )
    }

    private static func targetKey(
        mediaType: CatalogMediaType,
        season: Int?,
        episode: Int?
    ) -> String? {
        if mediaType == .movie { return "movie" }
        guard let season, season >= 0, let episode, episode >= 0 else { return nil }
        return "\(season):\(episode)"
    }

    static func resolveSubtitlePairingStatus(
        rows: [EditableExternalMapperRow],
        mediaType: CatalogMediaType
    ) -> [String: ExternalSubtitlePairingMode] {
        var keptVideoKeys = Set<String>()
        for row in rows where row.role == .video && row.action == .download {
            if let key = targetKey(mediaType: mediaType, season: row.season, episode: row.episode) {
                keptVideoKeys.insert(key)
            }
        }

        var result: [String: ExternalSubtitlePairingMode] = [:]
        for row in rows where row.role == .subtitle && row.action == .download {
            if let key = targetKey(mediaType: mediaType, season: row.season, episode: row.episode),
               keptVideoKeys.contains(key) {
                result[row.id] = .paired
            } else {
                result[row.id] = .standalone
            }
        }
        return result
    }

    // MARK: - Submission Partitioning (D13, D14, D15, V10, V11, V13)

    static func partitionExternalMapperSubmission(
        rows: [EditableExternalMapperRow],
        context: SourcePickerContext,
        options: ExternalMapperSubmissionOptions
    ) -> ExternalMapperSubmissionPlan {
        var errors: [String] = []
        let destinationDir = options.destinationDir.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPosterUrl: String? = {
            guard let raw = context.posterUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                return nil
            }
            return raw
        }()

        var keptVideos: [EditableExternalMapperRow] = []
        var keptSubtitles: [EditableExternalMapperRow] = []
        var keptUncategorized: [EditableExternalMapperRow] = []
        var removedCount = 0

        for row in rows {
            if row.action == .remove {
                removedCount += 1
                continue
            }
            switch row.role {
            case .video: keptVideos.append(row)
            case .subtitle: keptSubtitles.append(row)
            case .uncategorized, .unknown: keptUncategorized.append(row)
            }
        }

        let actionableTotal = keptVideos.count + keptSubtitles.count + keptUncategorized.count
        if actionableTotal == 0 {
            errors.append("Select at least one video, subtitle, or extra file to download.")
        }
        if actionableTotal > 0 && destinationDir.isEmpty {
            errors.append("Choose a destination folder before submitting.")
        }

        var seenVideoTargetKeys: [String: String] = [:]
        for row in keptVideos {
            if !hasValidSourceRef(row.sourceRef) && !isValidHttpURL(row.sourceUrl ?? "") {
                errors.append("Video \"\(row.filename)\" is missing a valid source URL or provider reference.")
            }
            let ext = normalizeExtensionWithDot(row.extension) ?? extractDotExtension(row.filename)
            if !isAllowedVideoExtension(ext) {
                errors.append("\"\(row.filename)\" needs a supported video container extension (e.g. .mp4 or .mkv).")
            }
            guard let key = targetKey(mediaType: context.mediaType, season: row.season, episode: row.episode) else {
                errors.append("Video \"\(row.filename)\" must be mapped to a valid season and episode.")
                continue
            }
            if seenVideoTargetKeys[key] != nil {
                if context.mediaType == .movie {
                    errors.append("Only one video file can be kept for a movie download at a time.")
                } else {
                    let code = WatchFormatting.episodeCode(season: row.season ?? 0, episode: row.episode ?? 0)
                    errors.append("Multiple videos are mapped to \(code).")
                }
            } else {
                seenVideoTargetKeys[key] = row.id
            }
        }

        var episodeTitleLookup: [String: String] = [:]
        var eligibleRequestItemByKey: [String: Int] = [:]
        var allEligibleRequestItemIDs: [Int] = []

        for ep in context.episodes {
            if context.mediaType == .series && ep.season >= 0 && ep.episode >= 0,
               let epTitle = ep.episodeTitle, !epTitle.isEmpty {
                episodeTitleLookup["\(ep.season):\(ep.episode)"] = epTitle
            }
            if context.requestId != nil, let itemId = ep.requestItemId, itemId > 0 {
                allEligibleRequestItemIDs.append(itemId)
                if context.mediaType == .movie {
                    eligibleRequestItemByKey["movie"] = itemId
                } else if ep.season >= 0 && ep.episode >= 0 {
                    eligibleRequestItemByKey["\(ep.season):\(ep.episode)"] = itemId
                }
            }
        }

        var pairedSubtitlesByKey: [String: [ExternalSubtitleInputPayload]] = [:]
        var standaloneSubtitleItems: [StandaloneExternalSubtitleItemPayload] = []
        var pairedSubtitlesCount = 0

        for row in keptSubtitles {
            if !hasValidSourceRef(row.sourceRef) && !isValidHttpURL(row.sourceUrl ?? "") {
                errors.append("Subtitle \"\(row.filename)\" is missing a valid source URL or provider reference.")
            }
            if !isValidSubtitleLanguageCode(row.subtitleLanguage) {
                errors.append("Subtitle \"\(row.filename)\" requires a valid language tag (for example zh-cn, zh-tw, en, ja).")
            }
            let subExt = normalizeExtensionWithDot(row.extension) ?? extractDotExtension(row.filename)
            if !isAllowedSubtitleExtension(subExt) {
                errors.append("Subtitle \"\(row.filename)\" has an unsupported subtitle extension (expected .srt, .ass, .ssa, .vtt, or .sub).")
            }
            guard let key = targetKey(mediaType: context.mediaType, season: row.season, episode: row.episode) else {
                errors.append("Subtitle \"\(row.filename)\" must be mapped to a valid season and episode.")
                continue
            }

            let subInput = buildExternalSubtitleInput(row)
            if seenVideoTargetKeys[key] != nil {
                var existing = pairedSubtitlesByKey[key] ?? []
                if existing.count >= maxExternalSubtitlesPerVideo {
                    errors.append("At most \(maxExternalSubtitlesPerVideo) subtitles can attach to one video.")
                } else {
                    existing.append(subInput)
                    pairedSubtitlesByKey[key] = existing
                    pairedSubtitlesCount += 1
                }
            } else {
                standaloneSubtitleItems.append(
                    StandaloneExternalSubtitleItemPayload(
                        season: context.mediaType == .series ? row.season : nil,
                        episode: context.mediaType == .series ? row.episode : nil,
                        episodeTitle: context.mediaType == .series ? episodeTitleLookup[key] : nil,
                        language: subInput.language,
                        extension: subInput.extension,
                        originalFilename: subInput.originalFilename,
                        sourceRef: subInput.sourceRef,
                        sourceUrl: subInput.sourceUrl,
                        sourceHeaders: subInput.sourceHeaders
                    )
                )
            }
        }

        var actionableDispositions: [FulfillDispositionPayload] = []
        var handledRequestItemIDs = Set<Int>()
        var directDownloads: [EnqueueDownloadPayload] = []

        for row in keptVideos {
            let key = targetKey(mediaType: context.mediaType, season: row.season, episode: row.episode)
            let pairedSubs = key.flatMap { pairedSubtitlesByKey[$0] } ?? []
            let ext = normalizeExtensionWithDot(row.extension) ?? extractDotExtension(row.filename)
            let epTitle = context.mediaType == .series ? key.flatMap { episodeTitleLookup[$0] } : nil
            let matchedRequestItemId = (context.requestId != nil) ? key.flatMap { eligibleRequestItemByKey[$0] } : nil
            let useSourceRef = hasValidSourceRef(row.sourceRef)
            let positiveBytes = toPositiveExpectedBytes(row.sizeBytes)

            if context.requestId != nil,
               let reqItemId = matchedRequestItemId,
               !handledRequestItemIDs.contains(reqItemId) {
                handledRequestItemIDs.insert(reqItemId)
                let streamPayload = FulfillStreamPayload(
                    url: useSourceRef ? nil : row.sourceUrl,
                    headers: useSourceRef ? nil : ((row.sourceHeaders?.isEmpty == false) ? row.sourceHeaders : nil),
                    sourceName: row.filename,
                    expectedBytes: positiveBytes,
                    fingerprint: nil,
                    originalFilename: row.filename,
                    extension: ext,
                    sourceRef: useSourceRef ? row.sourceRef : nil,
                    sourceProvider: row.sourceProvider,
                    skipRedirectResolve: row.skipRedirectResolve,
                    splitOverride: row.splitOverride
                )
                let destPayload = FulfillDestinationPayload(
                    dir: destinationDir,
                    useJellyfinNaming: options.useJellyfinNaming,
                    smartNaming: context.mediaType == .series ? options.smartNaming : nil,
                    collisionPolicy: options.collisionPolicy
                )
                actionableDispositions.append(
                    FulfillDispositionPayload(
                        requestItemId: reqItemId,
                        action: .download,
                        stream: streamPayload,
                        destination: destPayload,
                        subtitles: nil,
                        externalSubtitles: pairedSubs.isEmpty ? nil : pairedSubs,
                        note: nil,
                        reason: nil
                    )
                )
            } else {
                directDownloads.append(
                    EnqueueDownloadPayload(
                        requestId: nil,
                        requestItemId: nil,
                        mediaType: context.mediaType,
                        imdbId: context.imdbId,
                        title: context.title,
                        year: context.year,
                        posterUrl: normalizedPosterUrl,
                        season: context.mediaType == .series ? row.season : nil,
                        episode: context.mediaType == .series ? row.episode : nil,
                        episodeTitle: epTitle,
                        sourceUrl: useSourceRef ? nil : row.sourceUrl,
                        sourceHeaders: useSourceRef ? nil : ((row.sourceHeaders?.isEmpty == false) ? row.sourceHeaders : nil),
                        sourceFingerprint: nil,
                        destinationBaseDir: destinationDir,
                        originalFilename: row.filename,
                        extension: ext,
                        useJellyfinNaming: options.useJellyfinNaming,
                        smartNaming: context.mediaType == .series ? options.smartNaming : nil,
                        collisionPolicy: options.collisionPolicy,
                        expectedBytes: positiveBytes,
                        subtitles: nil,
                        sourceRef: useSourceRef ? row.sourceRef : nil,
                        sourceProvider: row.sourceProvider,
                        fileRole: .video,
                        skipRedirectResolve: row.skipRedirectResolve,
                        splitOverride: row.splitOverride,
                        externalSubtitles: pairedSubs.isEmpty ? nil : pairedSubs
                    )
                )
            }
        }

        // Uncategorized kept rows always enqueue via POST /api/downloads with fileRole: .uncategorized (D14, V11)
        for row in keptUncategorized {
            if !hasValidSourceRef(row.sourceRef) && !isValidHttpURL(row.sourceUrl ?? "") {
                errors.append("Extra file \"\(row.filename)\" is missing a valid source URL or provider reference.")
            }
            let useSourceRef = hasValidSourceRef(row.sourceRef)
            let ext = normalizeExtensionWithDot(row.extension) ?? extractDotExtension(row.filename)
            directDownloads.append(
                EnqueueDownloadPayload(
                    requestId: nil,
                    requestItemId: nil,
                    mediaType: context.mediaType,
                    imdbId: context.imdbId,
                    title: context.title,
                    year: context.year,
                    posterUrl: normalizedPosterUrl,
                    season: nil,
                    episode: nil,
                    episodeTitle: nil,
                    sourceUrl: useSourceRef ? nil : row.sourceUrl,
                    sourceHeaders: useSourceRef ? nil : ((row.sourceHeaders?.isEmpty == false) ? row.sourceHeaders : nil),
                    sourceFingerprint: nil,
                    destinationBaseDir: destinationDir,
                    originalFilename: row.filename,
                    extension: ext,
                    useJellyfinNaming: options.useJellyfinNaming,
                    smartNaming: context.mediaType == .series ? options.smartNaming : nil,
                    collisionPolicy: options.collisionPolicy,
                    expectedBytes: toPositiveExpectedBytes(row.sizeBytes),
                    subtitles: nil,
                    sourceRef: useSourceRef ? row.sourceRef : nil,
                    sourceProvider: row.sourceProvider,
                    fileRole: .uncategorized,
                    skipRedirectResolve: row.skipRedirectResolve,
                    splitOverride: row.splitOverride,
                    externalSubtitles: nil
                )
            )
        }

        // V13: Skip POST /api/requests/:id/fulfill completely when zero actionable dispositions exist,
        // and restrict .pending dispositions strictly to remaining eligible request items.
        let fulfillPayload: FulfillRequestPayload? = {
            guard context.requestId != nil, !actionableDispositions.isEmpty else { return nil }
            var dispositions = actionableDispositions
            var seenPending = Set<Int>()
            for itemId in allEligibleRequestItemIDs {
                if !handledRequestItemIDs.contains(itemId) && seenPending.insert(itemId).inserted {
                    dispositions.append(
                        FulfillDispositionPayload(
                            requestItemId: itemId,
                            action: .pending,
                            stream: nil,
                            destination: nil,
                            subtitles: nil,
                            externalSubtitles: nil,
                            note: nil,
                            reason: nil
                        )
                    )
                }
            }
            return FulfillRequestPayload(
                expectedVersion: context.expectedVersion,
                triggerJellyfinRefresh: nil,
                dispositions: dispositions
            )
        }()

        let standaloneSubtitlesRequest: InstallExternalSubtitlesPayload? = standaloneSubtitleItems.isEmpty
            ? nil
            : InstallExternalSubtitlesPayload(
                mediaType: context.mediaType,
                imdbId: context.imdbId,
                title: context.title,
                year: context.year,
                destinationBaseDir: destinationDir,
                useJellyfinNaming: options.useJellyfinNaming,
                smartNaming: context.mediaType == .series ? options.smartNaming : nil,
                items: standaloneSubtitleItems
            )

        return ExternalMapperSubmissionPlan(
            fulfillPayload: fulfillPayload,
            directDownloads: directDownloads,
            standaloneSubtitlesRequest: standaloneSubtitlesRequest,
            counts: ExternalMapperCounts(
                keptVideos: keptVideos.count,
                pairedSubtitles: pairedSubtitlesCount,
                standaloneSubtitles: standaloneSubtitleItems.count,
                keptUncategorized: keptUncategorized.count,
                removed: removedCount,
                actionableTotal: actionableTotal
            ),
            errors: errors
        )
    }

    static func chunkDirectDownloads(
        _ items: [EnqueueDownloadPayload],
        maxBatchSize: Int = maxDirectDownloadBatch
    ) -> [[EnqueueDownloadPayload]] {
        chunkArray(items, maxChunkSize: min(maxDirectDownloadBatch, max(1, maxBatchSize)))
    }

    static func chunkStandaloneSubtitles(
        _ request: InstallExternalSubtitlesPayload,
        maxBatchSize: Int = maxStandaloneSubtitleBatch
    ) -> [InstallExternalSubtitlesPayload] {
        let cap = min(maxStandaloneSubtitleBatch, max(1, maxBatchSize))
        return chunkArray(request.items, maxChunkSize: cap).map { chunk in
            InstallExternalSubtitlesPayload(
                mediaType: request.mediaType,
                imdbId: request.imdbId,
                title: request.title,
                year: request.year,
                destinationBaseDir: request.destinationBaseDir,
                useJellyfinNaming: request.useJellyfinNaming,
                smartNaming: request.smartNaming,
                items: chunk
            )
        }
    }

    // MARK: - Dynamic Provider Ordering, Badges, Filtering & Retry Metadata (V13, V14, V16)

    static func sortProviders(_ providers: [FulfillmentProviderDTO]) -> [FulfillmentProviderDTO] {
        providers.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.id.localizedCaseInsensitiveCompare(rhs.id) == .orderedAscending
        }
    }

    static func availableSourceProviders(from providers: [FulfillmentProviderDTO]) -> [FulfillmentProviderDTO] {
        sortProviders(providers.filter { $0.enabled && $0.configured })
    }

    static func resolveSelectedProviderID(
        current: String?,
        available: [FulfillmentProviderDTO]
    ) -> String? {
        if let current, available.contains(where: { $0.id == current }) {
            return current
        }
        return available.first?.id
    }

    static func formatFallbackProviderLabel(_ providerId: String) -> String {
        let trimmed = providerId.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "aiostreams": return "AIOStreams"
        case "openlist": return "OpenList"
        case "direct_url": return "Direct URL"
        default:
            let words = trimmed
                .split(whereSeparator: { $0 == "_" || $0 == "-" })
                .filter { !$0.isEmpty }
                .map { segment -> String in
                    let str = String(segment)
                    return str.prefix(1).uppercased() + str.dropFirst()
                }
            return words.isEmpty ? trimmed : words.joined(separator: " ")
        }
    }

    static func fallbackProviderSymbol(for providerId: String) -> String {
        switch providerId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "aiostreams": "sparkles"
        case "openlist": "cloud.fill"
        case "direct_url": "link"
        default: "globe"
        }
    }

    static func fallbackProviderAccentToken(for providerId: String) -> String {
        switch providerId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "aiostreams": "cyan"
        case "openlist": "teal"
        case "direct_url": "amber"
        default: "indigo"
        }
    }

    static func providerBadgeInfo(
        for provider: DownloadSourceProvider,
        providerMap: [String: FulfillmentProviderDTO] = [:]
    ) -> DownloadProviderBadgeInfo? {
        let id = provider.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return nil }

        if let meta = providerMap[id] ?? providerMap[id.lowercased()] {
            guard meta.showBadge else { return nil }
            let trimmedShort = meta.shortLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedDisplay = meta.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = !trimmedShort.isEmpty
                ? trimmedShort
                : (!trimmedDisplay.isEmpty ? trimmedDisplay : formatFallbackProviderLabel(id))
            return DownloadProviderBadgeInfo(
                providerId: id,
                label: label,
                sfSymbolName: meta.sfSymbolName,
                accentToken: meta.accentToken
            )
        }

        return DownloadProviderBadgeInfo(
            providerId: id,
            label: formatFallbackProviderLabel(id),
            sfSymbolName: fallbackProviderSymbol(for: id),
            accentToken: fallbackProviderAccentToken(for: id)
        )
    }

    static func providerBadgeLabel(
        for provider: DownloadSourceProvider,
        providerMap: [String: FulfillmentProviderDTO] = [:]
    ) -> String? {
        providerBadgeInfo(for: provider, providerMap: providerMap)?.label
    }

    static func resolveRetryStrategy(
        for download: DownloadDTO,
        providerMap: [String: FulfillmentProviderDTO] = [:]
    ) -> ProviderRetryStrategy {
        let id = download.sourceProvider.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let meta = providerMap[id] ?? providerMap[id.lowercased()] {
            return meta.retryStrategy
        }
        switch download.sourceProvider {
        case .directUrl: return .freshUrlRequired
        case .openlist: return .autoResolveRef
        case .aiostreams, .unknown: return .autoRefetchStream
        }
    }

    static func requiresFreshURLRetry(
        _ download: DownloadDTO,
        providerMap: [String: FulfillmentProviderDTO] = [:]
    ) -> Bool {
        resolveRetryStrategy(for: download, providerMap: providerMap) == .freshUrlRequired
    }

    static func isDirectURLDownload(
        _ download: DownloadDTO,
        providerMap: [String: FulfillmentProviderDTO] = [:]
    ) -> Bool {
        requiresFreshURLRetry(download, providerMap: providerMap)
    }

    static func isOpenListDownload(
        _ download: DownloadDTO,
        providerMap: [String: FulfillmentProviderDTO] = [:]
    ) -> Bool {
        resolveRetryStrategy(for: download, providerMap: providerMap) == .autoResolveRef
    }

    static func retryButtonLabel(
        for download: DownloadDTO,
        providerMap: [String: FulfillmentProviderDTO] = [:]
    ) -> String {
        requiresFreshURLRetry(download, providerMap: providerMap) ? "Retry URL" : "Retry"
    }

    static func retryFeedbackMessage(
        for download: DownloadDTO,
        providerMap: [String: FulfillmentProviderDTO] = [:]
    ) -> String {
        switch resolveRetryStrategy(for: download, providerMap: providerMap) {
        case .freshUrlRequired:
            return "Re-queued \(download.title) with fresh URL."
        case .autoResolveRef:
            let label = providerBadgeLabel(for: download.sourceProvider, providerMap: providerMap)
                ?? formatFallbackProviderLabel(download.sourceProvider.rawValue)
            return "Re-queued \(download.title) via \(label)."
        case .autoRefetchStream, .unknown:
            return "Re-queued \(download.title) with fresh stream URL."
        }
    }

    static func buildDownloadsProviderFilterOptions(
        providers: [FulfillmentProviderDTO],
        activeDownloads: [DownloadDTO],
        selectedProviderID: String? = nil
    ) -> [DownloadsProviderFilterOption] {
        var activeCounts: [String: Int] = [:]
        for dl in activeDownloads {
            let id = dl.sourceProvider.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { continue }
            activeCounts[id, default: 0] += 1
        }

        let ordered = sortProviders(providers)
        var seen = Set<String>()
        var options: [DownloadsProviderFilterOption] = []

        for provider in ordered {
            seen.insert(provider.id)
            let trimmedShort = provider.shortLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedDisplay = provider.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = !trimmedShort.isEmpty
                ? trimmedShort
                : (!trimmedDisplay.isEmpty ? trimmedDisplay : formatFallbackProviderLabel(provider.id))
            options.append(
                DownloadsProviderFilterOption(
                    id: provider.id,
                    label: label,
                    sfSymbolName: provider.sfSymbolName,
                    activeCount: activeCounts[provider.id] ?? 0
                )
            )
        }

        var unknownIDs = Set<String>()
        for id in activeCounts.keys where !seen.contains(id) {
            unknownIDs.insert(id)
        }
        if let selected = selectedProviderID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !selected.isEmpty,
           selected.lowercased() != "all",
           !seen.contains(selected) {
            unknownIDs.insert(selected)
        }

        for id in unknownIDs.sorted(by: { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }) {
            options.append(
                DownloadsProviderFilterOption(
                    id: id,
                    label: formatFallbackProviderLabel(id),
                    sfSymbolName: fallbackProviderSymbol(for: id),
                    activeCount: activeCounts[id] ?? 0
                )
            )
        }

        return options
    }

    static func isUncategorizedDownload(_ download: DownloadDTO) -> Bool {
        download.fileRole == .uncategorized
    }

    static func buildDirectURLRetryPayload(
        _ draft: DirectURLRetryDraft
    ) -> (payload: RetryDownloadPayload?, errors: [String]) {
        var errors: [String] = []
        let trimmedURL = draft.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !isValidHttpURL(trimmedURL) {
            errors.append("Enter a valid replacement http:// or https:// URL.")
        }

        let parsedHeaders = parseHeaderLines(
            userAgent: draft.userAgent,
            cookie: draft.cookie,
            referer: draft.referer,
            customLines: draft.customHeaders
        )
        errors.append(contentsOf: parsedHeaders.errors)

        guard errors.isEmpty else {
            return (nil, errors)
        }

        return (
            RetryDownloadPayload(
                url: trimmedURL,
                headers: parsedHeaders.headers,
                skipRedirectResolve: draft.skipRedirectResolve
            ),
            []
        )
    }
}
