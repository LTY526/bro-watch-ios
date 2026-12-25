import Foundation

// MARK: - Subtitle Picker Pure Models

struct SubtitleSeasonGroup: Equatable, Identifiable, Sendable {
    let season: Int
    let label: String
    let isSpecials: Bool
    let targets: [SubtitleTargetDTO]
    let actionableCount: Int

    var id: Int { season }
}

struct SubtitleExistingBadge: Equatable, Hashable, Identifiable, Sendable {
    enum Kind: String, Equatable, Hashable, Sendable {
        case existing
        case staged
        case failed
    }

    let id: String
    let kind: Kind
    let code: String
    let label: String
    let detail: String
}

struct SubtitleTargetsEligibilitySummary: Equatable, Sendable {
    let hasAnyTargets: Bool
    let actionableCount: Int
    let unmappedCount: Int
    let downloadingCount: Int
    let onDiskCount: Int
    let canOpen: Bool
    let disabledHint: String?
}

struct SubtitleQuotaGuardState: Equatable, Sendable {
    enum Severity: String, Equatable, Sendable {
        case ok
        case warning
        case danger
        case unknown
    }

    let selectedCount: Int
    let remaining: Int?
    let resetTimeUtc: String?
    let exceedsQuota: Bool
    let isLow: Bool
    let severity: Severity
    let summaryText: String
}

struct BatchSubtitleEpisodeDescriptor: Equatable, Sendable {
    let season: Int
    let episode: Int
    let episodeTitle: String?
    let targetKey: String?
    let downloadId: Int?
    let videoPath: String?
    let videoFilename: String?

    init(
        season: Int,
        episode: Int,
        episodeTitle: String? = nil,
        targetKey: String? = nil,
        downloadId: Int? = nil,
        videoPath: String? = nil,
        videoFilename: String? = nil
    ) {
        self.season = season
        self.episode = episode
        self.episodeTitle = episodeTitle
        self.targetKey = targetKey
        self.downloadId = downloadId
        self.videoPath = videoPath
        self.videoFilename = videoFilename
    }
}

struct BatchSubtitleRow: Equatable, Identifiable, Sendable {
    let rowKey: String
    let season: Int
    let episode: Int
    let episodeTitle: String
    let targetKey: String?
    let downloadId: Int?
    let videoPath: String?
    let videoFilename: String?
    var selectedByLanguage: [String: SubtitleCandidateDTO]
    let alternatives: [SubtitleCandidateDTO]
    let error: String?

    var id: String { rowKey }
}

// MARK: - Pure Subtitle Picker Helpers (1:1 parity with Web subtitle-picker.utils.ts)

enum SubtitlePickerUtils: Sendable {
    static let maxAttachedSubtitlesPerDownload = 20
    static let maxBatchSubtitleItems = 50

    static let commonSubtitleLanguages: [String] = [
        "en",
        "zh-cn",
        "zh-tw",
        "es",
        "fr",
        "de",
        "ja",
        "ko",
        "pt-br",
    ]

    static let languageLabels: [String: String] = [
        "en": "English",
        "zh-cn": "Chinese (Simplified)",
        "zh-tw": "Chinese (Traditional)",
        "es": "Spanish",
        "fr": "French",
        "de": "German",
        "ja": "Japanese",
        "ko": "Korean",
        "pt-br": "Portuguese (BR)",
        "pt": "Portuguese",
        "it": "Italian",
        "ru": "Russian",
        "ar": "Arabic",
        "nl": "Dutch",
        "pl": "Polish",
        "sv": "Swedish",
        "tr": "Turkish",
        "vi": "Vietnamese",
        "th": "Thai",
        "id": "Indonesian",
        "hi": "Hindi",
    ]

