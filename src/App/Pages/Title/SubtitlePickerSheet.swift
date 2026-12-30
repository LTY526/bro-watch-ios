import SwiftUI

struct SubtitlePickerSheet: View {
    private enum SeriesMode: String, CaseIterable, Identifiable {
        case single
        case batch

        var id: String { rawValue }

        var title: String {
            switch self {
            case .single: "Single Episode"
            case .batch: "Batch Season Match"
            }
        }
    }

    @Environment(AuthSessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let server: ServerProfile
    let mediaType: CatalogMediaType
    let imdbId: String
    let title: String
    let year: String?
    let posterUrl: String?
    let initialTargetsResponse: SubtitleTargetsResponse?
    let onTargetsUpdated: ((SubtitleTargetsResponse) -> Void)?
    let onCompleted: ((String) -> Void)?

    @State private var targetsResponse: SubtitleTargetsResponse?
    @State private var isLoadingTargets: Bool = false
    @State private var targetsError: String?

    @State private var seriesMode: SeriesMode = .single
    @State private var activeSeason: Int = 1
    @State private var selectedTargetKey: String?

    // Single search state
    @State private var searchQuery: String = ""
    @State private var matchImdb: Bool = true
    @State private var selectedLanguages: [String] = SettingsPayloadBuilder.defaultSubtitlePreferredLanguages
    @State private var searchResults: [SubtitleCandidateDTO] = []
    @State private var hasSearchedOnce: Bool = false
    @State private var isSearching: Bool = false
    @State private var searchError: String?
    @State private var selectedCandidates: [SubtitleCandidateDTO] = []

    // Batch match state (Series)
    @State private var batchSelectedTargetKeys: Set<String> = []
    @State private var batchReleaseHint: String = ""
    @State private var batchMatchImdb: Bool = true
    @State private var batchRows: [BatchSubtitleRow] = []
    @State private var batchMatchedLanguages: [String] = []
    @State private var isBatchMatching: Bool = false
    @State private var batchError: String?

    // Quota & download state
    @State private var quotaInfo: SubtitleQuotaInfo?
    @State private var isDownloading: Bool = false
    @State private var feedbackMessage: String?
    @State private var warningMessage: String?
    @State private var downloadError: String?

    @FocusState private var isQueryFocused: Bool

    init(
        server: ServerProfile,
        mediaType: CatalogMediaType,
        imdbId: String,
        title: String,
        year: String? = nil,
        posterUrl: String? = nil,
        initialTargetsResponse: SubtitleTargetsResponse? = nil,
        onTargetsUpdated: ((SubtitleTargetsResponse) -> Void)? = nil,
        onCompleted: ((String) -> Void)? = nil
    ) {
        self.server = server
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.title = title
        self.year = year
        self.posterUrl = posterUrl
        self.initialTargetsResponse = initialTargetsResponse
        self.onTargetsUpdated = onTargetsUpdated
        self.onCompleted = onCompleted
    }

    // MARK: - Derived State

    private var targets: [SubtitleTargetDTO] {
        targetsResponse?.targets ?? []
    }

    private var hasConfiguredProvider: Bool {
        targetsResponse?.hasConfiguredProvider ?? false
    }

    private var seasonGroups: [SubtitleSeasonGroup] {
        guard mediaType == .series else { return [] }
        return SubtitlePickerUtils.groupTargetsBySeason(targets)
    }

    private var activeSeasonTargets: [SubtitleTargetDTO] {
        if mediaType == .movie {
            return targets
        }
        return seasonGroups.first(where: { $0.season == activeSeason })?.targets ?? []
    }

    private var actionableSeasonTargets: [SubtitleTargetDTO] {
        activeSeasonTargets.filter(SubtitlePickerUtils.isTargetActionable)
    }

    private var selectedTarget: SubtitleTargetDTO? {
        if let key = selectedTargetKey,
           let matched = activeSeasonTargets.first(where: { $0.targetKey == key }) {
            return matched
        }
        return activeSeasonTargets.first(where: SubtitlePickerUtils.isTargetActionable) ?? activeSeasonTargets.first
    }

    private var availableLanguageChoices: [String] {
        SubtitlePickerUtils.resolveAvailableLanguageChoices(
            preferredLanguages: targetsResponse?.preferredLanguages,
            selectedLanguages: selectedLanguages
        )
    }

    private var isSingleMode: Bool {
        mediaType == .movie || seriesMode == .single
    }

    private var activeBatchLanguages: [String] {
        batchMatchedLanguages.isEmpty ? selectedLanguages : batchMatchedLanguages
    }

    private var batchSelectedSubtitleCount: Int {
        SubtitlePickerUtils.countBatchSelectedSubtitles(rows: batchRows, languages: activeBatchLanguages)
    }

    private var pendingDownloadCount: Int {
        isSingleMode ? selectedCandidates.count : batchSelectedSubtitleCount
    }

    private var quotaGuard: SubtitleQuotaGuardState {
        SubtitlePickerUtils.evaluateQuotaGuard(selectedCount: pendingDownloadCount, quota: quotaInfo)
    }

    private var canDownload: Bool {
        guard hasConfiguredProvider, !isDownloading else { return false }
        if isSingleMode {
            guard let target = selectedTarget, SubtitlePickerUtils.isTargetActionable(target) else {
                return false
            }
            return !selectedCandidates.isEmpty
        }
        return batchSelectedSubtitleCount > 0
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: BroLayoutMetrics.sectionSpacing) {
                    headerCard

                    if let warning = targetsResponse?.jellyfinWarning, !warning.isEmpty {
                        BroInlineStatusBanner(message: warning, style: .warning)
                            .accessibilityIdentifier("subtitlePicker.jellyfinWarning")
                    }

                    if let feedbackMessage {
                        BroInlineStatusBanner(
                            message: feedbackMessage,
                            style: .success,
                            onDismiss: { self.feedbackMessage = nil }
                        )
                        .accessibilityIdentifier("subtitlePicker.feedbackBanner")
                    }

                    if let warningMessage {
                        BroInlineStatusBanner(
                            message: warningMessage,
                            style: .warning,
                            onDismiss: { self.warningMessage = nil }
                        )
                        .accessibilityIdentifier("subtitlePicker.warningBanner")
                    }

                    if let downloadError {
                        BroInlineStatusBanner(
                            message: downloadError,
                            style: .error,
                            onDismiss: { self.downloadError = nil }
                        )
                        .accessibilityIdentifier("subtitlePicker.errorBanner")
                    }

                    if let targetsError {
                        BroInlineStatusBanner(message: targetsError, style: .error)
                    }

                    if isLoadingTargets && targetsResponse == nil {
                        BroCardContainer(title: "Loading Subtitle Targets") {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .tint(BroColor.accent)
                                Text("Checking active downloads and Jellyfin files…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                        }
                    } else if let response = targetsResponse, !response.hasConfiguredProvider {
                        ContentUnavailableView(
                            "OpenSubtitles Not Configured",
                            systemImage: "captions.bubble",
                            description: Text("Add an OpenSubtitles REST API key in Admin → Server Settings → Subtitles before searching or downloading subtitles.")
                        )
                        .padding(.vertical, BroSpacing.xxl)
                        .accessibilityIdentifier("subtitlePicker.unconfiguredCard")
                    } else if targets.isEmpty {
                        ContentUnavailableView(
                            "No Eligible Video Targets",
                            systemImage: "film.stack",
                            description: Text(
                                mediaType == .movie
                                    ? "Download this movie or add it to Jellyfin first."
                                    : "Download at least one episode or add it to Jellyfin first."
                            )
                        )
                        .padding(.vertical, BroSpacing.xxl)
                        .accessibilityIdentifier("subtitlePicker.noTargetsCard")
                    } else {
                        if mediaType == .series {
                            seriesControlsSection
                        } else if let target = selectedTarget {
                            movieTargetCard(target)
                        }

                        if isSingleMode {
                            singleSearchSection
                        } else {
                            batchMatchSection
                        }

                        if quotaInfo != nil || pendingDownloadCount > 0 {
                            quotaBanner
                        }
                    }
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.top, BroLayoutMetrics.sectionSpacing)
                .padding(.bottom, BroLayoutMetrics.sectionSpacing + 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(BroColor.paper.ignoresSafeArea())
            .navigationTitle("Find Subtitles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                    .disabled(isDownloading)
                    .accessibilityIdentifier("subtitlePicker.closeButton")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if hasConfiguredProvider && !targets.isEmpty {
                    bottomActionBar
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("subtitlePicker.root")
            .task {
                await initialize()
            }
        }
        .tint(BroColor.accent)
        .interactiveDismissDisabled(isDownloading)
    }

    // MARK: - Header & Targets

    private var headerCard: some View {
        BroCardContainer(
            title: mediaType == .series ? "Series Subtitles" : "Movie Subtitles",
            trailing: "\(targets.count) target\(targets.count == 1 ? "" : "s")"
        ) {
            HStack(spacing: 12) {
                ArtworkImageView(
                    urlString: posterUrl,
                    mediaType: mediaType,
                    cornerRadius: BroRadius.subTile
                )
                .frame(width: 44, height: 66)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        if let year, !year.isEmpty {
                            Text(year)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(imdbId)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }

                    Text("Saves as <videoStem>.<lang>.<ext> (auto-suffixed on collision).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
    }

    private func movieTargetCard(_ target: SubtitleTargetDTO) -> some View {
        BroCardContainer(
            title: "Video Target",
            trailing: target.sourceBadgeLabel
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if targets.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(targets) { item in
                                BroFilterChip(
                                    title: SubtitlePickerUtils.formatTargetLabel(item),
                                    isSelected: item.targetKey == target.targetKey
                                ) {
                                    AppHaptics.selection()
                                    selectTarget(item)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                targetSummaryRow(target)
            }
        }
    }

    @ViewBuilder
    private var seriesControlsSection: some View {
        if !seasonGroups.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(seasonGroups) { group in
                        BroFilterChip(
                            title: group.label,
                            count: group.targets.count,
                            isSelected: activeSeason == group.season
                        ) {
                            AppHaptics.selection()
                            switchSeason(to: group.season)
                        }
                        .accessibilityIdentifier("subtitlePicker.season.\(group.season)")
                    }
                }
                .padding(.vertical, 2)
            }
        }

        Picker("Subtitle Mode", selection: $seriesMode) {
            ForEach(SeriesMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("subtitlePicker.modePicker")
        .onChange(of: seriesMode) { _, next in
            AppHaptics.selection()
            downloadError = nil
            if next == .batch && batchSelectedTargetKeys.isEmpty {
                selectMissingBatchTargets()
            }
        }
    }

    private func targetSummaryRow(_ target: SubtitleTargetDTO) -> some View {
        let badges = SubtitlePickerUtils.targetSubtitleBadges(target)
        let actionable = SubtitlePickerUtils.isTargetActionable(target)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                BroStatusPill(target.sourceBadgeLabel, tint: sourceTint(for: target))
                if target.mediaType == .series {
                    Text(SubtitlePickerUtils.formatTargetLabel(target))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(BroColor.accent)
                }
                Spacer()
                if !actionable {
                    BroStatusPill("UNMAPPED", tint: BroColor.statusWarning)
                }
            }

            if let filename = target.videoFilename, !filename.isEmpty {
                Text(filename)
                    .font(.caption.weight(.medium).monospaced())
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            }

            if !actionable {
                Text(SubtitlePickerUtils.formatPathResolutionReason(target.pathResolutionReason))
                    .font(.caption2)
                    .foregroundStyle(BroColor.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !badges.isEmpty {
                FlowChipsLayout(spacing: 6) {
                    ForEach(badges) { badge in
                        BroStatusPill(badge.label, tint: badgeTint(badge.kind))
                    }
                }
            } else {
                Text("No external or staged subtitles detected yet.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .broInsetSubCard()
    }

    // MARK: - Single Search Section

    @ViewBuilder
    private var singleSearchSection: some View {
        if mediaType == .series {
            BroCardContainer(
                title: "Eligible Episodes",
                trailing: "\(activeSeasonTargets.count)"
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(activeSeasonTargets) { target in
                                let isSelected = selectedTarget?.targetKey == target.targetKey
                                BroFilterChip(
                                    title: SubtitlePickerUtils.formatTargetLabel(target),
                                    isSelected: isSelected
                                ) {
                                    AppHaptics.selection()
                                    selectTarget(target)
                                }
                                .accessibilityIdentifier("subtitlePicker.target.\(target.season ?? 0).\(target.episode ?? 0)")
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    if let target = selectedTarget {
                        targetSummaryRow(target)
                    }
                }
            }
        }

        BroCardContainer(title: "Search OpenSubtitles") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)

                    TextField("Optional search term (release, title…)", text: $searchQuery)
                        .font(.subheadline)
                        .focused($isQueryFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { Task { await runSingleSearch() } }
                        .accessibilityIdentifier("subtitlePicker.searchField")

                    if !searchQuery.isEmpty {
                        Button {
                            AppHaptics.selection()
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search term")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .broInsetSubCard(highlighted: isQueryFocused)

                Toggle("Match IMDb ID", isOn: $matchImdb)
                    .font(.subheadline.weight(.medium))
                    .tint(BroColor.accent)
                    .accessibilityIdentifier("subtitlePicker.matchImdbToggle")

                languageChipsRow

                Button {
                    Task { await runSingleSearch() }
                } label: {
                    HStack(spacing: 8) {
                        if isSearching {
                            ProgressView()
                                .controlSize(.small)
                            Text("Searching…")
                        } else {
                            Label("Search Subtitles", systemImage: "magnifyingglass")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broOutline)
                .disabled(isSearching || isDownloading)
                .accessibilityIdentifier("subtitlePicker.searchButton")
            }
        }

        if let searchError {
            BroInlineStatusBanner(message: searchError, style: .error)
        }

        if isSearching {
            BroCardContainer(title: "Searching") {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(BroColor.accent)
                    Text("Querying OpenSubtitles…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
            }
        } else if hasSearchedOnce && searchResults.isEmpty {
            ContentUnavailableView(
                "No Subtitles Found",
                systemImage: "captions.bubble",
                description: Text("Try adding more languages, editing the search term, or turning off Match IMDb ID.")
            )
            .padding(.vertical, BroSpacing.xxl)
            .accessibilityIdentifier("subtitlePicker.emptyResults")
        } else if !searchResults.isEmpty {
            BroCardContainer(
                title: "Subtitle Results",
                trailing: "\(selectedCandidates.count) selected · \(searchResults.count) found"
            ) {
                LazyVStack(spacing: 8) {
                    ForEach(searchResults) { candidate in
                        candidateRow(candidate)
                    }
                }
            }
        }
    }

    private func candidateRow(_ candidate: SubtitleCandidateDTO) -> some View {
        let isSelected = selectedCandidates.contains {
            SubtitlePickerUtils.candidateSelectionKey($0) == SubtitlePickerUtils.candidateSelectionKey(candidate)
        }

        return Button {
            AppHaptics.selection()
            selectedCandidates = SubtitlePickerUtils.toggleCandidateSelection(
                current: selectedCandidates,
                candidate: candidate
            )
            downloadError = nil
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    FlowChipsLayout(spacing: 5) {
                        BroStatusPill(SubtitlePickerUtils.formatLanguageCode(candidate.language), tint: BroColor.accent)
                        if candidate.bestMatch {
                            BroStatusPill("BEST MATCH", tint: BroColor.statusPositive, filled: true)
                        }
                        if candidate.fromTrusted {
                            BroStatusPill("TRUSTED", tint: BroColor.accent)
                        }
                        if candidate.hearingImpaired {
                            BroStatusPill("HI", tint: BroPreset.indigo.palette.accent)
                        }
                        if candidate.foreignPartsOnly {
                            BroStatusPill("FORCED", tint: BroColor.statusWarning)
                        }
                        if candidate.aiTranslated {
                            BroStatusPill("AI", tint: BroColor.chartReserved)
                        } else if candidate.machineTranslated {
                            BroStatusPill("MT", tint: BroColor.chartReserved)
                        }
                    }

                    Spacer(minLength: 4)

                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? BroColor.accent : .secondary)
                }

                Text(candidate.release.isEmpty ? candidate.fileName : candidate.release)
                    .font(.caption.weight(.semibold).monospaced())
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)

                HStack(spacing: 10) {
                    if candidate.downloadCount > 0 {
                        Label("\(candidate.downloadCount)", systemImage: "arrow.down.circle")
                    }
                    if candidate.rating > 0 {
                        Label(String(format: "%.1f", candidate.rating), systemImage: "star.fill")
                    }
                    if let fps = candidate.fps, fps > 0 {
                        Text(String(format: "%.3g fps", fps))
                    }
                    if candidate.matchScore > 0 {
                        Text("Score \(Int(candidate.matchScore.rounded()))")
                    }
                    if let uploader = candidate.uploader, !uploader.isEmpty {
                        Text(uploader)
                            .lineLimit(1)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .broInsetSubCard(highlighted: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("subtitlePicker.candidate.\(candidate.providerFileId)")
    }

    // MARK: - Batch Season Match Section (Series)

    @ViewBuilder
    private var batchMatchSection: some View {
        BroCardContainer(
            title: "Select Episodes to Match",
            trailing: "\(batchSelectedTargetKeys.count) of \(actionableSeasonTargets.count)"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button("Select Missing") {
                        AppHaptics.selection()
                        selectMissingBatchTargets()
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.regular)
                    .accessibilityIdentifier("subtitlePicker.batch.selectMissingButton")

                    Button("Select All") {
                        AppHaptics.selection()
                        batchSelectedTargetKeys = Set(actionableSeasonTargets.map(\.targetKey))
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.regular)
                    .accessibilityIdentifier("subtitlePicker.batch.selectAllButton")

                    Spacer()
                }

                VStack(spacing: 8) {
                    ForEach(activeSeasonTargets) { target in
                        let actionable = SubtitlePickerUtils.isTargetActionable(target)
                        let isSelected = batchSelectedTargetKeys.contains(target.targetKey)
                        let badges = SubtitlePickerUtils.targetSubtitleBadges(target)

                        Button {
                            guard actionable else { return }
                            AppHaptics.selection()
                            if isSelected {
                                batchSelectedTargetKeys.remove(target.targetKey)
                            } else {
                                batchSelectedTargetKeys.insert(target.targetKey)
                            }
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                    .font(.title3)
                                    .foregroundStyle(actionable ? (isSelected ? BroColor.accent : Color.secondary) : Color.secondary.opacity(0.45))
                                    .frame(minWidth: 24, minHeight: 24)

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(SubtitlePickerUtils.formatTargetLabel(target))
                                            .font(.caption.weight(.bold).monospacedDigit())
                                            .foregroundStyle(BroColor.accent)
                                        BroStatusPill(target.sourceBadgeLabel, tint: sourceTint(for: target))
                                    }

                                    if let filename = target.videoFilename, !filename.isEmpty {
                                        Text(filename)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }

                                    if !actionable {
                                        Text(SubtitlePickerUtils.formatPathResolutionReason(target.pathResolutionReason))
                                            .font(.caption2)
                                            .foregroundStyle(BroColor.statusWarning)
                                    } else if !badges.isEmpty {
                                        FlowChipsLayout(spacing: 5) {
                                            ForEach(badges) { badge in
                                                BroStatusPill(badge.label, tint: badgeTint(badge.kind))
                                            }
                                        }
                                    }
                                }
                                Spacer(minLength: 4)
                            }
                            .padding(10)
                            .broInsetSubCard(highlighted: isSelected)
                            .opacity(actionable ? 1.0 : 0.65)
                        }
                        .buttonStyle(.plain)
                        .disabled(!actionable)
                        .accessibilityIdentifier("subtitlePicker.batchTarget.\(target.season ?? 0).\(target.episode ?? 0)")
                    }
                }

                languageChipsRow

                TextField("Optional release hint (e.g. WEB-DL FLUX)", text: $batchReleaseHint)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .broInsetSubCard()
                    .accessibilityIdentifier("subtitlePicker.batch.releaseHintField")

                Toggle("Match IMDb ID", isOn: $batchMatchImdb)
                    .font(.subheadline.weight(.medium))
                    .tint(BroColor.accent)

                Button {
                    Task { await runBatchMatch() }
                } label: {
                    HStack(spacing: 8) {
                        if isBatchMatching {
                            ProgressView()
                                .controlSize(.small)
                            Text("Matching Subtitles…")
                        } else {
                            Label(
                                "Match \(batchSelectedTargetKeys.count) Episode\(batchSelectedTargetKeys.count == 1 ? "" : "s")",
                                systemImage: "wand.and.stars"
                            )
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broOutline)
                .disabled(isBatchMatching || isDownloading || batchSelectedTargetKeys.isEmpty)
                .accessibilityIdentifier("subtitlePicker.batch.matchButton")
            }
        }

        if let batchError {
            BroInlineStatusBanner(message: batchError, style: .error)
        }

        if !batchRows.isEmpty {
            BroCardContainer(
                title: "Matched Subtitles",
                trailing: "\(batchSelectedSubtitleCount) selected"
            ) {
                VStack(spacing: 10) {
                    ForEach(batchRows) { row in
                        batchRowCard(row)
                    }
                }
            }
            .accessibilityIdentifier("subtitlePicker.batchResults")
        }
    }

    private func batchRowCard(_ row: BatchSubtitleRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(WatchFormatting.episodeCode(season: row.season, episode: row.episode))
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(BroColor.accent)
                if let filename = row.videoFilename, !filename.isEmpty {
                    Text(filename)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }

            if let error = row.error, !error.isEmpty {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(BroColor.statusWarning)
            }

            ForEach(activeBatchLanguages, id: \.self) { lang in
                let selected = row.selectedByLanguage[lang]
                let alternatives = SubtitlePickerUtils.alternativesForLanguage(row: row, language: lang)

                HStack(spacing: 8) {
                    BroStatusPill(SubtitlePickerUtils.formatLanguageCode(lang), tint: BroColor.accent)

                    if let selected {
                        Text(selected.release.isEmpty ? selected.fileName : selected.release)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                    } else {
                        Text("Skipped / No match")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    if !alternatives.isEmpty {
                        Menu {
                            Button("Skip (\(SubtitlePickerUtils.formatLanguageCode(lang)))") {
                                AppHaptics.selection()
                                batchRows = SubtitlePickerUtils.swapBatchSelection(
                                    rows: batchRows,
                                    rowKey: row.rowKey,
                                    language: lang,
                                    providerFileId: nil
                                )
                            }
                            ForEach(alternatives) { alt in
                                Button {
                                    AppHaptics.selection()
                                    batchRows = SubtitlePickerUtils.swapBatchSelection(
                                        rows: batchRows,
                                        rowKey: row.rowKey,
                                        language: lang,
                                        providerFileId: alt.providerFileId
                                    )
                                } label: {
                                    let name = alt.release.isEmpty ? alt.fileName : alt.release
                                    if selected?.providerFileId == alt.providerFileId {
                                        Label(name, systemImage: "checkmark")
                                    } else {
                                        Text(name)
                                    }
                                }
                            }
                        } label: {
                            Label("Swap", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(BroColor.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(minHeight: 32)
                                .broInsetSubCard()
                        }
                        .accessibilityIdentifier("subtitlePicker.batchSwap.\(row.season).\(row.episode).\(lang)")
                    }
                }
            }
        }
        .padding(10)
        .broInsetSubCard()
    }

    // MARK: - Shared Controls & Footer

    private var languageChipsRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Languages")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(availableLanguageChoices, id: \.self) { code in
                        BroFilterChip(
                            title: SubtitlePickerUtils.formatLanguageCode(code),
                            isSelected: selectedLanguages.contains(code)
                        ) {
                            AppHaptics.selection()
                            selectedLanguages = SubtitlePickerUtils.toggleLanguageSelection(
                                current: selectedLanguages,
                                code: code
                            )
                        }
                        .accessibilityIdentifier("subtitlePicker.lang.\(code)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var quotaBanner: some View {
        let style: BroInlineStatusBanner.Style = switch quotaGuard.severity {
        case .danger: .error
        case .warning: .warning
        case .ok: .success
        case .unknown: .info
        }
        return BroInlineStatusBanner(
            title: "Daily Quota Guard",
            message: quotaGuard.summaryText,
            style: style
        )
        .accessibilityIdentifier("subtitlePicker.quotaBanner")
    }

    private var bottomActionBar: some View {
        let isStaging = isSingleMode && selectedTarget?.source == .downloading
        let verb = isStaging ? "Stage" : "Download"
        let buttonTitle = pendingDownloadCount > 0
            ? "\(verb) \(pendingDownloadCount) Subtitle\(pendingDownloadCount == 1 ? "" : "s")"
            : "Select Subtitles to Download"

        return BroStickyFooterBar {
            Button {
                Task { await downloadSelected() }
            } label: {
                HStack(spacing: 8) {
                    if isDownloading {
                        ProgressView()
                            .controlSize(.small)
                        Text("Downloading…")
                    } else {
                        Label(buttonTitle, systemImage: "arrow.down.circle.fill")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bro)
            .controlSize(.large)
            .disabled(!canDownload)
            .accessibilityIdentifier("subtitlePicker.downloadButton")
        }
    }

    private func sourceTint(for target: SubtitleTargetDTO) -> Color {
        switch target.source {
        case .downloading:
            switch target.downloadStatus {
            case .queued: .secondary
            case .paused: BroColor.statusWarning
            default: BroColor.accent
            }
        case .jellyfin: BroColor.statusPositive
        case .local: BroColor.accent
        case .unknown: .secondary
        }
    }

    private func badgeTint(_ kind: SubtitleExistingBadge.Kind) -> Color {
        switch kind {
        case .existing: BroColor.statusPositive
        case .staged: BroColor.statusWarning
        case .failed: BroColor.statusNegative
        }
    }

    // MARK: - Async Operations

    private func initialize() async {
        if let initialTargetsResponse {
            applyTargetsResponse(initialTargetsResponse, autoSearchIfReady: true)
        } else {
            await refreshTargets(autoSearchIfReady: true)
        }
    }

    private func applyTargetsResponse(_ response: SubtitleTargetsResponse, autoSearchIfReady: Bool) {
        targetsResponse = response
        onTargetsUpdated?(response)
        selectedLanguages = SubtitlePickerUtils.resolveInitialSubtitleLanguages(response.preferredLanguages)

        if mediaType == .series {
            let groups = SubtitlePickerUtils.groupTargetsBySeason(response.targets)
            if let first = groups.first, !groups.contains(where: { $0.season == activeSeason }) {
                activeSeason = first.season
            }
        }

        if let currentKey = selectedTargetKey,
           activeSeasonTargets.contains(where: { $0.targetKey == currentKey }) {
            // keep current target
        } else {
            selectedTargetKey = activeSeasonTargets.first(where: SubtitlePickerUtils.isTargetActionable)?.targetKey
                ?? activeSeasonTargets.first?.targetKey
        }

        selectMissingBatchTargets()

        if autoSearchIfReady && response.hasConfiguredProvider && !hasSearchedOnce && isSingleMode {
            Task { await runSingleSearch() }
        }
    }

    private func refreshTargets(autoSearchIfReady: Bool) async {
        guard let token = session.activeToken else { return }
        isLoadingTargets = true
        targetsError = nil
        defer { isLoadingTargets = false }

        do {
            let response = try await session.apiClient.fetchSubtitleTargets(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                mediaType: mediaType,
                imdbId: imdbId
            )
            applyTargetsResponse(response, autoSearchIfReady: autoSearchIfReady)
        } catch {
            targetsError = error.localizedDescription
        }
    }

    private func switchSeason(to season: Int) {
        guard activeSeason != season else { return }
        activeSeason = season
        selectedTargetKey = activeSeasonTargets.first(where: SubtitlePickerUtils.isTargetActionable)?.targetKey
            ?? activeSeasonTargets.first?.targetKey
        searchResults = []
        selectedCandidates = []
        hasSearchedOnce = false
        batchRows = []
        batchError = nil
        selectMissingBatchTargets()
        if isSingleMode && hasConfiguredProvider {
            Task { await runSingleSearch() }
        }
    }

    private func selectTarget(_ target: SubtitleTargetDTO) {
        selectedTargetKey = target.targetKey
        searchResults = []
        selectedCandidates = []
        hasSearchedOnce = false
        searchError = nil
        if hasConfiguredProvider {
            Task { await runSingleSearch() }
        }
    }

    private func selectMissingBatchTargets() {
        let missing = actionableSeasonTargets.filter {
            !SubtitlePickerUtils.targetHasAnyLanguage($0, languages: selectedLanguages)
        }
        if !missing.isEmpty {
            batchSelectedTargetKeys = Set(missing.map(\.targetKey))
        } else {
            batchSelectedTargetKeys = Set(actionableSeasonTargets.map(\.targetKey))
        }
    }

    private func runSingleSearch() async {
        guard let token = session.activeToken, !isSearching else { return }
        searchError = nil

        if let validationError = SubtitlePickerUtils.validateSearchInput(
            matchImdb: matchImdb,
            imdbId: imdbId,
            query: searchQuery,
            languages: selectedLanguages
        ) {
            searchError = validationError
            return
        }

        let target = selectedTarget
        let payload = SubtitlePickerUtils.buildSearchPayload(
            mediaType: mediaType,
            imdbId: imdbId,
            season: mediaType == .series ? target?.season : nil,
            episode: mediaType == .series ? target?.episode : nil,
            query: searchQuery,
            matchImdb: matchImdb,
            languages: selectedLanguages,
            videoFilename: target?.videoFilename
        )

        isSearching = true
        defer { isSearching = false }

        do {
            let response = try await session.apiClient.searchSubtitles(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: payload
            )
            searchResults = response.results
            hasSearchedOnce = true
            selectedCandidates = []
        } catch {
            searchError = error.localizedDescription
            hasSearchedOnce = true
        }
    }

    private func runBatchMatch() async {
        guard let token = session.activeToken, !isBatchMatching else { return }
        batchError = nil

        let chosenTargets = actionableSeasonTargets.filter { batchSelectedTargetKeys.contains($0.targetKey) }
        if let validationError = SubtitlePickerUtils.validateBatchMatchInput(
            imdbId: imdbId,
            languages: selectedLanguages,
            matchImdb: batchMatchImdb,
            releaseHint: batchReleaseHint,
            episodesCount: chosenTargets.count
        ) {
            batchError = validationError
            return
        }

        let descriptors = chosenTargets.compactMap { target -> BatchSubtitleEpisodeDescriptor? in
            guard let ep = target.episode else { return nil }
            return BatchSubtitleEpisodeDescriptor(
                season: target.season ?? activeSeason,
                episode: ep,
                episodeTitle: SubtitlePickerUtils.formatTargetLabel(target),
                targetKey: target.targetKey,
                downloadId: target.source == .downloading ? target.downloadId : nil,
                videoPath: target.source == .downloading ? nil : target.videoPath,
                videoFilename: target.videoFilename
            )
        }

        let payload = SubtitlePickerUtils.buildBatchMatchPayload(
            imdbId: imdbId,
            season: activeSeason,
            languages: selectedLanguages,
            releaseHint: batchReleaseHint,
            matchImdb: batchMatchImdb,
            episodes: descriptors
        )

        isBatchMatching = true
        defer { isBatchMatching = false }

        do {
            let response = try await session.apiClient.batchMatchSubtitles(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: payload
            )
            batchMatchedLanguages = response.languages
            batchRows = SubtitlePickerUtils.createBatchSubtitleRows(descriptors: descriptors, response: response)
            quotaInfo = response.quota
            AppHaptics.success()
        } catch {
            AppHaptics.error()
            batchError = error.localizedDescription
        }
    }

    private func downloadSelected() async {
        guard let token = session.activeToken, canDownload else { return }
        downloadError = nil
        feedbackMessage = nil
        warningMessage = nil

        let items: [DownloadSubtitleItemPayload]
        if isSingleMode {
            guard let target = selectedTarget else { return }
            items = SubtitlePickerUtils.buildStandaloneDownloadItems(target: target, candidates: selectedCandidates)
        } else {
            items = SubtitlePickerUtils.buildBatchDownloadItems(rows: batchRows, languages: activeBatchLanguages)
        }

        guard !items.isEmpty else {
            downloadError = "No valid subtitle items selected."
            return
        }

        isDownloading = true
        defer { isDownloading = false }

        do {
            var savedCount = 0
            var stagedCount = 0
            var failedCount = 0
            var collectedWarnings: [SubtitleWarningDTO] = []

            if items.count == 1, let singleItem = items.first {
                let response = try await session.apiClient.downloadSubtitleSingle(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    payload: singleItem
                )
                quotaInfo = response.quota
                switch response.result.status {
                case .saved: savedCount += 1
                case .staged: stagedCount += 1
                case .failed, .unknown:
                    failedCount += 1
                    collectedWarnings.append(
                        SubtitleWarningDTO(
                            downloadId: response.result.downloadId,
                            provider: response.result.provider,
                            providerFileId: response.result.providerFileId,
                            language: response.result.language,
                            code: response.result.code ?? "SUBTITLE_FAILED",
                            message: response.result.error ?? "Subtitle download failed."
                        )
                    )
                }
            } else {
                let chunks = SubtitlePickerUtils.chunkDownloadItems(items)
                for chunk in chunks {
                    let response = try await session.apiClient.downloadSubtitlesBatch(
                        baseURL: server.baseURL,
                        token: token,
                        serverID: server.id,
                        items: chunk
                    )
                    quotaInfo = response.quota
                    collectedWarnings.append(contentsOf: response.warnings)
                    for itemResult in response.results {
                        switch itemResult.status {
                        case .saved: savedCount += 1
                        case .staged: stagedCount += 1
                        case .failed, .unknown: failedCount += 1
                        }
                    }
                }
            }

            if savedCount + stagedCount > 0 {
                var parts: [String] = []
                if savedCount > 0 {
                    parts.append("Saved \(savedCount) subtitle\(savedCount == 1 ? "" : "s") beside video")
                }
                if stagedCount > 0 {
                    parts.append("Staged \(stagedCount) subtitle\(stagedCount == 1 ? "" : "s") for active download")
                }
                let summary = parts.joined(separator: " · ") + "."
                feedbackMessage = summary
                onCompleted?(summary)
                selectedCandidates = []
                AppHaptics.success()
            } else if failedCount > 0 {
                AppHaptics.warning()
            }

            if let warnSummary = SubtitlePickerUtils.formatWarningsSummary(collectedWarnings) {
                warningMessage = warnSummary
            }

            await refreshTargets(autoSearchIfReady: false)
        } catch {
            AppHaptics.error()
            downloadError = error.localizedDescription
        }
    }
}
