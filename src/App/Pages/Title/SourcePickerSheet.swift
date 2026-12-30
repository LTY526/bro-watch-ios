import SwiftUI

struct SourcePickerContext: Identifiable, Equatable, Sendable {
    let mediaType: CatalogMediaType
    let imdbId: String
    let title: String
    let year: String?
    let posterUrl: String?
    let episodes: [BatchEpisodeSelection]
    let requestId: Int?
    let expectedVersion: Int?

    var id: String {
        let epKey = episodes.map { "\($0.season):\($0.episode):\($0.requestItemId ?? -1)" }.joined(separator: ",")
        return "\(mediaType.rawValue):\(imdbId):\(requestId ?? 0):\(epKey)"
    }
}

struct ExternalFulfillmentSummary: Sendable {
    let fulfillResponse: FulfillRequestResponse?
    let directDownloads: [DownloadDTO]
    let installedSubtitlesCount: Int
    let failedSubtitlesCount: Int
    let subtitleWarnings: [SubtitleWarningDTO]

    var totalQueuedDownloadsCount: Int {
        (fulfillResponse?.queuedDownloads.count ?? 0) + directDownloads.count
    }

    var summaryMessage: String {
        var parts: [String] = []
        let queued = totalQueuedDownloadsCount
        if queued > 0 {
            parts.append("Queued \(queued) download\(queued == 1 ? "" : "s")")
        }
        if installedSubtitlesCount > 0 {
            parts.append("Installed \(installedSubtitlesCount) subtitle\(installedSubtitlesCount == 1 ? "" : "s")")
        }
        if !parts.isEmpty {
            if failedSubtitlesCount > 0 {
                return "\(parts.joined(separator: " · ")) (\(failedSubtitlesCount) subtitle\(failedSubtitlesCount == 1 ? "" : "s") failed)."
            }
            return "\(parts.joined(separator: " · "))."
        }
        if failedSubtitlesCount > 0 {
            return "Standalone subtitle install finished with \(failedSubtitlesCount) failure\(failedSubtitlesCount == 1 ? "" : "s")."
        }
        return "Fulfillment completed."
    }
}

enum SourcePickerCompletionResult: Sendable {
    case directSingle(DownloadDTO, subtitleWarnings: [SubtitleWarningDTO])
    case directBatch([DownloadDTO], subtitleWarnings: [SubtitleWarningDTO])
    case fulfilledRequest(FulfillRequestResponse)
    case externalFulfillment(ExternalFulfillmentSummary)
}

struct SourcePickerSheet: View {
    private enum Step {
        case anchor
        case review
    }

    private enum LastSubmitMode {
        case single
        case batch
        case external
    }

    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore
    @Environment(\.dismiss) private var dismiss

    let server: ServerProfile
    let userID: Int?
    let context: SourcePickerContext
    let downloadsStore: DownloadsStore?
    let onCompleted: (SourcePickerCompletionResult) -> Void
    let onVersionConflict: ((String) -> Void)?

    @State private var providers: [FulfillmentProviderDTO] = []
    @State private var isLoadingProviders: Bool = false
    @State private var providersError: String?
    @State private var selectedProviderID: String?
    @State private var hasLoadedAnchorStreams: Bool = false
    @State private var externalCandidates: [ExternalSourceCandidate] = []
    @State private var lastExternalPlan: ExternalMapperSubmissionPlan?

    @State private var step: Step = .anchor
    @State private var settings: DownloadDefaultsSettings?
    @State private var detectedRoots: [MediaRootInfo] = []

    @State private var activeSeason: Int = 1
    @State private var anchorEpisodeBySeason: [Int: Int] = [:]
    @State private var batchRowsBySeason: [Int: [BatchReviewRow]] = [:]

    @State private var allStreams: [ParsedStreamDTO] = []
    @State private var isLoadingStreams: Bool = false
    @State private var streamsError: String?
    @State private var streamsReqSeq: Int = 0

    @State private var prefsCoordinator: SourcePickerPreferencesCoordinator
    @State private var prefsSaveSeq: Int = 0
    @State private var prefsSaveTask: Task<Void, Never>?

    @State private var cachedOnly: Bool
    @State private var playableOnly: Bool = false
    @State private var resFilter: String
    @State private var searchQuery: String = ""
    @State private var sortOrder: StreamSortOrder
    @State private var streamVisibleLimit: Int = SourcePickerUtils.streamBatchSize
    @State private var selectedStreamID: String?
    @State private var expandedRawStreamID: String?
    @State private var allowUncached: Bool = false
    @State private var fallbackReason: String = ""

    @State private var destinationDir: String = ""
    @State private var rememberedDestinationDir: String?
    @State private var useJellyfinNaming: Bool = true
    @State private var smartNaming: Bool = true
    @State private var collisionPolicy: CollisionPolicy = .error
    @State private var pathPreview: PreviewPathResponse?
    @State private var isLoadingPreview: Bool = false
    @State private var previewSeq: Int = 0
    @State private var showingFolderBrowser: Bool = false

    @State private var isMatchingBatch: Bool = false
    @State private var isSubmitting: Bool = false
    @State private var submitError: String?
    @State private var collisionAlertMessage: String?
    @State private var lastSubmitMode: LastSubmitMode = .single
    @State private var triggerJellyfinRefresh: Bool = false
    @State private var fulfillIdempotencyTracker = FulfillDownloadIdempotencyTracker()
    @FocusState private var isSearchFocused: Bool

    // Optional Subtitle Attachment State (Step 1 single & Step 2 batch)
    @State private var isSubtitleSectionExpanded: Bool = false
    @State private var subtitleLanguages: [String] = SettingsPayloadBuilder.defaultSubtitlePreferredLanguages
    @State private var subtitleSearchQuery: String = ""
    @State private var subtitleMatchImdb: Bool = true
    @State private var singleSubtitleResults: [SubtitleCandidateDTO] = []
    @State private var selectedSingleSubtitles: [SubtitleCandidateDTO] = []
    @State private var hasSearchedSingleSubtitles: Bool = false
    @State private var isSearchingSingleSubtitles: Bool = false
    @State private var singleSubtitleError: String?

    @State private var batchSubtitleReleaseHint: String = ""
    @State private var batchSubtitleMatchImdb: Bool = true
    @State private var batchSubtitleRows: [BatchSubtitleRow] = []
    @State private var batchSubtitleMatchedLanguages: [String] = []
    @State private var isBatchMatchingSubtitles: Bool = false
    @State private var batchSubtitleError: String?
    @State private var subtitleQuotaInfo: SubtitleQuotaInfo?

    init(
        server: ServerProfile,
        userID: Int? = nil,
        context: SourcePickerContext,
        downloadsStore: DownloadsStore? = nil,
        onCompleted: @escaping (SourcePickerCompletionResult) -> Void,
        onVersionConflict: ((String) -> Void)? = nil
    ) {
        self.server = server
        self.userID = userID
        self.context = context
        self.downloadsStore = downloadsStore
        self.onCompleted = onCompleted
        self.onVersionConflict = onVersionConflict

        let seeded = SourcePickerPreferencesCoordinator(serverID: server.id, userID: userID)
        _prefsCoordinator = State(initialValue: seeded)
        _cachedOnly = State(initialValue: seeded.values.cachedOnly)
        _resFilter = State(initialValue: seeded.values.resolution)
        _sortOrder = State(initialValue: seeded.values.sortOrder)
    }

    private var resolvedUserID: Int? {
        if let userID { return userID }
        if case .authenticated(let user, _) = session.route {
            return user.id
        }
        return nil
    }

    // MARK: - Derived State

    private var availableProviders: [FulfillmentProviderDTO] {
        ExternalFulfillmentUtils.availableSourceProviders(from: providers)
    }

    private var selectedProvider: FulfillmentProviderDTO? {
        if let id = selectedProviderID,
           let match = availableProviders.first(where: { $0.id == id }) {
            return match
        }
        return availableProviders.first
    }

    private var isStreamSearchSelected: Bool {
        selectedProvider?.uiKind == .streamSearch
    }

    private var seasonGroups: [(season: Int, episodes: [BatchEpisodeSelection])] {
        guard context.mediaType == .series, !context.episodes.isEmpty else { return [] }
        return SourcePickerUtils.groupSelectionsBySeason(context.episodes)
    }

    private var isMultiEpisode: Bool {
        context.mediaType == .series && context.episodes.count > 1
    }

    private var currentSeasonEpisodes: [BatchEpisodeSelection] {
        seasonGroups.first(where: { $0.season == activeSeason })?.episodes ?? []
    }

    private var currentAnchorEpisode: Int? {
        guard context.mediaType == .series else { return nil }
        if context.episodes.count == 1 {
            return context.episodes[0].episode
        }
        return anchorEpisodeBySeason[activeSeason] ?? currentSeasonEpisodes.first?.episode
    }

    private var filteredStreams: [ParsedStreamDTO] {
        SourcePickerUtils.filterAndSortStreams(
            allStreams,
            criteria: StreamFilterCriteria(
                resolution: resFilter,
                cachedOnly: cachedOnly,
                playableOnly: playableOnly,
                query: searchQuery,
                sort: sortOrder
            )
        )
    }

    private var playableStreamCount: Int {
        SourcePickerUtils.playableStreamCount(allStreams)
    }

    private var visibleStreams: [ParsedStreamDTO] {
        Array(filteredStreams.prefix(streamVisibleLimit))
    }

    private var remainingStreamsCount: Int {
        max(0, filteredStreams.count - visibleStreams.count)
    }

    private var selectedStream: ParsedStreamDTO? {
        guard let selectedStreamID else { return nil }
        return allStreams.first(where: { $0.id == selectedStreamID })
    }

    private var anchorRequiresUncachedGate: Bool {
        SourcePickerUtils.requiresUncachedConfirmation(selectedStream)
    }

    private var rootPresets: [DownloadLibraryRootPreset] {
        let configured = settings?.libraryRoots ?? []
        if !configured.isEmpty { return configured }
        return detectedRoots.enumerated().map { idx, root in
            let label = root.path.split(separator: "/").last.map(String.init) ?? root.path
            return DownloadLibraryRootPreset(
                id: "root-\(idx)",
                label: label,
                containerPath: root.path,
                jellyfinPath: nil
            )
        }
    }

    private var allBatchRows: [BatchReviewRow] {
        var rows: [BatchReviewRow] = []
        for group in seasonGroups {
            if let existing = batchRowsBySeason[group.season], !existing.isEmpty {
                rows.append(contentsOf: existing)
            } else {
                for ep in group.episodes {
                    let trimmedTitle = ep.episodeTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    rows.append(
                        BatchReviewRow(
                            season: ep.season,
                            episode: ep.episode,
                            episodeTitle: trimmedTitle.isEmpty ? "Episode \(ep.episode)" : trimmedTitle,
                            requestItemId: ep.requestItemId,
                            confidence: .none,
                            selectedStream: nil,
                            alternatives: [],
                            action: .pending,
                            note: "",
                            reason: "",
                            loadingStreams: false,
                            error: nil
                        )
                    )
                }
            }
        }
        return rows
    }

    private var batchDownloadCount: Int {
        allBatchRows.filter { $0.action == .download && $0.selectedStream?.url != nil }.count
    }

    private var batchExternalCount: Int {
        allBatchRows.filter { $0.action == .external }.count
    }

    private var batchDeclineCount: Int {
        allBatchRows.filter { $0.action == .decline }.count
    }

    private var batchHasUncachedDownload: Bool {
        allBatchRows.contains { $0.action == .download && SourcePickerUtils.requiresUncachedConfirmation($0.selectedStream) }
    }

    private var canProceedAnchor: Bool {
        guard let stream = selectedStream, stream.playable, stream.url != nil else { return false }
        if anchorRequiresUncachedGate && !allowUncached { return false }
        return true
    }

    private var canSubmitSingle: Bool {
        guard canProceedAnchor else { return false }
        guard !destinationDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if pathPreview?.collision == true && collisionPolicy == .error { return false }
        return true
    }