    static func formatLanguageCode(_ code: String?) -> String {
        let cleaned = (code ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return cleaned.isEmpty ? "SUB" : cleaned.uppercased()
    }

    static func languageName(_ code: String?) -> String {
        let cleaned = (code ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { return "Unknown" }
        return languageLabels[cleaned] ?? cleaned.uppercased()
    }

    static func resolveAvailableLanguageChoices(
        preferredLanguages: [String]?,
        selectedLanguages: [String] = []
    ) -> [String] {
        let basePreferred: [String] = {
            let normalized = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(preferredLanguages ?? [])
            return normalized.isEmpty ? SettingsPayloadBuilder.defaultSubtitlePreferredLanguages : normalized
        }()
        let sel = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(selectedLanguages)
        return SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(
            basePreferred + sel + commonSubtitleLanguages
        )
    }

    static func resolveInitialSubtitleLanguages(_ preferredLanguages: [String]?) -> [String] {
        let normalized = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(preferredLanguages ?? [])
        return normalized.isEmpty ? SettingsPayloadBuilder.defaultSubtitlePreferredLanguages : normalized
    }

    static func toggleLanguageSelection(current: [String], code: String) -> [String] {
        let normalizedCode = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedCode.isEmpty else { return current }
        let normalizedCurrent = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(current)
        if normalizedCurrent.contains(normalizedCode) {
            if normalizedCurrent.count <= 1 {
                return normalizedCurrent
            }
            return normalizedCurrent.filter { $0 != normalizedCode }
        }
        return SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(normalizedCurrent + [normalizedCode])
    }

    static func isTargetActionable(_ target: SubtitleTargetDTO) -> Bool {
        if target.source == .downloading {
            return (target.downloadId ?? 0) > 0
        }
        let trimmedPath = target.videoPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return target.pathResolved && !trimmedPath.isEmpty
    }

    static func summarizeTargetsEligibility(
        response: SubtitleTargetsResponse?,
        mediaType: CatalogMediaType,
        loading: Bool = false
    ) -> SubtitleTargetsEligibilitySummary {
        let defaultDisabledHint: String = if loading {
            "Checking library and active downloads…"
        } else if mediaType == .movie {
            "Download this movie or add it to Jellyfin first to find subtitles."
        } else {
            "Download at least one episode or add it to Jellyfin first to find subtitles."
        }

        guard let response else {
            return SubtitleTargetsEligibilitySummary(
                hasAnyTargets: false,
                actionableCount: 0,
                unmappedCount: 0,
                downloadingCount: 0,
                onDiskCount: 0,
                canOpen: false,
                disabledHint: defaultDisabledHint
            )
        }

        var actionableCount = 0
        var unmappedCount = 0
        var downloadingCount = 0
        var onDiskCount = 0

        for target in response.targets {
            if isTargetActionable(target) {
                actionableCount += 1
            } else if !target.pathResolved {
                unmappedCount += 1
            }
            if target.source == .downloading {
                downloadingCount += 1
            } else {
                onDiskCount += 1
            }
        }

        let hasAnyTargets = !response.targets.isEmpty
        return SubtitleTargetsEligibilitySummary(
            hasAnyTargets: hasAnyTargets,
            actionableCount: actionableCount,
            unmappedCount: unmappedCount,
            downloadingCount: downloadingCount,
            onDiskCount: onDiskCount,
            canOpen: hasAnyTargets,
            disabledHint: hasAnyTargets ? nil : defaultDisabledHint
        )
    }

    static func groupTargetsBySeason(_ targets: [SubtitleTargetDTO]) -> [SubtitleSeasonGroup] {
        var bySeason: [Int: [SubtitleTargetDTO]] = [:]
        for target in targets {
            let season = target.season ?? 0
            bySeason[season, default: []].append(target)
        }

        let sortedSeasons = bySeason.keys.sorted { lhs, rhs in
            if lhs == 0 && rhs != 0 { return false }
            if rhs == 0 && lhs != 0 { return true }
            return lhs < rhs
        }

        return sortedSeasons.map { season in
            let seasonTargets = (bySeason[season] ?? []).sorted { lhs, rhs in
                let epDiff = (lhs.episode ?? 0) - (rhs.episode ?? 0)
                if epDiff != 0 { return epDiff < 0 }
                return lhs.targetKey < rhs.targetKey
            }
            return SubtitleSeasonGroup(
                season: season,
                label: season == 0 ? "Season 00 · Specials" : "Season \(season)",
                isSpecials: season == 0,
                targets: seasonTargets,
                actionableCount: seasonTargets.filter(isTargetActionable).count
            )
        }
    }

    static func targetSubtitleBadges(_ target: SubtitleTargetDTO) -> [SubtitleExistingBadge] {
        var badges: [SubtitleExistingBadge] = []
        var seen: Set<String> = []

        for existing in target.existingSubtitles {
            let extClean = existing.extension.hasPrefix(".") ? String(existing.extension.dropFirst()) : existing.extension
            let code = (existing.language ?? (extClean.isEmpty ? "sub" : extClean)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let key = "existing:\(code):\(existing.filename)"
            guard seen.insert(key).inserted else { continue }
            badges.append(
                SubtitleExistingBadge(
                    id: key,
                    kind: .existing,
                    code: code,
                    label: formatLanguageCode(existing.language ?? extClean),
                    detail: existing.filename
                )
            )
        }

        for staged in target.stagedSubtitles {
            if staged.status == .moved { continue }
            let code = staged.language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let kind: SubtitleExistingBadge.Kind = staged.status == .failed ? .failed : .staged
            let key = "\(kind.rawValue):\(staged.id):\(code)"
            guard seen.insert(key).inserted else { continue }
            let label = kind == .failed
                ? "\(formatLanguageCode(code)) FAILED"
                : "\(formatLanguageCode(code)) STAGED"
            let detail = kind == .failed
                ? (staged.errorMessage ?? "Subtitle staging failed")
                : (staged.releaseName ?? "Staged \(code) subtitle")
            badges.append(
                SubtitleExistingBadge(
                    id: key,
                    kind: kind,
                    code: code,
                    label: label,
                    detail: detail
                )
            )
        }

        return badges
    }

    static func targetHasAnyLanguage(_ target: SubtitleTargetDTO, languages: [String]) -> Bool {
        let normalized = Set(SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(languages))
        if normalized.isEmpty {
            return !target.existingSubtitles.isEmpty
                || target.stagedSubtitles.contains { $0.status == .staged }
        }

        for existing in target.existingSubtitles {
            if let lang = existing.language?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               normalized.contains(lang) {
                return true
            }
        }
        for staged in target.stagedSubtitles {
            if staged.status == .staged,
               normalized.contains(staged.language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) {
                return true
            }
        }
        return false
    }

    static func formatTargetLabel(_ target: SubtitleTargetDTO) -> String {
        if target.mediaType == .series, let season = target.season, let episode = target.episode {
            let base = WatchFormatting.episodeCode(season: season, episode: episode)
            if let range = target.multiEpisodeRange, range.end > range.start {
                return "\(base)-E\(String(format: "%02d", range.end))"
            }
            return base
        }
        if let filename = target.videoFilename, !filename.isEmpty {
            return filename
        }
        return "Movie File"
    }

    static func formatPathResolutionReason(_ reason: String?) -> String {
        switch reason {
        case "UNMAPPED_JELLYFIN_PATH":
            "Jellyfin file path does not match any Library Root mapping. Set the Jellyfin Path in Settings → Jellyfin & Library Roots."
        case "FILE_NOT_FOUND":
            "Mapped video file was not found on disk at the configured container path."
        case let value? where !value.isEmpty:
            "Unable to resolve local video file (\(value))."
        default:
            "Unable to resolve local video file path."
        }
    }

    static func isValidImdbId(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.range(of: #"^tt\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func validateSearchInput(
        matchImdb: Bool,
        imdbId: String?,
        query: String,
        languages: [String]
    ) -> String? {
        let normalizedLangs = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(languages)
        if normalizedLangs.isEmpty {
            return "Select at least one subtitle language."
        }
        let hasQuery = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasImdb = isValidImdbId(imdbId)
        if !matchImdb && !hasQuery {
            return "Enter a search term when \"Match IMDb ID\" is turned off."
        }
        if matchImdb && !hasImdb && !hasQuery {
            return "Enter a search term or IMDb ID to search subtitles."
        }
        return nil
    }

    static func buildSearchPayload(
        mediaType: CatalogMediaType,
        imdbId: String?,
        season: Int?,
        episode: Int?,
        query: String,
        matchImdb: Bool,
        languages: [String],
        videoFilename: String?
    ) -> SubtitleSearchRequestPayload {
        let normalizedLangs = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(languages)
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedImdb = imdbId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVideo = videoFilename?.trimmingCharacters(in: .whitespacesAndNewlines)

        return SubtitleSearchRequestPayload(
            mediaType: mediaType,
            imdbId: (matchImdb && isValidImdbId(trimmedImdb)) ? trimmedImdb : nil,
            season: mediaType == .series ? season : nil,
            episode: mediaType == .series ? episode : nil,
            query: trimmedQuery.isEmpty ? nil : trimmedQuery,
            matchImdb: matchImdb,
            languages: normalizedLangs.isEmpty ? nil : normalizedLangs,
            videoFilename: (trimmedVideo?.isEmpty == false) ? trimmedVideo : nil
        )
    }

    static func candidateSelectionKey(_ candidate: SubtitleCandidateDTO) -> String {
        "\(candidate.provider):\(candidate.providerFileId)"
    }

    static func toggleCandidateSelection(
        current: [SubtitleCandidateDTO],
        candidate: SubtitleCandidateDTO,
        maxItems: Int = maxAttachedSubtitlesPerDownload
    ) -> [SubtitleCandidateDTO] {
        let key = candidateSelectionKey(candidate)
        if current.contains(where: { candidateSelectionKey($0) == key }) {
            return current.filter { candidateSelectionKey($0) != key }
        }
        if current.count >= maxItems {
            return current
        }
        return current + [candidate]
    }

    static func toSelectionInputs(_ candidates: [SubtitleCandidateDTO]) -> [SubtitleSelectionInput] {
        var seen: Set<String> = []
        var items: [SubtitleSelectionInput] = []
        for candidate in candidates {
            let key = candidateSelectionKey(candidate)
            guard seen.insert(key).inserted else { continue }
            let releaseName = candidate.release.isEmpty ? (candidate.fileName.isEmpty ? nil : candidate.fileName) : candidate.release
            items.append(
                SubtitleSelectionInput(
                    provider: "opensubtitles",
                    providerFileId: candidate.providerFileId,
                    language: candidate.language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                    releaseName: releaseName
                )
            )
        }
        return items
    }

    static func buildStandaloneDownloadItems(
        target: SubtitleTargetDTO,
        candidates: [SubtitleCandidateDTO]
    ) -> [DownloadSubtitleItemPayload] {
        guard isTargetActionable(target) else { return [] }
        var seen: Set<String> = []
        var items: [DownloadSubtitleItemPayload] = []
        for candidate in candidates {
            let key = candidateSelectionKey(candidate)
            guard seen.insert(key).inserted else { continue }
            let releaseName = candidate.release.isEmpty ? (candidate.fileName.isEmpty ? nil : candidate.fileName) : candidate.release
            items.append(
                DownloadSubtitleItemPayload(
                    provider: "opensubtitles",
                    providerFileId: candidate.providerFileId,
                    language: candidate.language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                    releaseName: releaseName,
                    videoPath: target.source == .downloading ? nil : target.videoPath,
                    downloadId: target.source == .downloading ? target.downloadId : nil
                )
            )
        }
        return items
    }

    static func validateBatchMatchInput(
        imdbId: String,
        languages: [String],
        matchImdb: Bool,
        releaseHint: String,
        episodesCount: Int
    ) -> String? {
        if !isValidImdbId(imdbId) {
            return "A valid IMDb ID is required for batch subtitle matching."
        }
        if SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(languages).isEmpty {
            return "Select at least one subtitle language."
        }
        if episodesCount <= 0 {
            return "Select at least one eligible episode to match subtitles."
        }
        if episodesCount > maxBatchSubtitleItems {
            return "At most \(maxBatchSubtitleItems) episodes can be batch-matched at once."
        }
        if !matchImdb && releaseHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Enter a release hint when \"Match IMDb ID\" is turned off."
        }
        return nil
    }

    static func buildBatchMatchPayload(
        imdbId: String,
        season: Int,
        languages: [String],
        releaseHint: String,
        matchImdb: Bool,
        episodes: [BatchSubtitleEpisodeDescriptor]
    ) -> BatchSubtitleMatchRequestPayload {
        let normalizedLangs = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(languages)
        let trimmedHint = releaseHint.trimmingCharacters(in: .whitespacesAndNewlines)

        let epInputs = episodes.prefix(maxBatchSubtitleItems).map { ep in
            BatchSubtitleEpisodeInput(
                episode: ep.episode,
                videoFilename: ep.videoFilename?.trimmingCharacters(in: .whitespacesAndNewlines),
                targetKey: ep.targetKey?.trimmingCharacters(in: .whitespacesAndNewlines),
                downloadId: ep.downloadId,
                videoPath: ep.videoPath?.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        return BatchSubtitleMatchRequestPayload(
            imdbId: imdbId.trimmingCharacters(in: .whitespacesAndNewlines),
            season: season,
            languages: normalizedLangs.isEmpty ? nil : normalizedLangs,
            releaseHint: trimmedHint.isEmpty ? nil : trimmedHint,
            matchImdb: matchImdb,
            episodes: Array(epInputs)
        )
    }

    static func batchRowKey(season: Int, episode: Int, targetKey: String? = nil) -> String {
        if let targetKey, !targetKey.isEmpty {
            return "\(season):\(episode):\(targetKey)"
        }
        return "\(season):\(episode)"
    }

    static func createBatchSubtitleRows(
        descriptors: [BatchSubtitleEpisodeDescriptor],
        response: BatchSubtitleMatchResponse
    ) -> [BatchSubtitleRow] {
        let languages = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(response.languages)
        var byTargetKey: [String: BatchSubtitleEpisodeResult] = [:]
        var byEpisode: [Int: BatchSubtitleEpisodeResult] = [:]

        for result in response.results {
            if let key = result.targetKey, !key.isEmpty {
                byTargetKey[key] = result
            }
            if byEpisode[result.episode] == nil {
                byEpisode[result.episode] = result
            }
        }

        return descriptors.map { desc in
            let matched = (desc.targetKey.flatMap { byTargetKey[$0] }) ?? byEpisode[desc.episode]
            var alternatives = matched?.alternatives ?? []
            var selectedByLanguage: [String: SubtitleCandidateDTO] = [:]

            for lang in languages {
                let pickedFromMap = matched?.matchedByLanguage[lang] ?? nil
                let fallbackSingle: SubtitleCandidateDTO? = {
                    guard languages.count == 1,
                          let candidate = matched?.matchedSubtitle,
                          candidate.language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == lang else {
                        return nil
                    }
                    return candidate
                }()
                if let picked = pickedFromMap ?? fallbackSingle {
                    selectedByLanguage[lang] = picked
                    if !alternatives.contains(where: { candidateSelectionKey($0) == candidateSelectionKey(picked) }) {
                        alternatives.insert(picked, at: 0)
                    }
                }
            }

            let titleClean = desc.episodeTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return BatchSubtitleRow(
                rowKey: batchRowKey(season: desc.season, episode: desc.episode, targetKey: desc.targetKey),
                season: desc.season,
                episode: desc.episode,
                episodeTitle: titleClean.isEmpty ? "Episode \(desc.episode)" : titleClean,
                targetKey: desc.targetKey,
                downloadId: desc.downloadId,
                videoPath: desc.videoPath,
                videoFilename: desc.videoFilename,
                selectedByLanguage: selectedByLanguage,
                alternatives: alternatives,
                error: matched?.error
            )
        }
    }

    static func alternativesForLanguage(
        row: BatchSubtitleRow,
        language: String
    ) -> [SubtitleCandidateDTO] {
        let lang = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = row.alternatives.filter {
            $0.language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == lang
        }
        if let selected = row.selectedByLanguage[lang],
           !filtered.contains(where: { candidateSelectionKey($0) == candidateSelectionKey(selected) }) {
            return [selected] + filtered
        }
        return filtered
    }

    static func swapBatchSelection(
        rows: [BatchSubtitleRow],
        rowKey: String,
        language: String,
        providerFileId: String?
    ) -> [BatchSubtitleRow] {
        let lang = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return rows.map { row in
            guard row.rowKey == rowKey else { return row }
            var copy = row
            guard let providerFileId, !providerFileId.isEmpty else {
                copy.selectedByLanguage.removeValue(forKey: lang)
                return copy
            }
            if let candidate = alternativesForLanguage(row: row, language: lang)
                .first(where: { $0.providerFileId == providerFileId }) {
                copy.selectedByLanguage[lang] = candidate
            } else {
                copy.selectedByLanguage.removeValue(forKey: lang)
            }
            return copy
        }
    }

    static func selectedCandidates(for row: BatchSubtitleRow, languages: [String]) -> [SubtitleCandidateDTO] {
        let normalizedLangs = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(languages)
        var seen: Set<String> = []
        var picked: [SubtitleCandidateDTO] = []
        for lang in normalizedLangs {
            guard let candidate = row.selectedByLanguage[lang] else { continue }
            let key = candidateSelectionKey(candidate)
            guard seen.insert(key).inserted else { continue }
            picked.append(candidate)
        }
        return picked
    }

    static func countBatchSelectedSubtitles(rows: [BatchSubtitleRow], languages: [String]) -> Int {
        rows.reduce(0) { $0 + selectedCandidates(for: $1, languages: languages).count }
    }

    static func buildBatchDownloadItems(
        rows: [BatchSubtitleRow],
        languages: [String]
    ) -> [DownloadSubtitleItemPayload] {
        var items: [DownloadSubtitleItemPayload] = []
        for row in rows {
            let candidates = selectedCandidates(for: row, languages: languages)
            for candidate in candidates {
                let releaseName = candidate.release.isEmpty
                    ? (candidate.fileName.isEmpty ? nil : candidate.fileName)
                    : candidate.release
                if let downloadId = row.downloadId, downloadId > 0 {
                    items.append(
                        DownloadSubtitleItemPayload(
                            provider: "opensubtitles",
                            providerFileId: candidate.providerFileId,
                            language: candidate.language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                            releaseName: releaseName,
                            videoPath: nil,
                            downloadId: downloadId
                        )
                    )
                } else if let videoPath = row.videoPath?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !videoPath.isEmpty {
                    items.append(
                        DownloadSubtitleItemPayload(
                            provider: "opensubtitles",
                            providerFileId: candidate.providerFileId,
                            language: candidate.language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                            releaseName: releaseName,
                            videoPath: videoPath,
                            downloadId: nil
                        )
                    )
                }
            }
        }
        return items
    }

    static func buildBatchSelectionsMap(
        rows: [BatchSubtitleRow],
        languages: [String]
    ) -> [String: [SubtitleSelectionInput]] {
        var map: [String: [SubtitleSelectionInput]] = [:]
        for row in rows {
            let candidates = selectedCandidates(for: row, languages: languages)
            guard !candidates.isEmpty else { continue }
            let key = "\(row.season):\(row.episode)"
            let inputs = toSelectionInputs(candidates)
            map[key, default: []].append(contentsOf: inputs)
        }
        return map
    }

    static func evaluateQuotaGuard(
        selectedCount: Int,
        quota: SubtitleQuotaInfo?
    ) -> SubtitleQuotaGuardState {
        let safeSelected = max(0, selectedCount)
        let remaining = quota?.remaining.map { max(0, $0) }
        let resetTimeUtc = quota?.resetTimeUtc

        guard let remaining else {
            return SubtitleQuotaGuardState(
                selectedCount: safeSelected,
                remaining: nil,
                resetTimeUtc: resetTimeUtc,
                exceedsQuota: false,
                isLow: false,
                severity: .unknown,
                summaryText: safeSelected > 0
                    ? "\(safeSelected) subtitle\(safeSelected == 1 ? "" : "s") selected · OpenSubtitles daily quota will update after download."
                    : "OpenSubtitles daily quota will update after download."
            )
        }

        let exceedsQuota = safeSelected > remaining
        let remainingAfter = remaining - safeSelected
        let isLow = !exceedsQuota && (remaining == 0 || remainingAfter <= 3)

        let summaryText: String = if exceedsQuota {
            "Selected \(safeSelected) subtitle\(safeSelected == 1 ? "" : "s"), exceeding remaining daily quota (\(remaining) left). Reduce selection or upgrade OpenSubtitles account."
        } else if remaining == 0 {
            "Daily OpenSubtitles download quota is exhausted (0 remaining)."
        } else if safeSelected > 0 {
            "\(safeSelected) selected · \(remaining) daily download\(remaining == 1 ? "" : "s") remaining (\(remainingAfter) left after)."
        } else {
            "\(remaining) daily OpenSubtitles download\(remaining == 1 ? "" : "s") remaining."
        }

        let severity: SubtitleQuotaGuardState.Severity = if exceedsQuota || remaining == 0 {
            .danger
        } else if isLow {
            .warning
        } else {
            .ok
        }

        return SubtitleQuotaGuardState(
            selectedCount: safeSelected,
            remaining: remaining,
            resetTimeUtc: resetTimeUtc,
            exceedsQuota: exceedsQuota,
            isLow: isLow,
            severity: severity,
            summaryText: summaryText
        )
    }

    static func formatWarningsSummary(_ warnings: [SubtitleWarningDTO]?) -> String? {
        guard let warnings, !warnings.isEmpty else { return nil }
        if warnings.count == 1, let first = warnings.first {
            return "Subtitle (\(formatLanguageCode(first.language))) failed: \(first.message)"
        }
        let first = warnings[0]
        return "\(warnings.count) subtitles failed to stage (\(formatLanguageCode(first.language)): \(first.message)). You can retry via Find Subtitles."
    }

    static func chunkDownloadItems(
        _ items: [DownloadSubtitleItemPayload],
        chunkSize: Int = maxBatchSubtitleItems
    ) -> [[DownloadSubtitleItemPayload]] {
        let size = max(1, chunkSize)
        guard !items.isEmpty else { return [] }
        var chunks: [[DownloadSubtitleItemPayload]] = []
        var index = 0
        while index < items.count {
            let end = min(index + size, items.count)
            chunks.append(Array(items[index..<end]))
            index = end
        }
        return chunks
    }
}
