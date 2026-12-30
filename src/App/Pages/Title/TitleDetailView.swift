import SwiftUI

struct TitleDetailView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore
    @Environment(DownloadsStore.self) private var downloadsStore: DownloadsStore?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.broTheme) private var theme

    let user: AuthUser
    let server: ServerProfile
    let mediaType: CatalogMediaType
    let imdbId: String
    let previewTitle: String?
    let previewPosterUrl: String?
    let onSearchPerson: (String) -> Void
    /// Optional override hook for Admin Source Picker & Direct Download.
    let onAdminDownload: ((CatalogMetaDTO, [CreateRequestEpisodePayload]) -> Void)?

    @State private var meta: CatalogMetaDTO?
    @State private var availability: LibraryAvailabilityResult?
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?

    @State private var expandedSeasons: Set<Int> = []
    @State private var showAllCast: Bool = false
    @State private var showingRequestSheet: Bool = false
    @State private var showingEpisodePickerForDownload: Bool = false
    @State private var sourcePickerContext: SourcePickerContext?
    @State private var downloadFeedbackBanner: String?
    @State private var subtitleWarningBanner: String?
    @State private var subtitleTargetsResponse: SubtitleTargetsResponse?
    @State private var isLoadingSubtitleTargets: Bool = false
    @State private var showingSubtitlePicker: Bool = false

    private let defaultCastLimit = 12

    init(
        user: AuthUser,
        server: ServerProfile,
        mediaType: CatalogMediaType,
        imdbId: String,
        previewTitle: String? = nil,
        previewPosterUrl: String? = nil,
        onSearchPerson: @escaping (String) -> Void,
        onAdminDownload: ((CatalogMetaDTO, [CreateRequestEpisodePayload]) -> Void)? = nil
    ) {
        self.user = user
        self.server = server
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.previewTitle = previewTitle
        self.previewPosterUrl = previewPosterUrl
        self.onSearchPerson = onSearchPerson
        self.onAdminDownload = onAdminDownload
    }

    private var sortedSeasons: [CatalogSeasonDTO] {
        TitleCatalogUtils.sortedSeasons(meta?.seasons ?? [])
    }

    private var availableEpisodeKeys: Set<EpisodeKey> {
        TitleCatalogUtils.availableEpisodeKeys(from: availability)
    }

    private var isMovieInLibrary: Bool {
        mediaType == .movie && (availability?.movieAvailable == true)
    }

    private var hasActiveMovieRequest: Bool {
        guard mediaType == .movie else { return false }
        return liveStore.hasActiveMovieRequest(imdbId: meta?.imdbId ?? imdbId)
    }

    private var hasSeriesEpisodes: Bool {
        meta?.hasEpisodes ?? false
    }

    private var subtitleEligibility: SubtitleTargetsEligibilitySummary {
        SubtitlePickerUtils.summarizeTargetsEligibility(
            response: subtitleTargetsResponse,
            mediaType: mediaType,
            loading: isLoadingSubtitleTargets
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BroLayoutMetrics.sectionSpacing) {
                if isLoading && meta == nil {
                    loadingCard
                } else if let errorMessage, meta == nil {
                    BroCardContainer(title: "Unable to Load Title") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(errorMessage)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("Retry") {
                                Task { await loadTitle() }
                            }
                            .buttonStyle(.bro)
                        }
                    }
                    .accessibilityIdentifier("title.errorCard")
                } else if let title = meta {
                    heroCard(title)

                    if let banner = availabilityBannerText(for: title) {
                        availabilityBanner(banner)
                    }

                    if let feedback = downloadFeedbackBanner {
                        BroInlineStatusBanner(
                            message: feedback,
                            style: .success,
                            onDismiss: { downloadFeedbackBanner = nil }
                        )
                        .accessibilityIdentifier("title.downloadFeedbackBanner")
                    }

                    if let warning = subtitleWarningBanner {
                        BroInlineStatusBanner(
                            message: warning,
                            style: .warning,
                            onDismiss: { subtitleWarningBanner = nil }
                        )
                        .accessibilityIdentifier("title.subtitleWarningBanner")
                    }

                    actionButtons(for: title)

                    if let overview = title.overview, !overview.isEmpty {
                        BroCardContainer(title: "Overview") {
                            Text(overview)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if !title.directors.isEmpty || !title.writers.isEmpty || !title.cast.isEmpty {
                        creditsSection(for: title)
                    }

                    if title.mediaType == .series {
                        seasonsSection
                    }
                }
            }
            .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, BroLayoutMetrics.sectionSpacing)
        }
        .background(BroColor.paper.ignoresSafeArea())
        .navigationTitle(meta?.title ?? previewTitle ?? "Title")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingRequestSheet) {
            if let title = meta {
                CreateRequestSheet(
                    user: user,
                    server: server,
                    meta: title,
                    availability: availability
                )
            }
        }
        .sheet(isPresented: $showingEpisodePickerForDownload) {
            if let title = meta {
                AdminSeriesDownloadEpisodeSheet(
                    title: title,
                    availableKeys: availableEpisodeKeys
                ) { selectedEpisodes in
                    sourcePickerContext = SourcePickerContext(
                        mediaType: .series,
                        imdbId: title.imdbId,
                        title: title.title,
                        year: title.year,
                        posterUrl: title.posterUrl,
                        episodes: selectedEpisodes,
                        requestId: nil,
                        expectedVersion: nil
                    )
                }
            }
        }
        .sheet(item: $sourcePickerContext) { pickerContext in
            SourcePickerSheet(
                server: server,
                userID: user.id,
                context: pickerContext,
                downloadsStore: downloadsStore,
                onCompleted: { result in
                    switch result {
                    case .directSingle(let dl, let warnings):
                        downloadFeedbackBanner = "Queued \"\(dl.title)\" for download."
                        subtitleWarningBanner = SubtitlePickerUtils.formatWarningsSummary(warnings)
                    case .directBatch(let downloads, let warnings):
                        downloadFeedbackBanner = "Queued \(downloads.count) episode download\(downloads.count == 1 ? "" : "s")."
                        subtitleWarningBanner = SubtitlePickerUtils.formatWarningsSummary(warnings)
                    case .fulfilledRequest(let response):
                        downloadFeedbackBanner = "Download queued."
                        subtitleWarningBanner = SubtitlePickerUtils.formatWarningsSummary(response.subtitleWarnings)
                    case .externalFulfillment(let summary):
                        downloadFeedbackBanner = summary.summaryMessage
                        subtitleWarningBanner = SubtitlePickerUtils.formatWarningsSummary(summary.subtitleWarnings)
                    }
                    if user.role == .admin {
                        Task { await loadSubtitleTargets() }
                    }
                }
            )
        }
        .sheet(isPresented: $showingSubtitlePicker) {
            if user.role == .admin, let title = meta {
                SubtitlePickerSheet(
                    server: server,
                    mediaType: title.mediaType,
                    imdbId: title.imdbId,
                    title: title.title,
                    year: title.year,
                    posterUrl: title.posterUrl,
                    initialTargetsResponse: subtitleTargetsResponse,
                    onTargetsUpdated: { updated in
                        subtitleTargetsResponse = updated
                    },
                    onCompleted: { summary in
                        downloadFeedbackBanner = summary
                    }
                )
            }
        }
        .task(id: "\(mediaType.rawValue):\(imdbId)") {
            await loadTitle()
        }
        .onChange(of: liveStore.downloadsHistoryRevision) { _, _ in
            guard user.role == .admin else { return }
            Task { await loadSubtitleTargets() }
        }
    }

    // MARK: - Sections

    private var loadingCard: some View {
        BroCardContainer(title: "Loading Details") {
            HStack(spacing: 14) {
                ArtworkImageView(urlString: previewPosterUrl, mediaType: mediaType, cornerRadius: BroRadius.inner)
                    .frame(width: 84, height: 126)
                VStack(alignment: .leading, spacing: 10) {
                    Text(previewTitle ?? "Loading…")
                        .font(.headline)
                    ProgressView()
                        .tint(BroColor.accent)
                }
                Spacer()
            }
        }
    }

    private func heroCard(_ title: CatalogMetaDTO) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                ArtworkImageView(
                    urlString: title.posterUrl,
                    mediaType: title.mediaType,
                    cornerRadius: BroRadius.tile
                )
                .frame(width: 108, height: 162)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 4)

                VStack(alignment: .leading, spacing: 8) {
                    Text(title.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("title.heading")

                    FlowChipsLayout(spacing: 6) {
                        if let year = title.year {
                            metadataChip(year, icon: "calendar")
                        }
                        if let rating = title.imdbRating {
                            metadataChip(rating, icon: "star.fill", iconColor: BroColor.statusWarning)
                        }
                        if let runtime = title.runtime {
                            metadataChip(runtime, icon: "clock")
                        }
                        if let status = title.status {
                            metadataChip(status, icon: "info.circle")
                        }
                        if let country = title.country {
                            metadataChip(country, icon: "globe")
                        }
                        imdbChip(title.imdbId)
                    }

                    if !title.genres.isEmpty {
                        FlowChipsLayout(spacing: 6) {
                            ForEach(title.genres, id: \.self) { genre in
                                Text(genre)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(BroColor.accent)
                                    .lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(BroColor.accent.opacity(0.14), in: Capsule())
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let awards = title.awards, !awards.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "rosette")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(BroColor.statusWarning)
                    Text(awards)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    BroColor.statusWarning.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: BroRadius.inner, style: .continuous)
                )
            }
        }
        .padding(BroLayoutMetrics.outerCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                if let backdrop = title.backgroundUrl, !backdrop.isEmpty {
                    ArtworkImageView(
                        urlString: backdrop,
                        mediaType: title.mediaType,
                        cornerRadius: theme.metrics.cardRadius
                    )
                    .opacity(0.28)
                    .blur(radius: 12)
                }

                LinearGradient(
                    colors: [
                        BroColor.heroSurface.opacity(0.92),
                        BroColor.card.opacity(0.96),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
        }
        .clipShape(shape)
        .overlay(shape.stroke(BroColor.border, lineWidth: BroBorder.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("title.heroCard")
    }

    @ViewBuilder
    private func imdbChip(_ imdbId: String) -> some View {
        if let url = TitleCatalogUtils.imdbURL(for: imdbId) {
            Link(destination: url) {
                HStack(spacing: 4) {
                    Text("IMDb")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(BroColor.onAccent)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(
                            BroColor.statusWarning,
                            in: RoundedRectangle(cornerRadius: BroRadius.chartBar, style: .continuous)
                        )
                    Text(imdbId)
                        .font(.caption2.weight(.semibold).monospaced())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Image(systemName: "arrow.up.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(BroColor.paper.opacity(0.85), in: Capsule())
                .overlay(Capsule().stroke(BroColor.borderStrong, lineWidth: BroBorder.standard))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(imdbId) on IMDb")
            .accessibilityIdentifier("title.imdbLink")
        } else {
            metadataChip(imdbId, icon: nil)
        }
    }

    private func metadataChip(_ text: String, icon: String?, iconColor: Color = .secondary) -> some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(iconColor)
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(BroColor.paper.opacity(0.85), in: Capsule())
        .overlay(Capsule().stroke(BroColor.border, lineWidth: BroBorder.standard))
    }

    private func availabilityBannerText(for title: CatalogMetaDTO) -> String? {
        guard let availability else { return nil }
        if title.mediaType == .movie {
            return availability.movieAvailable ? "Already available in your Jellyfin library" : nil
        }
        if availability.inLibrary || !availability.episodes.isEmpty {
            let count = availability.episodes.count
            return count > 0
                ? "\(count) episode\(count == 1 ? "" : "s") already in your Jellyfin library"
                : "Available in your Jellyfin library"
        }
        return nil
    }

    private func availabilityBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(BroColor.statusPositive)
            Text(message)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
        }
        .padding(BroSpacing.md)
        .background(
            BroColor.statusPositive.opacity(0.12),
            in: RoundedRectangle(cornerRadius: BroRadius.summaryTile, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: BroRadius.summaryTile, style: .continuous)
                .stroke(BroColor.statusPositive.opacity(0.3), lineWidth: BroBorder.standard)
        )
        .accessibilityIdentifier("title.availabilityBanner")
    }

    private func actionButtons(for title: CatalogMetaDTO) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if user.role == .admin {
                if title.mediaType == .series && !title.hasEpisodes {
                    noEpisodesActionButton
                } else {
                    Button {
                        AppHaptics.selection()
                        if let onAdminDownload {
                            onAdminDownload(title, [])
                        } else if title.mediaType == .movie {
                            sourcePickerContext = SourcePickerContext(
                                mediaType: .movie,
                                imdbId: title.imdbId,
                                title: title.title,
                                year: title.year,
                                posterUrl: title.posterUrl,
                                episodes: [],
                                requestId: nil,
                                expectedVersion: nil
                            )
                        } else {
                            showingEpisodePickerForDownload = true
                        }
                    } label: {
                        Label("Find Sources & Download", systemImage: "arrow.down.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bro)
                    .controlSize(.large)
                    .accessibilityIdentifier("title.adminDownloadButton")

                    Button {
                        AppHaptics.selection()
                        showingSubtitlePicker = true
                    } label: {
                        Label("Find Subtitles", systemImage: "captions.bubble")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.large)
                    .disabled(!subtitleEligibility.canOpen)
                    .accessibilityIdentifier("title.findSubtitlesButton")

                    if let disabledHint = subtitleEligibility.disabledHint {
                        Text(disabledHint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("title.findSubtitlesHint")
                    }
                }
            } else {
                if title.mediaType == .series && !title.hasEpisodes {
                    noEpisodesActionButton
                } else if title.mediaType == .movie {
                    let buttonLabel: String = if isMovieInLibrary {
                        "Already in Jellyfin"
                    } else if hasActiveMovieRequest {
                        "Already Requested"
                    } else {
                        "Request Movie"
                    }
                    let buttonIcon: String = (isMovieInLibrary || hasActiveMovieRequest)
                        ? "checkmark.circle.fill"
                        : "plus.circle.fill"

                    Button {
                        AppHaptics.selection()
                        showingRequestSheet = true
                    } label: {
                        Label(buttonLabel, systemImage: buttonIcon)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bro)
                    .controlSize(.large)
                    .disabled(isMovieInLibrary)
                    .accessibilityIdentifier("title.requestButton")
                } else {
                    Button {
                        AppHaptics.selection()
                        showingRequestSheet = true
                    } label: {
                        Label("Request Episodes", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bro)
                    .controlSize(.large)
                    .accessibilityIdentifier("title.requestButton")
                }
            }
        }
    }

    private var noEpisodesActionButton: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {} label: {
                Label("No Episodes Available", systemImage: "exclamationmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.broOutline)
            .controlSize(.large)
            .disabled(true)
            .accessibilityIdentifier("title.noEpisodesButton")

            Text("This series does not currently have any episodes available to request or download.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("title.noEpisodesCaption")
        }
    }

    private func creditsSection(for title: CatalogMetaDTO) -> some View {
        let visibleCast = (showAllCast || title.cast.count <= defaultCastLimit)
            ? title.cast
            : Array(title.cast.prefix(defaultCastLimit))

        return BroCardContainer(
            title: "Cast & Crew",
            footer: "Tap any name to search their movies and series."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if !title.directors.isEmpty {
                    creditGroup(label: title.directors.count == 1 ? "Director" : "Directors", people: title.directors)
                }
                if !title.writers.isEmpty {
                    creditGroup(label: title.writers.count == 1 ? "Writer" : "Writers", people: title.writers)
                }
                if !title.cast.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("CAST")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if title.cast.count > defaultCastLimit {
                                Button(showAllCast ? "Show Fewer" : "Show All (\(title.cast.count))") {
                                    showAllCast.toggle()
                                }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(BroColor.accent)
                            }
                        }
                        FlowChipsLayout(spacing: 6) {
                            ForEach(visibleCast, id: \.self) { person in
                                personChip(person)
                            }
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("title.creditsCard")
    }

    private func creditGroup(label: String, people: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased())
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            FlowChipsLayout(spacing: 6) {
                ForEach(people, id: \.self) { person in
                    personChip(person)
                }
            }
        }
    }

    private func personChip(_ person: String) -> some View {
        Button {
            AppHaptics.selection()
            onSearchPerson(person)
            dismiss()
        } label: {
            Text(person)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(BroColor.paper, in: Capsule())
                .overlay(Capsule().stroke(BroColor.border, lineWidth: BroBorder.standard))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("title.credit.\(person)")
    }

    private var seasonsSection: some View {
        BroCardContainer(
            title: "Seasons & Episodes",
            trailing: "\(sortedSeasons.count) season\(sortedSeasons.count == 1 ? "" : "s")"
        ) {
            if sortedSeasons.isEmpty || !hasSeriesEpisodes {
                Text("No episodes available for this series.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("title.seasons.emptyState")
            } else {
                VStack(spacing: 10) {
                    ForEach(sortedSeasons) { season in
                        let inLibCount = season.episodes.filter { availableEpisodeKeys.contains($0.key) }.count
                        DisclosureGroup(
                            isExpanded: Binding(
                                get: { expandedSeasons.contains(season.season) },
                                set: { isExpanded in
                                    if isExpanded {
                                        expandedSeasons.insert(season.season)
                                    } else {
                                        expandedSeasons.remove(season.season)
                                    }
                                }
                            )
                        ) {
                            VStack(spacing: 8) {
                                ForEach(season.episodes) { episode in
                                    episodeRow(episode)
                                }
                            }
                            .padding(.top, 8)
                        } label: {
                            HStack(spacing: 8) {
                                Text(season.isSpecials ? "Season 00 · Specials" : season.label)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if inLibCount > 0 {
                                    Text("\(inLibCount)/\(season.episodes.count) in library")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(BroColor.statusPositive)
                                } else {
                                    Text("\(season.episodes.count) ep\(season.episodes.count == 1 ? "" : "s")")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .tint(BroColor.accent)
                        .padding(12)
                        .broInsetSubCard()
                        .accessibilityIdentifier("title.season.\(season.season)")
                    }
                }
            }
        }
        .accessibilityIdentifier("title.seasonsCard")
    }

    private func episodeRow(_ episode: CatalogEpisodeDTO) -> some View {
        let inLib = availableEpisodeKeys.contains(episode.key)

        return HStack(alignment: .center, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Text(WatchFormatting.episodeCode(season: episode.season, episode: episode.episode))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(BroColor.accent)
                    .frame(width: 56, alignment: .leading)

                VStack(alignment: .leading, spacing: 3) {
                    Text(episode.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        Text(TitleCatalogUtils.formatReleaseDate(episode.released))
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        if episode.isUnreleased {
                            BroStatusPill("Unreleased", tint: BroColor.statusWarning)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if inLib || (user.role == .admin && meta != nil) {
                HStack(alignment: .center, spacing: 2) {
                    if inLib {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.subheadline)
                            .foregroundStyle(BroColor.statusPositive)
                            .accessibilityLabel("In Library")
                    }

                    if user.role == .admin, let title = meta {
                        Button {
                            AppHaptics.selection()
                            sourcePickerContext = SourcePickerContext(
                                mediaType: .series,
                                imdbId: title.imdbId,
                                title: title.title,
                                year: title.year,
                                posterUrl: title.posterUrl,
                                episodes: [
                                    BatchEpisodeSelection(
                                        season: episode.season,
                                        episode: episode.episode,
                                        episodeTitle: episode.title,
                                        requestItemId: nil
                                    )
                                ],
                                requestId: nil,
                                expectedVersion: nil
                            )
                        } label: {
                            Image(systemName: "arrow.down.circle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(BroColor.accent)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Download \(WatchFormatting.episodeCode(season: episode.season, episode: episode.episode))")
                        .accessibilityIdentifier("title.episodeDownload.\(episode.season).\(episode.episode)")
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("title.episode.\(episode.season).\(episode.episode)")
    }

    // MARK: - Data Loading

    private func loadTitle() async {
        guard let token = session.activeToken else { return }
        if meta?.imdbId != imdbId || meta?.mediaType != mediaType {
            meta = nil
            availability = nil
            expandedSeasons = []
            showAllCast = false
            downloadFeedbackBanner = nil
            subtitleWarningBanner = nil
            subtitleTargetsResponse = nil
        }
        isLoading = true
        errorMessage = nil

        let apiClient = session.apiClient
        let baseURL = server.baseURL
        let serverID = server.id
        let mediaType = self.mediaType
        let imdbId = self.imdbId
        let isAdmin = user.role == .admin
        if isAdmin {
            isLoadingSubtitleTargets = true
        }

        async let metaResult: Result<CatalogMetaResponse, Error> = {
            do {
                return .success(try await apiClient.fetchTitleMeta(
                    baseURL: baseURL,
                    token: token,
                    serverID: serverID,
                    mediaType: mediaType,
                    imdbId: imdbId
                ))
            } catch {
                return .failure(error)
            }
        }()

        async let availabilityResult: LibraryAvailabilityResult? = try? await apiClient.fetchLibraryAvailability(
            baseURL: baseURL,
            token: token,
            serverID: serverID,
            imdbId: imdbId
        )

        async let subtitleTargetsResult: SubtitleTargetsResponse? = {
            guard isAdmin else { return nil }
            return try? await apiClient.fetchSubtitleTargets(
                baseURL: baseURL,
                token: token,
                serverID: serverID,
                mediaType: mediaType,
                imdbId: imdbId
            )
        }()

        let (fetchedMeta, fetchedAvailability, fetchedTargets) = await (
            metaResult,
            availabilityResult,
            subtitleTargetsResult
        )
        availability = fetchedAvailability
        if isAdmin {
            subtitleTargetsResponse = fetchedTargets
            isLoadingSubtitleTargets = false
        }

        switch fetchedMeta {
        case .success(let response):
            meta = response.meta
            if let firstSeason = TitleCatalogUtils.sortedSeasons(response.meta.seasons ?? []).first {
                expandedSeasons = [firstSeason.season]
            }
            errorMessage = nil
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadSubtitleTargets() async {
        guard user.role == .admin, let token = session.activeToken else { return }
        isLoadingSubtitleTargets = true
        defer { isLoadingSubtitleTargets = false }
        let fetched = try? await session.apiClient.fetchSubtitleTargets(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id,
            mediaType: mediaType,
            imdbId: meta?.imdbId ?? imdbId
        )
        subtitleTargetsResponse = fetched
    }
}

// MARK: - Wrapping Flow Layout for Chips

struct FlowChipsLayout: Layout {
    var spacing: CGFloat = 6

    private func measuredSize(for subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard maxWidth.isFinite, ideal.width > maxWidth else {
            return ideal
        }
        let constrained = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
        return CGSize(width: min(constrained.width, maxWidth), height: constrained.height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth: CGFloat = proposal.width.map { max(0, $0) } ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxLineWidth: CGFloat = 0

        for subview in subviews {
            let size = measuredSize(for: subview, maxWidth: maxWidth)
            if currentX + size.width > maxWidth, currentX > 0 {
                maxLineWidth = max(maxLineWidth, currentX - spacing)
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        maxLineWidth = max(maxLineWidth, max(0, currentX - spacing))
        let fittedWidth = maxWidth.isFinite ? min(maxLineWidth, maxWidth) : maxLineWidth
        return CGSize(width: fittedWidth, height: currentY + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = max(0, bounds.width)
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = measuredSize(for: subview, maxWidth: maxWidth)
            if currentX + size.width > bounds.maxX, currentX > bounds.minX {
                currentX = bounds.minX
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

// MARK: - Admin Series Episode Selector for Direct Download

private struct AdminSeriesDownloadEpisodeSheet: View {
    @Environment(\.dismiss) private var dismiss

    let title: CatalogMetaDTO
    let availableKeys: Set<EpisodeKey>
    let onSelect: ([BatchEpisodeSelection]) -> Void

    @State private var selectedKeys: Set<EpisodeKey> = []

    private var seasons: [CatalogSeasonDTO] {
        TitleCatalogUtils.sortedSeasons(title.seasons ?? [])
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: BroLayoutMetrics.sectionSpacing) {
                    if !title.hasEpisodes {
                        BroCardContainer(title: "No Episodes Available") {
                            Text("This series does not have any episodes available to download.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(seasons) { season in
                        BroCardContainer(
                            title: season.isSpecials ? "Season 00 · Specials" : season.label,
                            trailing: "\(season.episodes.count) eps"
                        ) {
                            VStack(spacing: 8) {
                                let seasonKeys = Set(season.episodes.map(\.key))
                                let allSelected = !seasonKeys.isEmpty && seasonKeys.isSubset(of: selectedKeys)
                                Button {
                                    AppHaptics.selection()
                                    if allSelected {
                                        selectedKeys.subtract(seasonKeys)
                                    } else {
                                        selectedKeys.formUnion(seasonKeys)
                                    }
                                } label: {
                                    HStack {
                                        Image(systemName: allSelected ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(allSelected ? BroColor.accent : .secondary)
                                        Text(allSelected ? "Deselect Entire Season" : "Select Entire Season")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                    }
                                    .padding(8)
                                    .broInsetSubCard()
                                }
                                .buttonStyle(.plain)

                                ForEach(season.episodes) { episode in
                                    let isSelected = selectedKeys.contains(episode.key)
                                    Button {
                                        AppHaptics.selection()
                                        if isSelected {
                                            selectedKeys.remove(episode.key)
                                        } else {
                                            selectedKeys.insert(episode.key)
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(isSelected ? BroColor.accent : .secondary)
                                            Text(WatchFormatting.episodeCode(season: episode.season, episode: episode.episode))
                                                .font(.caption.weight(.bold).monospacedDigit())
                                                .foregroundStyle(BroColor.accent)
                                            Text(episode.title)
                                                .font(.caption)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Spacer()
                                            if availableKeys.contains(episode.key) {
                                                BroStatusPill("In Library", systemImage: "checkmark.seal.fill", tint: BroColor.statusPositive)
                                            }
                                        }
                                        .padding(8)
                                        .broInsetSubCard(highlighted: isSelected)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        }
                    }
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, BroLayoutMetrics.sectionSpacing)
            }
            .background(BroColor.paper.ignoresSafeArea())
            .navigationTitle("Select Episodes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                BroStickyFooterBar {
                    Button {
                        let selections: [BatchEpisodeSelection] = seasons
                            .flatMap(\.episodes)
                            .filter { selectedKeys.contains($0.key) }
                            .map { ep in
                                BatchEpisodeSelection(
                                    season: ep.season,
                                    episode: ep.episode,
                                    episodeTitle: ep.title,
                                    requestItemId: nil
                                )
                            }
                        dismiss()
                        onSelect(selections)
                    } label: {
                        Label(
                            selectedKeys.isEmpty ? "Select Episodes" : "Find Sources (\(selectedKeys.count))",
                            systemImage: "magnifyingglass"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bro)
                    .controlSize(.large)
                    .disabled(selectedKeys.isEmpty)
                    .accessibilityIdentifier("title.episodePicker.confirmButton")
                }
            }
        }
        .tint(BroColor.accent)
    }
}