    private var canSubmitBatch: Bool {
        let rows = allBatchRows
        guard !rows.isEmpty else { return false }
        if batchHasUncachedDownload && !allowUncached { return false }
        if batchDownloadCount > 0 && destinationDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        if context.requestId == nil && batchDownloadCount == 0 { return false }
        for row in rows {
            if row.action == .download && row.selectedStream?.url == nil { return false }
            if row.action == .decline && row.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return false
            }
        }
        return true
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: BroLayoutMetrics.sectionSpacing) {
                    headerBanner

                    if isLoadingProviders && providers.isEmpty {
                        BroCardContainer(title: "Fulfillment Sources") {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .tint(BroColor.accent)
                                Text("Loading available providers…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                        }
                    } else if let providersError, availableProviders.isEmpty {
                        VStack(alignment: .leading, spacing: BroLayoutMetrics.sectionSpacing) {
                            BroCardContainer(title: "Could Not Load Providers") {
                                VStack(alignment: .leading, spacing: 10) {
                                    BroInlineStatusBanner(message: providersError, style: .error)
                                    Button {
                                        AppHaptics.selection()
                                        Task { await reloadProvidersOnly() }
                                    } label: {
                                        Label("Retry", systemImage: "arrow.clockwise")
                                    }
                                    .buttonStyle(.broOutline)
                                    .controlSize(.regular)
                                }
                            }

                            if context.requestId != nil {
                                BroCardContainer(title: "Request Fallback Actions") {
                                    requestFallbackActionsBlock
                                }
                            }

                            if let submitError {
                                errorBanner(submitError)
                            }
                        }
                    } else if availableProviders.isEmpty {
                        noProvidersAvailableCard

                        if let submitError {
                            errorBanner(submitError)
                        }
                    } else if let activeProvider = selectedProvider {
                        sourceSwitcherCard

                        switch activeProvider.uiKind {
                        case .streamSearch:
                            if isMultiEpisode && seasonGroups.count > 1 {
                                seasonSwitcherBar
                            }

                            if step == .anchor {
                                anchorStepContent
                            } else {
                                batchReviewStepContent
                            }

                            destinationSummaryCard

                            // In-picker OpenSubtitles attachment stays scoped to `.streamSearch` providers (V15).
                            if step == .anchor && !isMultiEpisode {
                                singleSubtitleAttachmentCard
                            } else if step == .review {
                                batchSubtitleAttachmentCard
                            }

                            if let submitError {
                                errorBanner(submitError)
                            }

                        case .remoteBrowser:
                            if !externalCandidates.isEmpty {
                                ExternalEpisodeMapperView(
                                    server: server,
                                    context: context,
                                    candidates: externalCandidates,
                                    rootPresets: rootPresets,
                                    preferredSubtitleLanguages: settings?.subtitlePreferredLanguages ?? SettingsPayloadBuilder.defaultSubtitlePreferredLanguages,
                                    destinationDir: $destinationDir,
                                    rememberedDestinationDir: rememberedDestinationDir,
                                    useJellyfinNaming: $useJellyfinNaming,
                                    smartNaming: $smartNaming,
                                    collisionPolicy: $collisionPolicy,
                                    isSubmitting: isSubmitting,
                                    submitError: submitError,
                                    onBack: {
                                        externalCandidates = []
                                        lastExternalPlan = nil
                                        submitError = nil
                                    },
                                    onSubmit: { plan in
                                        Task { await submitExternalPlan(plan) }
                                    }
                                )
                            } else {
                                OpenListBrowserView(
                                    server: server,
                                    provider: activeProvider,
                                    onProceedToMapper: { candidates in
                                        externalCandidates = candidates
                                        submitError = nil
                                    }
                                )
                                .id(activeProvider.id)
                            }

                        case .urlPaste:
                            if !externalCandidates.isEmpty {
                                ExternalEpisodeMapperView(
                                    server: server,
                                    context: context,
                                    candidates: externalCandidates,
                                    rootPresets: rootPresets,
                                    preferredSubtitleLanguages: settings?.subtitlePreferredLanguages ?? SettingsPayloadBuilder.defaultSubtitlePreferredLanguages,
                                    destinationDir: $destinationDir,
                                    rememberedDestinationDir: rememberedDestinationDir,
                                    useJellyfinNaming: $useJellyfinNaming,
                                    smartNaming: $smartNaming,
                                    collisionPolicy: $collisionPolicy,
                                    isSubmitting: isSubmitting,
                                    submitError: submitError,
                                    onBack: {
                                        externalCandidates = []
                                        lastExternalPlan = nil
                                        submitError = nil
                                    },
                                    onSubmit: { plan in
                                        Task { await submitExternalPlan(plan) }
                                    }
                                )
                            } else {
                                DirectURLInputView(
                                    server: server,
                                    provider: activeProvider,
                                    onProceedToMapper: { candidates in
                                        externalCandidates = candidates
                                        submitError = nil
                                    }
                                )
                                .id(activeProvider.id)
                            }

                        case .unknown(let rawKind):
                            BroCardContainer(title: activeProvider.displayName) {
                                BroInlineStatusBanner(
                                    title: "Unsupported Provider Type",
                                    message: "This version of Bro Watch does not support the \"\(rawKind)\" fulfillment UI yet. Update the iOS app or pick another provider.",
                                    style: .info
                                )
                            }
                            .accessibilityIdentifier("sourcePicker.unsupportedProviderCard")
                        }
                    }
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.top, BroLayoutMetrics.sectionSpacing)
                .padding(.bottom, BroLayoutMetrics.sectionSpacing + 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(BroColor.paper.ignoresSafeArea())
            .navigationTitle(navigationBarTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isSubmitting || isMatchingBatch)
                }

                if isStreamSearchSelected {
                    if step == .review {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                AppHaptics.selection()
                                step = .anchor
                            } label: {
                                Label("Anchor", systemImage: "chevron.left")
                            }
                            .disabled(isSubmitting)
                        }
                    } else if isMultiEpisode && !batchRowsBySeason.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Review Table") {
                                AppHaptics.selection()
                                step = .review
                            }
                            .disabled(isSubmitting)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isStreamSearchSelected {
                    bottomActionBar
                }
            }
            .sheet(isPresented: $showingFolderBrowser) {
                FolderBrowserSheet(
                    server: server,
                    mediaType: context.mediaType,
                    imdbId: context.imdbId,
                    title: context.title,
                    year: context.year,
                    season: context.mediaType == .series ? activeSeason : nil,
                    episode: context.mediaType == .series ? currentAnchorEpisode : nil,
                    episodeTitle: currentAnchorSelection?.episodeTitle,
                    originalFilename: selectedStream?.filename,
                    presetRoots: rootPresets,
                    initialConfig: FolderDestinationConfig(
                        destinationDir: destinationDir,
                        useJellyfinNaming: useJellyfinNaming,
                        smartNaming: smartNaming,
                        collisionPolicy: collisionPolicy
                    )
                ) { updatedConfig, updatedPreview in
                    destinationDir = updatedConfig.destinationDir
                    useJellyfinNaming = updatedConfig.useJellyfinNaming
                    smartNaming = updatedConfig.smartNaming
                    collisionPolicy = updatedConfig.collisionPolicy
                    submitError = nil
                    if let updatedPreview {
                        pathPreview = updatedPreview
                    } else {
                        Task { await refreshPathPreview() }
                    }
                }
            }
            .confirmationDialog(
                "Destination File Already Exists",
                isPresented: Binding(
                    get: { collisionAlertMessage != nil },
                    set: { if !$0 { collisionAlertMessage = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Keep Both (Suffix)") {
                    resolveCollision(policy: .suffix)
                }
                Button("Overwrite Existing", role: .destructive) {
                    resolveCollision(policy: .overwrite)
                }
                Button("Pick Another Folder") {
                    collisionAlertMessage = nil
                    showingFolderBrowser = true
                }
                Button("Cancel", role: .cancel) {
                    collisionAlertMessage = nil
                }
            } message: {
                Text(collisionAlertMessage ?? "Choose how to resolve the destination file collision.")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sourcePicker.root")
            .task(id: context.id) {
                await initializeForContext()
            }
        }
        .tint(BroColor.accent)
        .interactiveDismissDisabled(isSubmitting || isMatchingBatch)
    }

    private var navigationBarTitle: String {
        guard let provider = selectedProvider else { return "Source Picker" }
        switch provider.uiKind {
        case .streamSearch:
            return step == .review ? "Batch Season Review" : "Source Picker"
        case .remoteBrowser, .urlPaste:
            return externalCandidates.isEmpty ? provider.displayName : "Episode Mapper"
        case .unknown:
            return provider.displayName
        }
    }

    private var sourceSwitcherCard: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableProviders) { provider in
                    BroFilterChip(
                        title: provider.shortLabel,
                        systemImage: provider.sfSymbolName,
                        isSelected: selectedProvider?.id == provider.id
                    ) {
                        guard selectedProvider?.id != provider.id else { return }
                        AppHaptics.selection()
                        selectedProviderID = provider.id
                        externalCandidates = []
                        lastExternalPlan = nil
                        submitError = nil
                        if provider.uiKind == .streamSearch && !hasLoadedAnchorStreams && !isLoadingStreams {
                            Task { await loadAnchorStreams() }
                        }
                    }
                    .disabled(isSubmitting || isMatchingBatch)
                    .accessibilityIdentifier("sourcePicker.providerChip.\(provider.id)")
                }
            }
            .padding(.vertical, 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sourcePicker.providerBar")
    }

    private var noProvidersAvailableCard: some View {
        BroCardContainer(title: "No Fulfillment Providers Available") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "square.stack.3d.up.slash")
                        .font(.title3)
                        .foregroundStyle(BroColor.statusWarning)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No enabled and configured providers")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Enable and configure at least one fulfillment source under Admin → Server Settings → Fulfillment Providers (such as AIOStreams, OpenList, or Direct URLs).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .broInsetSubCard()

                if context.requestId != nil {
                    requestFallbackActionsBlock
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sourcePicker.noProvidersCard")
    }

    private var currentAnchorSelection: BatchEpisodeSelection? {
        guard context.mediaType == .series else { return nil }
        if let anchorEp = currentAnchorEpisode {
            return currentSeasonEpisodes.first(where: { $0.episode == anchorEp }) ?? context.episodes.first
        }
        return context.episodes.first
    }

    // MARK: - Header & Season Switcher

    private var headerBanner: some View {
        BroCardContainer(
            title: context.requestId != nil ? "Request Fulfillment" : "Direct Download",
            trailing: context.mediaType.displayName
        ) {
            HStack(spacing: 12) {
                ArtworkImageView(
                    urlString: context.posterUrl,
                    mediaType: context.mediaType,
                    cornerRadius: BroRadius.subTile
                )
                .frame(width: 44, height: 66)

                VStack(alignment: .leading, spacing: 3) {
                    Text(context.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        if let year = context.year, !year.isEmpty {
                            Text(year)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let requestId = context.requestId {
                            Text("Fulfilling Request #\(requestId)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(BroColor.accent)
                        } else if isMultiEpisode {
                            Text("Batch · \(context.episodes.count) episodes")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(BroColor.accent)
                        } else if context.mediaType == .series, let ep = currentAnchorEpisode {
                            Text(WatchFormatting.episodeCode(season: activeSeason, episode: ep))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(BroColor.accent)
                        }
                    }
                }
                Spacer()
            }
        }
    }

    private var seasonSwitcherBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(seasonGroups, id: \.season) { group in
                    let isSelected = activeSeason == group.season
                    let matchedCount = (batchRowsBySeason[group.season] ?? [])
                        .filter { $0.action == .download && $0.selectedStream != nil }
                        .count
                    BroFilterChip(
                        title: "\(group.season == 0 ? "Season 00" : "Season \(group.season)") (\(matchedCount)/\(group.episodes.count))",
                        isSelected: isSelected
                    ) {
                        AppHaptics.selection()
                        switchSeason(to: group.season)
                    }
                }
            }
        }
    }

    // MARK: - Anchor Step

    @ViewBuilder
    private var anchorStepContent: some View {
        if isMultiEpisode && currentSeasonEpisodes.count > 1 {
            let currentEpNumber = currentAnchorEpisode ?? currentSeasonEpisodes.first?.episode ?? 1
            let selectedAnchor = currentSeasonEpisodes.first(where: { $0.episode == currentEpNumber })
            let anchorLabel = selectedAnchor.map {
                "\(WatchFormatting.episodeCode(season: $0.season, episode: $0.episode))\($0.episodeTitle.map { " — \($0)" } ?? "")"
            } ?? "Episode \(currentEpNumber)"

            BroCardContainer(title: "Anchor Episode") {
                HStack(spacing: 10) {
                    Text("Pick stream for anchor")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Menu {
                        ForEach(currentSeasonEpisodes) { ep in
                            let label = "\(WatchFormatting.episodeCode(season: ep.season, episode: ep.episode))\(ep.episodeTitle.map { " — \($0)" } ?? "")"
                            Button {
                                AppHaptics.selection()
                                anchorEpisodeBySeason[activeSeason] = ep.episode
                                streamVisibleLimit = SourcePickerUtils.streamBatchSize
                                selectedStreamID = nil
                                allowUncached = false
                                hasLoadedAnchorStreams = false
                                Task {
                                    await loadAnchorStreams()
                                    await refreshPathPreview()
                                }
                            } label: {
                                if ep.episode == currentEpNumber {
                                    Label(label, systemImage: "checkmark")
                                } else {
                                    Text(label)
                                }
                            }
                        }
                    } label: {
                        styledMenuPillLabel(title: anchorLabel)
                    }
                }
            }
        }

        filterControlsCard

        if let streamsError {
            errorBanner(streamsError)
        }

        if isLoadingStreams {
            BroCardContainer(title: "Loading Streams") {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(BroColor.accent)
                    Text("Querying \(selectedProvider?.displayName ?? "AIOStreams") for available HTTP streams…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
            }
        } else if playableStreamCount == 0 {
            zeroPlayableStreamsCard

            if !allStreams.isEmpty {
                BroCardContainer(
                    title: "Unsupported / Addon Rows",
                    trailing: "\(allStreams.count)"
                ) {
                    LazyVStack(spacing: 8) {
                        ForEach(allStreams) { stream in
                            streamRow(stream)
                        }
                    }
                }
            }
        } else if filteredStreams.isEmpty {
            BroCardContainer(title: "No Matching Streams") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "No streams match your active filters. Try disabling Cached only or clearing the search query."
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    Button("Reset Filters") {
                        AppHaptics.selection()
                        playableOnly = false
                        searchQuery = ""
                        streamVisibleLimit = SourcePickerUtils.streamBatchSize
                        handleUserPreferenceEdit(resolution: "all", cachedOnly: false)
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.regular)
                }
            }
        } else {
            BroCardContainer(
                title: "Available Streams",
                trailing: "\(filteredStreams.count) of \(allStreams.count)"
            ) {
                LazyVStack(spacing: 8) {
                    ForEach(visibleStreams) { stream in
                        streamRow(stream)
                    }

                    if remainingStreamsCount > 0 {
                        VStack(spacing: 4) {
                            Button {
                                AppHaptics.selection()
                                streamVisibleLimit = min(
                                    filteredStreams.count,
                                    streamVisibleLimit + SourcePickerUtils.streamBatchSize
                                )
                            } label: {
                                Text("Show more streams (\(remainingStreamsCount) remaining)")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.broOutline)
                            .controlSize(.regular)
                            .accessibilityIdentifier("sourcePicker.showMoreStreamsButton")

                            Text("Showing \(visibleStreams.count) of \(filteredStreams.count) streams")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .padding(.top, 4)
                    }
                }
            }
        }

        if anchorRequiresUncachedGate {
            uncachedConfirmationCard
        }
    }

    private var filterControlsCard: some View {
        BroCardContainer(title: "Filter & Sort") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)

                    TextField("Search release, group, codec, language…", text: $searchQuery)
                        .font(.subheadline)
                        .focused($isSearchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .accessibilityIdentifier("sourcePicker.searchField")
                        .onChange(of: searchQuery) { _, _ in
                            streamVisibleLimit = SourcePickerUtils.streamBatchSize
                        }

                    if !searchQuery.isEmpty {
                        Button {
                            AppHaptics.selection()
                            searchQuery = ""
                            streamVisibleLimit = SourcePickerUtils.streamBatchSize
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 32, minHeight: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .broInsetSubCard(highlighted: isSearchFocused)

                VStack(spacing: 0) {
                    Toggle("Cached only", isOn: Binding(
                        get: { cachedOnly },
                        set: { next in
                            AppHaptics.selection()
                            streamVisibleLimit = SourcePickerUtils.streamBatchSize
                            handleUserPreferenceEdit(cachedOnly: next)
                        }
                    ))
                        .font(.subheadline.weight(.medium))
                        .tint(BroColor.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .accessibilityIdentifier("sourcePicker.cachedOnlyToggle")

                    Divider()
                        .padding(.horizontal, 12)

                    Toggle("Playable only", isOn: $playableOnly)
                        .font(.subheadline.weight(.medium))
                        .tint(BroColor.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .accessibilityIdentifier("sourcePicker.playableOnlyToggle")
                        .onChange(of: playableOnly) { _, _ in
                            streamVisibleLimit = SourcePickerUtils.streamBatchSize
                        }
                }
                .broInsetSubCard()

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SourcePickerUtils.resolutionChoices, id: \.self) { res in
                            BroFilterChip(
                                title: res == "all" ? "All Res" : res,
                                isSelected: resFilter == res
                            ) {
                                AppHaptics.selection()
                                streamVisibleLimit = SourcePickerUtils.streamBatchSize
                                handleUserPreferenceEdit(resolution: res)
                            }
                            .accessibilityIdentifier("sourcePicker.res.\(res)")
                        }
                    }
                    .padding(.vertical, 2)
                }

                HStack(spacing: 10) {
                    Menu {
                        ForEach(StreamSortOrder.allCases) { order in
                            Button {
                                AppHaptics.selection()
                                streamVisibleLimit = SourcePickerUtils.streamBatchSize
                                handleUserPreferenceEdit(sortOrder: order)
                            } label: {
                                if sortOrder == order {
                                    Label(order.displayLabel, systemImage: "checkmark")
                                } else {
                                    Text(order.displayLabel)
                                }
                            }
                        }
                    } label: {
                        styledMenuPillLabel(
                            title: sortOrder.displayLabel,
                            leadingSystemImage: "arrow.up.arrow.down"
                        )
                    }

                    Spacer(minLength: 8)

                    Button {
                        AppHaptics.selection()
                        Task { await loadAnchorStreams() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.regular)
                    .disabled(isLoadingStreams)
                }
            }
        }
    }

    private func streamRow(_ stream: ParsedStreamDTO) -> some View {
        let isSelected = selectedStreamID == stream.id
        let isRawExpanded = expandedRawStreamID == stream.id

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                FlowChipsLayout(spacing: 5) {
                    if let res = stream.resolution {
                        streamBadge(res, tint: BroColor.accent)
                    }
                    if let codec = stream.codec {
                        streamBadge(codec, tint: BroPreset.indigo.palette.accent)
                    }
                    ForEach(stream.hdr, id: \.self) { tag in
                        streamBadge(tag, tint: BroColor.chartReserved)
                    }
                    if let size = stream.sizeBytes {
                        streamBadge(WatchFormatting.byteSize(size), tint: .secondary)
                    }
                    if !stream.playable {
                        streamBadge(
                            stream.unsupportedReason == .errorRow ? "ERROR" : "UNSUPPORTED",
                            tint: BroColor.statusNegative
                        )
                    } else {
                        streamBadge(stream.cacheStatus.displayBadge, tint: cacheStatusTint(stream.cacheStatus))
                    }
                    if let group = stream.releaseGroup {
                        streamBadge(group, tint: .secondary)
                    }
                    if let addon = stream.addonName {
                        streamBadge(addon, tint: BroColor.accent)
                    }
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(BroColor.accent)
                }
            }

            Text(stream.filename ?? (stream.rawName.isEmpty ? "Unnamed stream" : stream.rawName))
                .font(.caption.weight(.semibold).monospaced())
                .foregroundStyle(.primary)
                .lineLimit(3)

            if let metadata = SourcePickerUtils.formatMetadataSummary(stream) {
                Text(metadata)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if !stream.playable {
                Text(SourcePickerUtils.formatUnsupportedReason(stream.unsupportedReason))
                    .font(.caption2)
                    .foregroundStyle(BroColor.statusNegative)
            }

            HStack {
                Spacer()
                Button(isRawExpanded ? "Hide Raw" : "Raw Info") {
                    expandedRawStreamID = isRawExpanded ? nil : stream.id
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(BroColor.accent)
                .buttonStyle(.plain)
                .accessibilityIdentifier("sourcePicker.rawInfo.\(stream.id)")
            }

            if isRawExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    if !stream.rawName.isEmpty {
                        Text(stream.rawName)
                            .font(.caption2.weight(.semibold).monospaced())
                    }
                    if !stream.rawDescription.isEmpty {
                        Text(stream.rawDescription)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                        .strokeBorder(BroColor.border, lineWidth: BroBorder.standard)
                }
            }
        }
        .padding(11)
        .broInsetSubCard(highlighted: isSelected)
        .opacity(stream.playable ? 1.0 : 0.65)
        .contentShape(Rectangle())
        .onTapGesture {
            guard stream.playable, stream.url != nil else { return }
            AppHaptics.selection()
            selectedStreamID = stream.id
            if !SourcePickerUtils.requiresUncachedConfirmation(stream) {
                allowUncached = false
            }
            submitError = nil
            Task { await refreshPathPreview() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(stream.playable ? .isButton : [])
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("sourcePicker.stream.\(stream.id)")
    }

    private var zeroPlayableStreamsCard: some View {
        BroCardContainer(title: "No Playable HTTP Streams Found") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(BroColor.statusWarning)
                    let epSuffix: String = {
                        if context.mediaType == .series, let ep = currentAnchorEpisode {
                            return " (\(WatchFormatting.episodeCode(season: activeSeason, episode: ep)))"
                        }
                        return ""
                    }()
                    Text("The Stream Addon returned 0 playable HTTP streams for \(context.title)\(epSuffix).")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if context.requestId != nil {
                    requestFallbackActionsBlock
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sourcePicker.zeroPlayableWarning")
    }

    private var requestFallbackActionsBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Fulfillment Note or Rejection Reason")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            TextField(
                "Optional fulfillment note or rejection reason…",
                text: $fallbackReason
            )
            .font(.subheadline)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.subTile, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: BroRadius.subTile, style: .continuous)
                    .strokeBorder(BroColor.borderStrong, lineWidth: BroBorder.standard)
            }
            .accessibilityIdentifier("sourcePicker.fallbackReasonField")

            HStack(spacing: 8) {
                Button {
                    Task { await applyZeroSourceExternal() }
                } label: {
                    Text("Mark Fulfilled Externally")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broOutline)
                .controlSize(.regular)
                .disabled(isSubmitting)
                .accessibilityIdentifier("sourcePicker.zeroSourceExternalButton")

                Button(role: .destructive) {
                    Task { await applyZeroSourceReject() }
                } label: {
                    Text("Reject with Reason")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broDestructive)
                .controlSize(.regular)
                .disabled(isSubmitting)
                .accessibilityIdentifier("sourcePicker.zeroSourceRejectButton")
            }
        }
        .padding(10)
        .broInsetSubCard()
    }

    // MARK: - Batch Review Step

    @ViewBuilder
    private var batchReviewStepContent: some View {
        BroCardContainer(
            title: "Matched Episodes",
            trailing: "\(batchDownloadCount) download"
        ) {
            VStack(spacing: 10) {
                ForEach(allBatchRows) { row in
                    batchReviewRowCard(row)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sourcePicker.batchReviewList")

        if batchHasUncachedDownload {
            uncachedConfirmationCard
        }

        if context.requestId != nil && batchExternalCount > 0 {
            BroCardContainer(title: "Jellyfin Library Refresh") {
                Toggle("Trigger Jellyfin refresh for external items", isOn: $triggerJellyfinRefresh)
                    .font(.subheadline.weight(.medium))
                    .tint(BroColor.accent)
            }
        }
    }

    private func batchReviewRowCard(_ row: BatchReviewRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(WatchFormatting.episodeCode(season: row.season, episode: row.episode))
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(BroColor.accent)

                Text(row.episodeTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                streamBadge(row.confidence.displayBadge, tint: confidenceTint(row.confidence))

                if row.selectedStream?.cacheStatus == .uncached {
                    streamBadge("UNCACHED", tint: BroColor.statusWarning)
                }
            }

            if let selected = row.selectedStream {
                let baseName = selected.filename ?? selected.rawName
                let sizeSuffix = selected.sizeBytes.map { " · \(WatchFormatting.byteSize($0))" } ?? ""
                Text("\(baseName)\(sizeSuffix)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                if let metaSummary = SourcePickerUtils.formatMetadataSummary(selected) {
                    Text(metaSummary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            } else {
                Text(row.error ?? "No automatic stream match found.")
                    .font(.caption2)
                    .foregroundStyle(BroColor.statusWarning)
            }

            if let matchedSubRow = batchSubtitleRows.first(where: { $0.season == row.season && $0.episode == row.episode }) {
                let activeLangs = batchSubtitleMatchedLanguages.isEmpty ? subtitleLanguages : batchSubtitleMatchedLanguages
                let picked = SubtitlePickerUtils.selectedCandidates(for: matchedSubRow, languages: activeLangs)
                if !picked.isEmpty {
                    FlowChipsLayout(spacing: 5) {
                        ForEach(picked) { sub in
                            BroStatusPill(
                                "SUB: \(SubtitlePickerUtils.formatLanguageCode(sub.language))",
                                tint: BroColor.accent
                            )
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                if SourcePickerUtils.shouldShowAlternativeSelector(row) {
                    Menu {
                        ForEach(row.alternatives) { alt in
                            Button {
                                mutateRow(season: row.season, episode: row.episode) { current in
                                    SourcePickerUtils.applyAlternativeSelection(row: current, streamID: alt.id)
                                }
                            } label: {
                                let sizeStr = alt.sizeBytes.map { " · \(WatchFormatting.byteSize($0))" } ?? ""
                                Text("\(alt.resolution ?? "HTTP")\(sizeStr) · \(alt.releaseGroup ?? alt.filename ?? alt.id) (\(alt.cacheStatus.displayBadge))")
                            }
                        }
                    } label: {
                        Label("Swap Stream (\(row.alternatives.count))", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.regular)
                    .accessibilityIdentifier("sourcePicker.swapStream.\(row.season).\(row.episode)")
                }

                Button {
                    Task { await fetchStreamsForRow(season: row.season, episode: row.episode) }
                } label: {
                    if row.loadingStreams {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Fetch", systemImage: "magnifyingglass")
                    }
                }
                .buttonStyle(.broOutline)
                .controlSize(.regular)
                .disabled(row.loadingStreams)

                Spacer()

                let isRequestMode = context.requestId != nil
                let allowedActions = SourcePickerUtils.allowedBatchActions(
                    for: row,
                    isRequestFulfillment: isRequestMode
                )
                let activeAction = allowedActions.contains(row.action) ? row.action : .pending
                Menu {
                    ForEach(allowedActions, id: \.self) { action in
                        let label = SourcePickerUtils.dispositionLabel(for: action, isRequestFulfillment: isRequestMode)
                        Button {
                            AppHaptics.selection()
                            mutateRow(season: row.season, episode: row.episode) { current in
                                var copy = current
                                copy.action = action
                                return copy
                            }
                        } label: {
                            if action == activeAction {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                } label: {
                    styledMenuPillLabel(
                        title: SourcePickerUtils.dispositionLabel(for: activeAction, isRequestFulfillment: isRequestMode)
                    )
                }
                .accessibilityIdentifier("sourcePicker.disposition.\(row.season).\(row.episode)")
            }

            if context.requestId != nil && row.action == .external {
                TextField(
                    "Optional fulfillment note…",
                    text: Binding(
                        get: { row.note },
                        set: { value in
                            mutateRow(season: row.season, episode: row.episode) { current in
                                var copy = current
                                copy.note = value
                                return copy
                            }
                        }
                    )
                )
                .font(.subheadline)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                        .strokeBorder(BroColor.borderStrong, lineWidth: BroBorder.standard)
                }
            }

            if context.requestId != nil && row.action == .decline {
                TextField(
                    "Required rejection reason…",
                    text: Binding(
                        get: { row.reason },
                        set: { value in
                            mutateRow(season: row.season, episode: row.episode) { current in
                                var copy = current
                                copy.reason = value
                                return copy
                            }
                        }
                    )
                )
                .font(.subheadline)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                        .strokeBorder(BroColor.borderStrong, lineWidth: BroBorder.standard)
                }
            }
        }
        .padding(11)
        .broInsetSubCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sourcePicker.batchRow.\(row.season).\(row.episode)")
    }

    // MARK: - Destination & Uncached Cards

    private var uncachedConfirmationCard: some View {
        BroCardContainer(title: "Uncached Stream Warning") {
            Toggle(
                "I understand this stream is uncached and may fail or stall in aria2",
                isOn: $allowUncached
            )
            .font(.subheadline.weight(.medium))
            .tint(BroColor.statusWarning)
            .accessibilityIdentifier("sourcePicker.allowUncachedToggle")
        }
    }

    private var destinationSummaryCard: some View {
        BroCardContainer(
            title: "Destination & Naming",
            trailing: collisionPolicy.shortLabel
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if !rootPresets.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(rootPresets) { preset in
                                BroFilterChip(
                                    title: preset.label,
                                    isSelected: destinationDir == preset.containerPath
                                ) {
                                    AppHaptics.selection()
                                    destinationDir = preset.containerPath
                                    collisionPolicy = .error
                                    submitError = nil
                                    Task { await refreshPathPreview() }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(destinationDir.isEmpty ? "No folder selected" : destinationDir)
                            .font(.caption.weight(.semibold).monospaced())
                            .foregroundStyle(destinationDir.isEmpty ? BroColor.statusWarning : .primary)
                            .lineLimit(2)

                        if let remembered = rememberedDestinationDir, remembered == destinationDir {
                            Text("Restored from last download")
                                .font(.caption2)
                                .foregroundStyle(BroColor.statusPositive)
                        }
                    }

                    Spacer()

                    Button {
                        AppHaptics.selection()
                        showingFolderBrowser = true
                    } label: {
                        Label("Browse", systemImage: "folder.fill")
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.regular)
                    .accessibilityIdentifier("sourcePicker.browseFolderButton")
                }
                .padding(10)
                .broInsetSubCard()

                VStack(spacing: 0) {
                    Toggle(
                        "Jellyfin Naming",
                        isOn: Binding(
                            get: { useJellyfinNaming },
                            set: { next in
                                useJellyfinNaming = next
                                collisionPolicy = .error
                                submitError = nil
                                Task { await refreshPathPreview() }
                            }
                        )
                    )
                    .font(.subheadline.weight(.medium))
                    .tint(BroColor.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .accessibilityIdentifier("sourcePicker.jellyfinNamingToggle")

                    if context.mediaType == .series {
                        Divider()
                            .padding(.horizontal, 12)

                        Toggle(
                            "Smart Naming (Match existing)",
                            isOn: Binding(
                                get: { smartNaming },
                                set: { next in
                                    smartNaming = next
                                    collisionPolicy = .error
                                    submitError = nil
                                    Task { await refreshPathPreview() }
                                }
                            )
                        )
                        .font(.subheadline.weight(.medium))
                        .tint(BroColor.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .accessibilityIdentifier("sourcePicker.smartNamingToggle")
                    }
                }
                .broInsetSubCard()

                if isLoadingPreview {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Resolving destination path…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else if let preview = pathPreview {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(preview.resolvedPath)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("sourcePicker.previewPath")

                        if let detected = preview.detectedNaming {
                            Text("Smart Naming: matched \(detected.sampleCount) file\(detected.sampleCount == 1 ? "" : "s") (\(detected.sampleFilename))")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(BroColor.statusPositive)
                        }

                        if collisionPolicy != .error {
                            HStack {
                                Text("Collision policy: \(collisionPolicy.shortLabel.uppercased())")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Reset to No-Clobber") {
                                    AppHaptics.selection()
                                    collisionPolicy = .error
                                    submitError = nil
                                    Task { await refreshPathPreview() }
                                }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(BroColor.accent)
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("sourcePicker.resetNoClobberButton")
                            }
                        }

                        if preview.collision && collisionPolicy == .error {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Destination already exists under No-Clobber policy.")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(BroColor.statusNegative)
                                HStack(spacing: 8) {
                                    Button("Keep Both") {
                                        collisionPolicy = .suffix
                                        submitError = nil
                                        Task { await refreshPathPreview() }
                                    }
                                    .buttonStyle(.broOutline)
                                    .controlSize(.regular)

                                    Button("Overwrite", role: .destructive) {
                                        collisionPolicy = .overwrite
                                        submitError = nil
                                        Task { await refreshPathPreview() }
                                    }
                                    .buttonStyle(.broDestructive)
                                    .controlSize(.regular)
                                }
                            }
                            .padding(BroSpacing.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                BroColor.statusNegative.opacity(BroOpacity.statusPillLight),
                                in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                            )
                        }
                    }
                } else if collisionPolicy != .error && !destinationDir.isEmpty {
                    HStack {
                        Text("Collision policy: \(collisionPolicy.shortLabel.uppercased())")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Reset to No-Clobber") {
                            AppHaptics.selection()
                            collisionPolicy = .error
                            submitError = nil
                            Task { await refreshPathPreview() }
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(BroColor.accent)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("sourcePicker.resetNoClobberButton")
                    }
                }
            }
        }
    }

    private var bottomActionBar: some View {
        BroStickyFooterBar {
            if step == .anchor {
                if isMultiEpisode {
                    Button {
                        Task { await matchCurrentSeason() }
                    } label: {
                        HStack(spacing: 8) {
                            if isMatchingBatch {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Matching…")
                            } else {
                                Label("Match \(currentSeasonEpisodes.count) Episodes", systemImage: "wand.and.stars")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bro)
                    .controlSize(.large)
                    .disabled(!canProceedAnchor || isMatchingBatch || isSubmitting)
                    .accessibilityIdentifier("sourcePicker.matchBatchButton")
                } else {
                    Button {
                        Task { await submitSingle() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Queueing…")
                            } else {
                                Label(
                                    context.requestId != nil ? "Fulfill & Queue" : "Queue Download",
                                    systemImage: "arrow.down.circle.fill"
                                )
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bro)
                    .controlSize(.large)
                    .disabled(!canSubmitSingle || isSubmitting)
                    .accessibilityIdentifier("sourcePicker.submitButton")
                }
            } else {
                Button {
                    Task { await submitBatch() }
                } label: {
                    HStack(spacing: 8) {
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                            Text("Applying…")
                        } else {
                            Label(batchApplyLabel, systemImage: "checkmark.circle.fill")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bro)
                .controlSize(.large)
                .disabled(!canSubmitBatch || isSubmitting)
                .accessibilityIdentifier("sourcePicker.submitButton")
            }
        }
    }

    private var batchApplyLabel: String {
        var parts = ["\(batchDownloadCount) Download"]
        if batchExternalCount > 0 { parts.append("\(batchExternalCount) Ext") }
        if batchDeclineCount > 0 { parts.append("\(batchDeclineCount) Decline") }
        let subCount = activeBatchSubtitleCount
        if subCount > 0 { parts.append("\(subCount) Sub\(subCount == 1 ? "" : "s")") }
        return "Apply (\(parts.joined(separator: " · ")))"
    }

    // MARK: - Optional Subtitle Attachment Cards (Step 1 & Step 2)

    private var hasConfiguredSubtitleProvider: Bool {
        settings?.hasOpensubtitlesApiKey ?? false
    }

    private var availableSubtitleLanguageChoices: [String] {
        SubtitlePickerUtils.resolveAvailableLanguageChoices(
            preferredLanguages: settings?.subtitlePreferredLanguages,
            selectedLanguages: subtitleLanguages
        )
    }

    private var activeBatchSubtitleLanguages: [String] {
        batchSubtitleMatchedLanguages.isEmpty ? subtitleLanguages : batchSubtitleMatchedLanguages
    }

    private var activeBatchSubtitleCount: Int {
        let downloadRowKeys = Set(allBatchRows.filter { $0.action == .download && $0.selectedStream?.url != nil }.map(\.id))
        let eligibleRows = batchSubtitleRows.filter { downloadRowKeys.contains("\($0.season):\($0.episode)") }
        return SubtitlePickerUtils.countBatchSelectedSubtitles(rows: eligibleRows, languages: activeBatchSubtitleLanguages)
    }

    private var singleSubtitleAttachmentCard: some View {
        let trailingText: String = if !selectedSingleSubtitles.isEmpty {
            "\(selectedSingleSubtitles.count) attached"
        } else if !hasConfiguredSubtitleProvider {
            "Not Configured"
        } else {
            isSubtitleSectionExpanded ? "Hide" : "Optional"
        }

        return BroCardContainer(
            title: "Also Find Subtitles (Optional)",
            trailing: trailingText
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.snappy(duration: 0.2)) {
                        isSubtitleSectionExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "captions.bubble")
                            .foregroundStyle(BroColor.accent)
                        Text(
                            selectedSingleSubtitles.isEmpty
                                ? "Attach OpenSubtitles sidecar files to this download"
                                : "\(selectedSingleSubtitles.count) subtitle\(selectedSingleSubtitles.count == 1 ? "" : "s") will be staged with this download"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: isSubtitleSectionExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .broInsetSubCard(highlighted: !selectedSingleSubtitles.isEmpty)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sourcePicker.subtitles.toggleButton")

                if isSubtitleSectionExpanded {
                    if !hasConfiguredSubtitleProvider {
                        BroInlineStatusBanner(
                            message: "OpenSubtitles is not configured yet. Add an API key in Admin → Server Settings → Subtitles.",
                            style: .info
                        )
                        .accessibilityIdentifier("sourcePicker.subtitles.unconfiguredBanner")
                    } else {
                        TextField("Optional search term (leave blank for IMDb match)", text: $subtitleSearchQuery)
                            .font(.subheadline)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit { Task { await searchSingleSubtitles() } }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .broInsetSubCard()
                            .accessibilityIdentifier("sourcePicker.subtitles.searchField")

                        Toggle("Match IMDb ID", isOn: $subtitleMatchImdb)
                            .font(.subheadline.weight(.medium))
                            .tint(BroColor.accent)
                            .accessibilityIdentifier("sourcePicker.subtitles.matchImdbToggle")

                        subtitleLanguageChipsRow

                        HStack(spacing: 8) {
                            Button {
                                Task { await searchSingleSubtitles() }
                            } label: {
                                HStack(spacing: 6) {
                                    if isSearchingSingleSubtitles {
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
                            .controlSize(.regular)
                            .disabled(isSearchingSingleSubtitles || isSubmitting)
                            .accessibilityIdentifier("sourcePicker.subtitles.searchButton")

                            if !selectedSingleSubtitles.isEmpty {
                                Button("Clear (\(selectedSingleSubtitles.count))") {
                                    AppHaptics.selection()
                                    selectedSingleSubtitles = []
                                }
                                .buttonStyle(.broOutline)
                                .controlSize(.regular)
                            }
                        }

                        if let singleSubtitleError {
                            BroInlineStatusBanner(message: singleSubtitleError, style: .error)
                        }

                        if hasSearchedSingleSubtitles && singleSubtitleResults.isEmpty && !isSearchingSingleSubtitles {
                            Text("No subtitles matched. Try editing the search term, adding languages, or turning off Match IMDb ID.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if !singleSubtitleResults.isEmpty {
                            VStack(spacing: 8) {
                                ForEach(singleSubtitleResults.prefix(15)) { candidate in
                                    sourcePickerSubtitleCandidateRow(candidate)
                                }
                            }
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sourcePicker.subtitles.section")
    }

    private func sourcePickerSubtitleCandidateRow(_ candidate: SubtitleCandidateDTO) -> some View {
        let isSelected = selectedSingleSubtitles.contains {
            SubtitlePickerUtils.candidateSelectionKey($0) == SubtitlePickerUtils.candidateSelectionKey(candidate)
        }

        return Button {
            AppHaptics.selection()
            selectedSingleSubtitles = SubtitlePickerUtils.toggleCandidateSelection(
                current: selectedSingleSubtitles,
                candidate: candidate
            )
        } label: {
            VStack(alignment: .leading, spacing: 5) {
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
                        .font(.subheadline)
                        .foregroundStyle(isSelected ? BroColor.accent : .secondary)
                }

                Text(candidate.release.isEmpty ? candidate.fileName : candidate.release)
                    .font(.caption2.weight(.semibold).monospaced())
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    if candidate.downloadCount > 0 {
                        Label("\(candidate.downloadCount)", systemImage: "arrow.down.circle")
                    }
                    if candidate.rating > 0 {
                        Label(String(format: "%.1f", candidate.rating), systemImage: "star.fill")
                    }
                    if candidate.matchScore > 0 {
                        Text("Score \(Int(candidate.matchScore.rounded()))")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .broInsetSubCard(highlighted: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("sourcePicker.subtitles.candidate.\(candidate.providerFileId)")
    }

    private var batchSubtitleAttachmentCard: some View {
        let count = activeBatchSubtitleCount
        let trailingText: String = if count > 0 {
            "\(count) attached"
        } else if !hasConfiguredSubtitleProvider {
            "Not Configured"
        } else {
            isSubtitleSectionExpanded ? "Hide" : "Optional"
        }

        return BroCardContainer(
            title: "Batch Match Subtitles (Optional)",
            trailing: trailingText
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.snappy(duration: 0.2)) {
                        isSubtitleSectionExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "captions.bubble")
                            .foregroundStyle(BroColor.accent)
                        Text(
                            count == 0
                                ? "Auto-match OpenSubtitles across queued episodes"
                                : "\(count) subtitle\(count == 1 ? "" : "s") matched for queued episodes"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: isSubtitleSectionExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .broInsetSubCard(highlighted: count > 0)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sourcePicker.batchSubtitles.toggleButton")

                if isSubtitleSectionExpanded {
                    if !hasConfiguredSubtitleProvider {
                        BroInlineStatusBanner(
                            message: "OpenSubtitles is not configured yet. Add an API key in Admin → Server Settings → Subtitles.",
                            style: .info
                        )
                    } else {
                        subtitleLanguageChipsRow

                        TextField("Optional release hint (e.g. WEB-DL FLUX)", text: $batchSubtitleReleaseHint)
                            .font(.subheadline)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .broInsetSubCard()
                            .accessibilityIdentifier("sourcePicker.batchSubtitles.releaseHintField")

                        Toggle("Match IMDb ID", isOn: $batchSubtitleMatchImdb)
                            .font(.subheadline.weight(.medium))
                            .tint(BroColor.accent)

                        Button {
                            Task { await runBatchSubtitleMatch() }
                        } label: {
                            HStack(spacing: 6) {
                                if isBatchMatchingSubtitles {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text("Matching Subtitles…")
                                } else {
                                    Label(
                                        "Match Subtitles (\(batchDownloadCount) ep\(batchDownloadCount == 1 ? "" : "s"))",
                                        systemImage: "wand.and.stars"
                                    )
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.broOutline)
                        .controlSize(.regular)
                        .disabled(isBatchMatchingSubtitles || isSubmitting || batchDownloadCount == 0)
                        .accessibilityIdentifier("sourcePicker.batchSubtitles.matchButton")

                        if let batchSubtitleError {
                            BroInlineStatusBanner(message: batchSubtitleError, style: .error)
                        }

                        if !batchSubtitleRows.isEmpty {
                            let guardState = SubtitlePickerUtils.evaluateQuotaGuard(
                                selectedCount: count,
                                quota: subtitleQuotaInfo
                            )
                            let guardStyle: BroInlineStatusBanner.Style = switch guardState.severity {
                            case .danger: .error
                            case .warning: .warning
                            case .ok: .success
                            case .unknown: .info
                            }
                            BroInlineStatusBanner(
                                title: "Daily Quota Guard",
                                message: guardState.summaryText,
                                style: guardStyle
                            )
                            .accessibilityIdentifier("sourcePicker.batchSubtitles.quotaBanner")

                            VStack(spacing: 8) {
                                ForEach(batchSubtitleRows) { subRow in
                                    batchSubtitleRowEditor(subRow)
                                }
                            }
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sourcePicker.batchSubtitles.section")
    }

    private func batchSubtitleRowEditor(_ subRow: BatchSubtitleRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(WatchFormatting.episodeCode(season: subRow.season, episode: subRow.episode))
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(BroColor.accent)
                Text(subRow.episodeTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
            }

            if let error = subRow.error, !error.isEmpty {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(BroColor.statusWarning)
            }

            ForEach(activeBatchSubtitleLanguages, id: \.self) { lang in
                let selected = subRow.selectedByLanguage[lang]
                let alternatives = SubtitlePickerUtils.alternativesForLanguage(row: subRow, language: lang)

                HStack(spacing: 8) {
                    BroStatusPill(SubtitlePickerUtils.formatLanguageCode(lang), tint: BroColor.accent)

                    if let selected {
                        Text(selected.release.isEmpty ? selected.fileName : selected.release)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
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
                                batchSubtitleRows = SubtitlePickerUtils.swapBatchSelection(
                                    rows: batchSubtitleRows,
                                    rowKey: subRow.rowKey,
                                    language: lang,
                                    providerFileId: nil
                                )
                            }
                            ForEach(alternatives) { alt in
                                Button {
                                    AppHaptics.selection()
                                    batchSubtitleRows = SubtitlePickerUtils.swapBatchSelection(
                                        rows: batchSubtitleRows,
                                        rowKey: subRow.rowKey,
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
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .broInsetSubCard()
                        }
                        .accessibilityIdentifier("sourcePicker.batchSubtitles.swap.\(subRow.season).\(subRow.episode).\(lang)")
                    }
                }
            }
        }
        .padding(9)
        .broInsetSubCard()
    }

    private var subtitleLanguageChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableSubtitleLanguageChoices, id: \.self) { code in
                    BroFilterChip(
                        title: SubtitlePickerUtils.formatLanguageCode(code),
                        isSelected: subtitleLanguages.contains(code)
                    ) {
                        AppHaptics.selection()
                        subtitleLanguages = SubtitlePickerUtils.toggleLanguageSelection(
                            current: subtitleLanguages,
                            code: code
                        )
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Helpers & Badges

    private func styledMenuPillLabel(title: String, leadingSystemImage: String? = nil) -> some View {
        HStack(spacing: 6) {
            if let leadingSystemImage {
                Image(systemName: leadingSystemImage)
                    .accessibilityHidden(true)
            }
            Text(title)
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(minHeight: 32)
        .broInsetSubCard()
    }

    private func streamBadge(_ text: String, tint: Color) -> some View {
        BroStatusPill(text, tint: tint)
    }

    private func cacheStatusTint(_ status: CacheStatus) -> Color {
        switch status {
        case .cached: BroColor.statusPositive
        case .uncached: BroColor.statusWarning
        case .unknown, .other: .secondary
        }
    }

    private func confidenceTint(_ confidence: BatchConfidence) -> Color {
        switch confidence {
        case .high: BroColor.statusPositive
        case .medium: BroColor.statusWarning
        case .none: BroColor.statusNegative
        case .unknown: .secondary
        }
    }

    private func errorBanner(_ message: String) -> some View {
        BroInlineStatusBanner(message: message, style: .error)
            .accessibilityIdentifier("sourcePicker.errorBanner")
    }

    // MARK: - Async Operations

    private func syncFilterStateFromCoordinator() {
        cachedOnly = prefsCoordinator.values.cachedOnly
        resFilter = prefsCoordinator.values.resolution
        sortOrder = prefsCoordinator.values.sortOrder
    }

    private func handleUserPreferenceEdit(
        resolution: String? = nil,
        sortOrder: StreamSortOrder? = nil,
        cachedOnly: Bool? = nil
    ) {
        let payload = prefsCoordinator.recordUserEdit(
            resolution: resolution,
            sortOrder: sortOrder,
            cachedOnly: cachedOnly,
            serverID: server.id,
            userID: resolvedUserID
        )
        syncFilterStateFromCoordinator()
        persistPreferencesToServer(payload)
    }

    private func persistPreferencesToServer(_ payload: UpdateSourcePickerPreferencesPayload) {
        guard let token = session.activeToken else { return }
        prefsSaveSeq += 1
        let seq = prefsSaveSeq
        prefsSaveTask?.cancel()
        let apiClient = session.apiClient
        let baseURL = server.baseURL
        let serverID = server.id
        let uid = resolvedUserID

        prefsSaveTask = Task {
            do {
                let response = try await apiClient.updateSourcePickerPreferences(
                    baseURL: baseURL,
                    token: token,
                    serverID: serverID,
                    payload: payload
                )
                guard !Task.isCancelled, seq == prefsSaveSeq else { return }
                if let uid {
                    SourcePickerPreferencesCache.save(
                        SourcePickerCachedPreferences(
                            resolution: response.preferences.resolution,
                            sortOrder: response.preferences.sortOrder,
                            cachedOnly: response.preferences.cachedOnly
                        ),
                        serverID: serverID,
                        userID: uid
                    )
                }
            } catch {
                // Fail quietly; local scoped cache retains the latest preference.
            }
        }
    }

    private func initializeForContext() async {
        providers = []
        providersError = nil
        selectedProviderID = nil
        hasLoadedAnchorStreams = false
        externalCandidates = []
        lastExternalPlan = nil
        step = .anchor
        allStreams = []
        selectedStreamID = nil
        expandedRawStreamID = nil
        playableOnly = false
        searchQuery = ""
        prefsCoordinator.reseed(serverID: server.id, userID: resolvedUserID)
        syncFilterStateFromCoordinator()
        streamVisibleLimit = SourcePickerUtils.streamBatchSize
        allowUncached = false
        fallbackReason = ""
        collisionPolicy = .error
        submitError = nil
        collisionAlertMessage = nil
        batchRowsBySeason = [:]
        pathPreview = nil
        rememberedDestinationDir = nil
        smartNaming = context.mediaType == .series
        fulfillIdempotencyTracker.reset()
        isSubtitleSectionExpanded = false
        subtitleSearchQuery = ""
        subtitleMatchImdb = true
        singleSubtitleResults = []
        selectedSingleSubtitles = []
        hasSearchedSingleSubtitles = false
        singleSubtitleError = nil
        batchSubtitleReleaseHint = ""
        batchSubtitleMatchImdb = true
        batchSubtitleRows = []
        batchSubtitleMatchedLanguages = []
        batchSubtitleError = nil
        subtitleQuotaInfo = nil

        let groups = seasonGroups
        if let first = groups.first {
            activeSeason = first.season
            var anchors: [Int: Int] = [:]
            for group in groups {
                if let firstEp = group.episodes.first {
                    anchors[group.season] = firstEp.episode
                }
            }
            anchorEpisodeBySeason = anchors
        }

        await loadDefaultsAndRoots()
        if selectedProvider?.uiKind == .streamSearch {
            await loadAnchorStreams()
        }
    }

    private func reloadProvidersOnly() async {
        guard let token = session.activeToken else { return }
        isLoadingProviders = true
        providersError = nil
        defer { isLoadingProviders = false }

        do {
            let response = try await session.apiClient.fetchProviders(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id
            )
            providers = ExternalFulfillmentUtils.sortProviders(response.providers)
        } catch let apiError as APIError where apiError.httpStatusCode == 404 {
            if let settings {
                providers = FulfillmentProviderFallback.synthesize(from: settings)
            } else {
                providers = []
            }
        } catch {
            providersError = error.localizedDescription
        }

        selectedProviderID = ExternalFulfillmentUtils.resolveSelectedProviderID(
            current: selectedProviderID,
            available: availableProviders
        )
        if selectedProvider?.uiKind == .streamSearch && !hasLoadedAnchorStreams && !isLoadingStreams {
            await loadAnchorStreams()
        }
    }

    private func loadDefaultsAndRoots() async {
        guard let token = session.activeToken else { return }
        let apiClient = session.apiClient

        isLoadingProviders = true
        defer { isLoadingProviders = false }

        async let providersFetch: Result<ProvidersListResponse, Error> = {
            do {
                let res = try await apiClient.fetchProviders(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id
                )
                return .success(res)
            } catch {
                return .failure(error)
            }
        }()
        async let prefsFetch = try? apiClient.fetchSourcePickerPreferences(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id
        )
        async let settingsFetch = try? apiClient.fetchDownloadDefaultsSettings(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id
        )
        async let rootsFetch = try? apiClient.fetchMediaRoots(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id
        )
        async let lastDestFetch = try? apiClient.fetchLastDestination(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id,
            mediaType: context.mediaType,
            imdbId: context.imdbId
        )

        let (providersResult, prefsRes, settingsRes, rootsRes, lastDestRes) = await (
            providersFetch,
            prefsFetch,
            settingsFetch,
            rootsFetch,
            lastDestFetch
        )

        if let serverPrefs = prefsRes?.preferences {
            prefsCoordinator.reconcileServerPreferences(
                serverPrefs,
                serverID: server.id,
                userID: resolvedUserID
            )
            syncFilterStateFromCoordinator()
        }

        if let s = settingsRes?.settings {
            settings = s
            prefsCoordinator.applySettingsFallback(cachedOnlyDefault: s.cachedOnlyDefault)
            syncFilterStateFromCoordinator()
            useJellyfinNaming = s.jellyfinNamingEnabled
            triggerJellyfinRefresh = s.jellyfinEnabled
            subtitleLanguages = SubtitlePickerUtils.resolveInitialSubtitleLanguages(s.subtitlePreferredLanguages)
        } else {
            prefsCoordinator.applySettingsFallback(cachedOnlyDefault: true)
            syncFilterStateFromCoordinator()
            useJellyfinNaming = true
        }

        switch providersResult {
        case .success(let res):
            providers = ExternalFulfillmentUtils.sortProviders(res.providers)
            providersError = nil
        case .failure(let error):
            if let apiError = error as? APIError, apiError.httpStatusCode == 404 {
                providersError = nil
                if let s = settingsRes?.settings {
                    providers = FulfillmentProviderFallback.synthesize(from: s)
                } else {
                    providers = []
                }
            } else {
                providersError = error.localizedDescription
                providers = []
            }
        }
        selectedProviderID = ExternalFulfillmentUtils.resolveSelectedProviderID(
            current: selectedProviderID,
            available: availableProviders
        )

        detectedRoots = rootsRes?.roots ?? []

        if let remembered = lastDestRes?.lastDestination, !remembered.destinationBaseDir.isEmpty {
            destinationDir = remembered.destinationBaseDir
            rememberedDestinationDir = remembered.destinationBaseDir
            useJellyfinNaming = remembered.useJellyfinNaming
            if context.mediaType == .series, let smart = remembered.smartNaming {
                smartNaming = smart
            }
            await refreshPathPreview()
            return
        }

        let presets = settingsRes?.settings.libraryRoots ?? []
        if !presets.isEmpty {
            let preferred = presets.first { preset in
                let hay = "\(preset.label) \(preset.containerPath)".lowercased()
                if context.mediaType == .movie {
                    return hay.contains("movie") || hay.contains("film")
                }
                return hay.contains("tv") || hay.contains("show") || hay.contains("series") || hay.contains("anime")
            } ?? presets[0]
            destinationDir = preferred.containerPath
        } else if let root = detectedRoots.first(where: { $0.writable }) ?? detectedRoots.first {
            destinationDir = root.path
        }

        await refreshPathPreview()
    }

    private func loadAnchorStreams() async {
        guard let token = session.activeToken else { return }
        streamsReqSeq += 1
        let seq = streamsReqSeq
        let stremioId = context.mediaType == .series
            ? "\(context.imdbId):\(activeSeason):\(currentAnchorEpisode ?? 1)"
            : context.imdbId

        isLoadingStreams = true
        streamsError = nil
        defer {
            if seq == streamsReqSeq {
                isLoadingStreams = false
            }
        }

        do {
            let response = try await session.apiClient.fetchStreams(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                mediaType: context.mediaType,
                stremioId: stremioId
            )
            guard seq == streamsReqSeq else { return }
            hasLoadedAnchorStreams = true
            allStreams = response.streams
            streamVisibleLimit = SourcePickerUtils.streamBatchSize

            if let currentID = selectedStreamID,
               response.streams.contains(where: { $0.id == currentID && $0.playable && $0.url != nil }) {
                // Keep existing selection
            } else {
                let firstPlayable = SourcePickerUtils.filterAndSortStreams(
                    response.streams,
                    criteria: StreamFilterCriteria(
                        resolution: resFilter,
                        cachedOnly: cachedOnly,
                        playableOnly: playableOnly,
                        query: searchQuery,
                        sort: sortOrder
                    )
                ).first(where: { $0.playable && $0.url != nil })
                selectedStreamID = firstPlayable?.id
            }
            await refreshPathPreview()
        } catch {
            guard seq == streamsReqSeq else { return }
            hasLoadedAnchorStreams = true
            allStreams = []
            selectedStreamID = nil
            streamsError = error.localizedDescription
        }
    }

    private func switchSeason(to season: Int) {
        guard activeSeason != season else { return }
        activeSeason = season
        step = .anchor
        streamVisibleLimit = SourcePickerUtils.streamBatchSize
        selectedStreamID = nil
        expandedRawStreamID = nil
        allowUncached = false
        hasLoadedAnchorStreams = false
        Task {
            await loadAnchorStreams()
            await refreshPathPreview()
        }
    }

    private func matchCurrentSeason() async {
        guard let token = session.activeToken,
              let anchorStream = selectedStream,
              let anchorEp = currentAnchorEpisode,
              !isMatchingBatch else { return }

        let season = activeSeason
        let seasonEps = currentSeasonEpisodes
        let targetEpisodes = seasonEps.map(\.episode).filter { $0 != anchorEp }

        isMatchingBatch = true
        submitError = nil
        defer { isMatchingBatch = false }

        do {
            var matchResults: [BatchMatchEpisodeResult] = []
            if !targetEpisodes.isEmpty {
                let payload = BatchMatchRequestPayload(
                    imdbId: context.imdbId,
                    season: season,
                    anchorEpisode: anchorEp,
                    anchorFingerprint: anchorStream.sourceFingerprint,
                    anchorBingeGroup: anchorStream.bingeGroup,
                    targetEpisodes: targetEpisodes,
                    preferCached: cachedOnly
                )
                let response = try await session.apiClient.batchMatchStreams(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    payload: payload
                )
                matchResults = response.results
            }

            let rows = SourcePickerUtils.createBatchReviewRows(
                season: season,
                episodes: seasonEps,
                anchorEpisode: anchorEp,
                anchorStream: anchorStream,
                anchorAlternatives: allStreams,
                matchResults: matchResults,
                isRequestFulfillment: context.requestId != nil
            )
            batchRowsBySeason[season] = rows
            step = .review
            AppHaptics.success()
        } catch {
            AppHaptics.error()
            submitError = error.localizedDescription
        }
    }

    private func fetchStreamsForRow(season: Int, episode: Int) async {
        guard let token = session.activeToken else { return }
        mutateRow(season: season, episode: episode) { current in
            var copy = current
            copy.loadingStreams = true
            copy.error = nil
            return copy
        }

        do {
            let stremioId = "\(context.imdbId):\(season):\(episode)"
            let response = try await session.apiClient.fetchStreams(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                mediaType: .series,
                stremioId: stremioId
            )
            let playable = response.streams.filter { $0.playable && $0.url != nil }
            let best = playable.first(where: { $0.cacheStatus == .cached }) ?? playable.first

            mutateRow(season: season, episode: episode) { current in
                var copy = current
                copy.loadingStreams = false
                copy.alternatives = playable
                copy.selectedStream = best
                copy.confidence = best != nil ? .medium : .none
                if best != nil {
                    copy.action = .download
                } else if copy.action == .download {
                    copy.action = .pending
                }
                copy.error = playable.isEmpty ? "No playable HTTP streams returned for this episode." : nil
                return copy
            }
        } catch {
            mutateRow(season: season, episode: episode) { current in
                var copy = current
                copy.loadingStreams = false
                copy.error = error.localizedDescription
                return copy
            }
        }
    }

    private func refreshPathPreview() async {
        guard let token = session.activeToken else { return }
        let baseDir = destinationDir.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseDir.isEmpty else {
            pathPreview = nil
            return
        }

        previewSeq += 1
        let seq = previewSeq
        isLoadingPreview = true
        defer {
            if seq == previewSeq {
                isLoadingPreview = false
            }
        }

        let stream = selectedStream
        let payload = PreviewPathPayload(
            baseDir: baseDir,
            mediaType: context.mediaType,
            title: context.title,
            year: context.year,
            season: context.mediaType == .series ? activeSeason : nil,
            episode: context.mediaType == .series ? (currentAnchorEpisode ?? 1) : nil,
            episodeTitle: currentAnchorSelection?.episodeTitle,
            originalFilename: stream?.filename,
            extension: SourcePickerUtils.extractFileExtension(stream?.filename),
            useJellyfinNaming: useJellyfinNaming,
            smartNaming: context.mediaType == .series ? smartNaming : false,
            collisionPolicy: collisionPolicy
        )

        do {
            let preview = try await session.apiClient.previewDestinationPath(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: payload
            )
            guard seq == previewSeq else { return }
            pathPreview = preview
        } catch {
            guard seq == previewSeq else { return }
            pathPreview = nil
        }
    }

    private func searchSingleSubtitles() async {
        guard let token = session.activeToken, !isSearchingSingleSubtitles else { return }
        singleSubtitleError = nil

        if let validationError = SubtitlePickerUtils.validateSearchInput(
            matchImdb: subtitleMatchImdb,
            imdbId: context.imdbId,
            query: subtitleSearchQuery,
            languages: subtitleLanguages
        ) {
            singleSubtitleError = validationError
            return
        }

        let payload = SubtitlePickerUtils.buildSearchPayload(
            mediaType: context.mediaType,
            imdbId: context.imdbId,
            season: context.mediaType == .series ? (context.episodes.first?.season ?? activeSeason) : nil,
            episode: context.mediaType == .series ? (context.episodes.first?.episode ?? currentAnchorEpisode) : nil,
            query: subtitleSearchQuery,
            matchImdb: subtitleMatchImdb,
            languages: subtitleLanguages,
            videoFilename: selectedStream?.filename
        )

        isSearchingSingleSubtitles = true
        defer { isSearchingSingleSubtitles = false }

        do {
            let response = try await session.apiClient.searchSubtitles(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: payload
            )
            singleSubtitleResults = response.results
            hasSearchedSingleSubtitles = true
        } catch {
            singleSubtitleError = error.localizedDescription
            hasSearchedSingleSubtitles = true
        }
    }

    private func runBatchSubtitleMatch() async {
        guard let token = session.activeToken, !isBatchMatchingSubtitles else { return }
        batchSubtitleError = nil

        let downloadableRows = allBatchRows.filter { $0.action == .download && $0.selectedStream?.url != nil }
        if let validationError = SubtitlePickerUtils.validateBatchMatchInput(
            imdbId: context.imdbId,
            languages: subtitleLanguages,
            matchImdb: batchSubtitleMatchImdb,
            releaseHint: batchSubtitleReleaseHint,
            episodesCount: downloadableRows.count
        ) {
            batchSubtitleError = validationError
            return
        }

        isBatchMatchingSubtitles = true
        defer { isBatchMatchingSubtitles = false }

        do {
            var rowsBySeason: [Int: [BatchReviewRow]] = [:]
            for row in downloadableRows {
                rowsBySeason[row.season, default: []].append(row)
            }
            let sortedSeasons = rowsBySeason.keys.sorted { lhs, rhs in
                if lhs == 0 && rhs != 0 { return false }
                if rhs == 0 && lhs != 0 { return true }
                return lhs < rhs
            }

            var combinedRows: [BatchSubtitleRow] = []
            var lastLanguages = subtitleLanguages
            var latestQuota: SubtitleQuotaInfo?

            for season in sortedSeasons {
                let seasonRows = rowsBySeason[season] ?? []
                let descriptors = seasonRows.map { row in
                    BatchSubtitleEpisodeDescriptor(
                        season: row.season,
                        episode: row.episode,
                        episodeTitle: row.episodeTitle,
                        targetKey: nil,
                        downloadId: nil,
                        videoPath: nil,
                        videoFilename: row.selectedStream?.filename
                    )
                }
                let payload = SubtitlePickerUtils.buildBatchMatchPayload(
                    imdbId: context.imdbId,
                    season: season,
                    languages: subtitleLanguages,
                    releaseHint: batchSubtitleReleaseHint,
                    matchImdb: batchSubtitleMatchImdb,
                    episodes: descriptors
                )
                let response = try await session.apiClient.batchMatchSubtitles(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    payload: payload
                )
                lastLanguages = response.languages
                latestQuota = response.quota
                combinedRows.append(
                    contentsOf: SubtitlePickerUtils.createBatchSubtitleRows(
                        descriptors: descriptors,
                        response: response
                    )
                )
            }

            batchSubtitleMatchedLanguages = lastLanguages
            batchSubtitleRows = combinedRows
            subtitleQuotaInfo = latestQuota
            AppHaptics.success()
        } catch {
            AppHaptics.error()
            batchSubtitleError = error.localizedDescription
        }
    }

    private func submitSingle() async {
        guard let token = session.activeToken,
              let stream = selectedStream,
              let streamURL = stream.url,
              canSubmitSingle,
              !isSubmitting else { return }

        lastSubmitMode = .single
        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }

        let attachedSubtitles = SubtitlePickerUtils.toSelectionInputs(selectedSingleSubtitles)

        do {
            if let requestId = context.requestId {
                guard let targetItemId = context.episodes.first?.requestItemId else {
                    submitError = "Request item ID is missing for fulfillment."
                    return
                }

                let row = BatchReviewRow(
                    season: context.mediaType == .series ? (context.episodes.first?.season ?? activeSeason) : -1,
                    episode: context.mediaType == .series ? (context.episodes.first?.episode ?? 1) : -1,
                    episodeTitle: context.episodes.first?.episodeTitle ?? context.title,
                    requestItemId: targetItemId,
                    confidence: .high,
                    selectedStream: stream,
                    alternatives: [stream],
                    action: .download,
                    note: "",
                    reason: "",
                    loadingStreams: false,
                    error: nil
                )

                let payload = try SourcePickerUtils.buildFulfillRequestPayload(
                    rows: [row],
                    expectedVersion: context.expectedVersion,
                    destinationDir: destinationDir,
                    useJellyfinNaming: useJellyfinNaming,
                    smartNaming: context.mediaType == .series ? smartNaming : nil,
                    collisionPolicy: collisionPolicy,
                    triggerJellyfinRefresh: nil,
                    subtitlesByRowKey: attachedSubtitles.isEmpty ? [:] : [row.id: attachedSubtitles]
                )
                let idempotencyKey = fulfillIdempotencyTracker.key(for: requestId, payload: payload)
                let response = try await session.apiClient.fulfillRequestWithDownload(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    id: requestId,
                    payload: payload,
                    idempotencyKey: idempotencyKey
                )
                fulfillIdempotencyTracker.finish(with: nil)
                downloadsStore?.recordQueuedDownloads(response.queuedDownloads)
                liveStore.bumpRequestsRevision()
                AppHaptics.success()
                onCompleted(.fulfilledRequest(response))
                dismiss()
            } else {
                let payload = EnqueueDownloadPayload(
                    requestId: nil,
                    requestItemId: nil,
                    mediaType: context.mediaType,
                    imdbId: context.imdbId,
                    title: context.title,
                    year: context.year,
                    posterUrl: context.posterUrl,
                    season: context.mediaType == .series ? (context.episodes.first?.season ?? activeSeason) : nil,
                    episode: context.mediaType == .series ? (context.episodes.first?.episode ?? 1) : nil,
                    episodeTitle: context.mediaType == .series ? context.episodes.first?.episodeTitle : nil,
                    sourceUrl: streamURL,
                    sourceHeaders: stream.proxyHeaders,
                    sourceFingerprint: stream.sourceFingerprint.asJSONObject,
                    destinationBaseDir: destinationDir,
                    originalFilename: stream.filename,
                    extension: SourcePickerUtils.extractFileExtension(stream.filename),
                    useJellyfinNaming: useJellyfinNaming,
                    smartNaming: context.mediaType == .series ? smartNaming : nil,
                    collisionPolicy: collisionPolicy,
                    expectedBytes: stream.sizeBytes,
                    subtitles: attachedSubtitles.isEmpty ? nil : attachedSubtitles
                )

                let response: DownloadResponse
                if let downloadsStore {
                    response = try await downloadsStore.enqueueDirectSingleResponse(payload)
                } else {
                    response = try await session.apiClient.enqueueDownload(
                        baseURL: server.baseURL,
                        token: token,
                        serverID: server.id,
                        payload: payload
                    )
                }
                liveStore.bumpRequestsRevision()
                AppHaptics.success()
                onCompleted(.directSingle(response.download, subtitleWarnings: response.subtitleWarnings ?? []))
                dismiss()
            }
        } catch {
            handleSubmitError(error)
        }
    }

    private func submitBatch() async {
        guard let token = session.activeToken, canSubmitBatch, !isSubmitting else { return }

        lastSubmitMode = .batch
        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }

        let subtitlesMap = SubtitlePickerUtils.buildBatchSelectionsMap(
            rows: batchSubtitleRows,
            languages: activeBatchSubtitleLanguages
        )

        do {
            let rows = allBatchRows
            if let requestId = context.requestId {
                let payload = try SourcePickerUtils.buildFulfillRequestPayload(
                    rows: rows,
                    expectedVersion: context.expectedVersion,
                    destinationDir: destinationDir,
                    useJellyfinNaming: useJellyfinNaming,
                    smartNaming: context.mediaType == .series ? smartNaming : nil,
                    collisionPolicy: collisionPolicy,
                    triggerJellyfinRefresh: batchExternalCount > 0 ? triggerJellyfinRefresh : nil,
                    subtitlesByRowKey: subtitlesMap
                )
                let idempotencyKey = fulfillIdempotencyTracker.key(for: requestId, payload: payload)
                let response = try await session.apiClient.fulfillRequestWithDownload(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    id: requestId,
                    payload: payload,
                    idempotencyKey: idempotencyKey
                )
                fulfillIdempotencyTracker.finish(with: nil)
                downloadsStore?.recordQueuedDownloads(response.queuedDownloads)
                liveStore.bumpRequestsRevision()
                AppHaptics.success()
                onCompleted(.fulfilledRequest(response))
                dismiss()
            } else {
                let items = SourcePickerUtils.buildDirectDownloadPayloads(
                    rows: rows,
                    mediaType: context.mediaType,
                    imdbId: context.imdbId,
                    title: context.title,
                    year: context.year,
                    posterUrl: context.posterUrl,
                    destinationDir: destinationDir,
                    useJellyfinNaming: useJellyfinNaming,
                    smartNaming: context.mediaType == .series ? smartNaming : nil,
                    collisionPolicy: collisionPolicy,
                    subtitlesByRowKey: subtitlesMap
                )
                guard !items.isEmpty else {
                    submitError = "Select at least one episode with a playable stream."
                    return
                }

                let response: BatchDownloadResponse
                if let downloadsStore {
                    response = try await downloadsStore.enqueueDirectBatchResponse(items)
                } else {
                    response = try await session.apiClient.enqueueDownloadsBatch(
                        baseURL: server.baseURL,
                        token: token,
                        serverID: server.id,
                        items: items
                    )
                }
                liveStore.bumpRequestsRevision()
                AppHaptics.success()
                onCompleted(.directBatch(response.downloads, subtitleWarnings: response.subtitleWarnings ?? []))
                dismiss()
            }
        } catch {
            handleSubmitError(error)
        }
    }

    private func applyZeroSourceExternal() async {
        guard let token = session.activeToken,
              let requestId = context.requestId,
              !isSubmitting else { return }

        let itemIds = context.episodes.compactMap(\.requestItemId)
        let trimmed = fallbackReason.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = trimmed.isEmpty ? "Added manually to media library" : trimmed

        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }

        do {
            let payload = FulfillExternalPayload(
                expectedVersion: context.expectedVersion,
                requestItemIds: itemIds.isEmpty ? nil : itemIds,
                note: note,
                triggerJellyfinRefresh: settings?.jellyfinEnabled ?? false
            )
            let response = try await session.apiClient.fulfillRequestExternal(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                id: requestId,
                payload: payload,
                idempotencyKey: "external-\(UUID().uuidString.lowercased())"
            )
            liveStore.bumpRequestsRevision()
            AppHaptics.success()
            onCompleted(.fulfilledRequest(FulfillRequestResponse(request: response.request, queuedDownloads: [])))
            dismiss()
        } catch {
            handleSubmitError(error)
        }
    }

    private func applyZeroSourceReject() async {
        guard let token = session.activeToken,
              let requestId = context.requestId,
              !isSubmitting else { return }

        let itemIds = context.episodes.compactMap(\.requestItemId)
        let trimmed = fallbackReason.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason = trimmed.isEmpty ? "No playable HTTP sources available" : trimmed

        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }

        do {
            let payload = DeclineRequestPayload(
                expectedVersion: context.expectedVersion,
                requestItemIds: itemIds.isEmpty ? nil : itemIds,
                reason: reason
            )
            let response = try await session.apiClient.declineRequest(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                id: requestId,
                payload: payload,
                idempotencyKey: "decline-\(UUID().uuidString.lowercased())"
            )
            liveStore.bumpRequestsRevision()
            AppHaptics.success()
            onCompleted(.fulfilledRequest(FulfillRequestResponse(request: response.request, queuedDownloads: [])))
            dismiss()
        } catch {
            handleSubmitError(error)
        }
    }

    private func submitExternalPlan(_ plan: ExternalMapperSubmissionPlan) async {
        guard let token = session.activeToken, !isSubmitting else { return }
        guard plan.errors.isEmpty, plan.counts.actionableTotal > 0 else {
            submitError = plan.errors.first ?? "Select at least one file to submit."
            return
        }

        lastSubmitMode = .external
        var workingPlan = plan
        lastExternalPlan = workingPlan
        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }

        var allWarnings: [SubtitleWarningDTO] = []
        var fulfillResponse: FulfillRequestResponse?
        var queuedDirectDownloads: [DownloadDTO] = []
        var installedSubtitlesCount = 0
        var failedSubtitlesCount = 0
        var touchedRequests = false
        defer {
            if touchedRequests || !queuedDirectDownloads.isEmpty {
                liveStore.bumpRequestsRevision()
            }
        }

        do {
            // 1. Request fulfillment dispositions (skipped completely when nil per V13)
            if let requestId = context.requestId, let fulfillPayload = workingPlan.fulfillPayload {
                let idempotencyKey = fulfillIdempotencyTracker.key(for: requestId, payload: fulfillPayload)
                let response = try await session.apiClient.fulfillRequestWithDownload(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    id: requestId,
                    payload: fulfillPayload,
                    idempotencyKey: idempotencyKey
                )
                fulfillIdempotencyTracker.finish(with: nil)
                workingPlan.fulfillPayload = nil
                lastExternalPlan = workingPlan
                fulfillResponse = response
                downloadsStore?.recordQueuedDownloads(response.queuedDownloads)
                touchedRequests = true
                if let warnings = response.subtitleWarnings, !warnings.isEmpty {
                    allWarnings.append(contentsOf: warnings)
                }
            }

            // 2. Direct downloads & kept uncategorized extras (chunked <= 100, preserving strict in-flight lock)
            if !workingPlan.directDownloads.isEmpty {
                let chunks = ExternalFulfillmentUtils.chunkDirectDownloads(workingPlan.directDownloads)
                for chunk in chunks {
                    if chunk.count == 1 && chunks.count == 1 {
                        let singleRes: DownloadResponse
                        if let downloadsStore {
                            singleRes = try await downloadsStore.enqueueDirectSingleResponse(chunk[0])
                        } else {
                            singleRes = try await session.apiClient.enqueueDownload(
                                baseURL: server.baseURL,
                                token: token,
                                serverID: server.id,
                                payload: chunk[0]
                            )
                        }
                        workingPlan.directDownloads.removeFirst(chunk.count)
                        lastExternalPlan = workingPlan
                        queuedDirectDownloads.append(singleRes.download)
                        if singleRes.request != nil || singleRes.download.requestId != nil {
                            touchedRequests = true
                        }
                        if let warnings = singleRes.subtitleWarnings, !warnings.isEmpty {
                            allWarnings.append(contentsOf: warnings)
                        }
                    } else {
                        let batchRes: BatchDownloadResponse
                        if let downloadsStore {
                            batchRes = try await downloadsStore.enqueueDirectBatchResponse(chunk)
                        } else {
                            batchRes = try await session.apiClient.enqueueDownloadsBatch(
                                baseURL: server.baseURL,
                                token: token,
                                serverID: server.id,
                                items: chunk
                            )
                        }
                        workingPlan.directDownloads.removeFirst(chunk.count)
                        lastExternalPlan = workingPlan
                        queuedDirectDownloads.append(contentsOf: batchRes.downloads)
                        if batchRes.requests?.isEmpty == false || batchRes.downloads.contains(where: { $0.requestId != nil }) {
                            touchedRequests = true
                        }
                        if let warnings = batchRes.subtitleWarnings, !warnings.isEmpty {
                            allWarnings.append(contentsOf: warnings)
                        }
                    }
                }
            }

            // 3. Standalone external subtitles (chunked <= 100)
            if let standaloneBase = workingPlan.standaloneSubtitlesRequest {
                let subChunks = ExternalFulfillmentUtils.chunkStandaloneSubtitles(standaloneBase)
                var remainingItems = standaloneBase.items
                for subChunk in subChunks {
                    let subRes = try await session.apiClient.installExternalSubtitles(
                        baseURL: server.baseURL,
                        token: token,
                        serverID: server.id,
                        payload: subChunk
                    )
                    remainingItems.removeFirst(subChunk.items.count)
                    workingPlan.standaloneSubtitlesRequest = remainingItems.isEmpty
                        ? nil
                        : InstallExternalSubtitlesPayload(
                            mediaType: standaloneBase.mediaType,
                            imdbId: standaloneBase.imdbId,
                            title: standaloneBase.title,
                            year: standaloneBase.year,
                            destinationBaseDir: standaloneBase.destinationBaseDir,
                            useJellyfinNaming: standaloneBase.useJellyfinNaming,
                            smartNaming: standaloneBase.smartNaming,
                            items: remainingItems
                        )
                    lastExternalPlan = workingPlan
                    for item in subRes.results {
                        if item.status == .saved {
                            installedSubtitlesCount += 1
                        } else {
                            failedSubtitlesCount += 1
                        }
                    }
                    if !subRes.warnings.isEmpty {
                        allWarnings.append(contentsOf: subRes.warnings)
                    }
                }
            }

            lastExternalPlan = nil
            AppHaptics.success()
            onCompleted(
                .externalFulfillment(
                    ExternalFulfillmentSummary(
                        fulfillResponse: fulfillResponse,
                        directDownloads: queuedDirectDownloads,
                        installedSubtitlesCount: installedSubtitlesCount,
                        failedSubtitlesCount: failedSubtitlesCount,
                        subtitleWarnings: allWarnings
                    )
                )
            )
            dismiss()
        } catch {
            handleSubmitError(error)
        }
    }

    private func resolveCollision(policy: CollisionPolicy) {
        collisionAlertMessage = nil
        collisionPolicy = policy
        switch lastSubmitMode {
        case .batch:
            Task { await submitBatch() }
        case .single:
            Task { await submitSingle() }
        case .external:
            guard var plan = lastExternalPlan else { return }
            if let existingFulfill = plan.fulfillPayload {
                let updatedDispositions = existingFulfill.dispositions.map { disp -> FulfillDispositionPayload in
                    guard let dest = disp.destination else { return disp }
                    return FulfillDispositionPayload(
                        requestItemId: disp.requestItemId,
                        action: disp.action,
                        stream: disp.stream,
                        destination: FulfillDestinationPayload(
                            dir: dest.dir,
                            useJellyfinNaming: dest.useJellyfinNaming,
                            smartNaming: dest.smartNaming,
                            collisionPolicy: policy
                        ),
                        subtitles: disp.subtitles,
                        externalSubtitles: disp.externalSubtitles,
                        note: disp.note,
                        reason: disp.reason
                    )
                }
                plan.fulfillPayload = FulfillRequestPayload(
                    expectedVersion: existingFulfill.expectedVersion,
                    triggerJellyfinRefresh: existingFulfill.triggerJellyfinRefresh,
                    dispositions: updatedDispositions
                )
            }
            plan.directDownloads = plan.directDownloads.map { item in
                EnqueueDownloadPayload(
                    requestId: item.requestId,
                    requestItemId: item.requestItemId,
                    mediaType: item.mediaType,
                    imdbId: item.imdbId,
                    title: item.title,
                    year: item.year,
                    posterUrl: item.posterUrl,
                    season: item.season,
                    episode: item.episode,
                    episodeTitle: item.episodeTitle,
                    sourceUrl: item.sourceUrl,
                    sourceHeaders: item.sourceHeaders,
                    sourceFingerprint: item.sourceFingerprint,
                    destinationBaseDir: item.destinationBaseDir,
                    originalFilename: item.originalFilename,
                    extension: item.extension,
                    useJellyfinNaming: item.useJellyfinNaming,
                    smartNaming: item.smartNaming,
                    collisionPolicy: policy,
                    expectedBytes: item.expectedBytes,
                    subtitles: item.subtitles,
                    sourceRef: item.sourceRef,
                    sourceProvider: item.sourceProvider,
                    fileRole: item.fileRole,
                    skipRedirectResolve: item.skipRedirectResolve,
                    splitOverride: item.splitOverride,
                    externalSubtitles: item.externalSubtitles
                )
            }
            Task { await submitExternalPlan(plan) }
        }
    }

    private func handleSubmitError(_ error: Error) {
        AppHaptics.error()
        if context.requestId != nil {
            fulfillIdempotencyTracker.finish(with: error)
        }

        if let conflict = FulfillConflictKind.classify(error) {
            switch conflict {
            case .destinationExists(let message):
                collisionAlertMessage = message
                return
            case .idempotencyConflict(let message):
                submitError = "Duplicate submission conflict: \(message). Please try submitting again."
                return
            case .versionConflict(let message), .transitionConflict(let message):
                onVersionConflict?(message)
                submitError = "\(message) Close and reopen the picker to apply against the latest request state."
                return
            }
        }

        submitError = error.localizedDescription
    }

    private func mutateRow(season: Int, episode: Int, updater: (BatchReviewRow) -> BatchReviewRow) {
        let existing = batchRowsBySeason[season] ?? allBatchRows.filter { $0.season == season }
        batchRowsBySeason[season] = existing.map { row in
            row.season == season && row.episode == episode ? updater(row) : row
        }
    }
}
