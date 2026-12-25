import SwiftUI

struct TitleDetailView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(DownloadsStore.self) private var downloadsStore: DownloadsStore?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.registryTheme) private var theme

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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: EditorialLayoutMetrics.sectionSpacing) {
                if isLoading && meta == nil {
                    loadingCard
                } else if let errorMessage, meta == nil {
                    EditorialCardContainer(title: "Unable to Load Title") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(errorMessage)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("Retry") {
                                Task { await loadTitle() }
                            }
                            .buttonStyle(.registry)
                        }
                    }
                    .accessibilityIdentifier("title.errorCard")
                } else if let title = meta {
                    heroCard(title)

                    if let banner = availabilityBannerText(for: title) {
                        availabilityBanner(banner)
                    }

                    if let feedback = downloadFeedbackBanner {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(feedback)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Button {
                                downloadFeedbackBanner = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("title.downloadFeedbackBanner")
                    }

                    actionButtons(for: title)

                    if let overview = title.overview, !overview.isEmpty {
                        EditorialCardContainer(title: "Overview") {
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
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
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
                context: pickerContext,
                downloadsStore: downloadsStore,
                onCompleted: { result in
                    switch result {
                    case .directSingle(let dl):
                        downloadFeedbackBanner = "Queued \"\(dl.title)\" for download."
                    case .directBatch(let downloads):
                        downloadFeedbackBanner = "Queued \(downloads.count) episode download\(downloads.count == 1 ? "" : "s")."
                    case .fulfilledRequest:
                        downloadFeedbackBanner = "Download queued."
                    }
                }
            )
        }
        .task(id: "\(mediaType.rawValue):\(imdbId)") {
            await loadTitle()
        }
    }

    // MARK: - Sections

    private var loadingCard: some View {
        EditorialCardContainer(title: "Loading Details") {
            HStack(spacing: 14) {
                ArtworkImageView(urlString: previewPosterUrl, mediaType: mediaType, cornerRadius: 12)
                    .frame(width: 84, height: 126)
                VStack(alignment: .leading, spacing: 10) {
                    Text(previewTitle ?? "Loading…")
                        .font(.headline)
                    ProgressView()
                        .tint(Color.watchAccent)
                }
                Spacer()
            }
        }
    }

    private func heroCard(_ title: CatalogMetaDTO) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        return ZStack(alignment: .bottomLeading) {
            if let backdrop = title.backgroundUrl, !backdrop.isEmpty {
                ArtworkImageView(urlString: backdrop, mediaType: title.mediaType, cornerRadius: theme.metrics.cardRadius)
                    .opacity(0.28)
                    .blur(radius: 12)
                    .clipped()
            }

            LinearGradient(
                colors: [
                    Color.watchHeroSurface.opacity(0.92),
                    Color.watchCard.opacity(0.96),
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    ArtworkImageView(
                        urlString: title.posterUrl,
                        mediaType: title.mediaType,
                        cornerRadius: 14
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
                                metadataChip(rating, icon: "star.fill", iconColor: .yellow)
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
                            metadataChip(title.imdbId, icon: nil)
                        }

                        if !title.genres.isEmpty {
                            FlowChipsLayout(spacing: 6) {
                                ForEach(title.genres, id: \.self) { genre in
                                    Text(genre)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.watchAccent)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.watchAccent.opacity(0.14), in: Capsule())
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
                            .foregroundStyle(.orange)
                        Text(awards)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(14)
        }
        .clipShape(shape)
        .overlay(shape.stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .accessibilityIdentifier("title.heroCard")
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
        .background(Color.watchPaper.opacity(0.85), in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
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
                .foregroundStyle(.green)
            Text(message)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
        }
        .padding(12)
        .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.green.opacity(0.3), lineWidth: 1)
        )
        .accessibilityIdentifier("title.availabilityBanner")
    }

    private func actionButtons(for title: CatalogMetaDTO) -> some View {
        VStack(spacing: 10) {
            Button {
                AppHaptics.selection()
                showingRequestSheet = true
            } label: {
                Label(
                    isMovieInLibrary ? "Already in Library" : (title.mediaType == .movie ? "Request Movie" : "Request Episodes"),
                    systemImage: isMovieInLibrary ? "checkmark.circle.fill" : "plus.circle.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.registry)
            .controlSize(.large)
            .disabled(isMovieInLibrary)
            .accessibilityIdentifier("title.requestButton")

            if user.role == .admin {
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
                    Label("Find Sources & Download", systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .controlSize(.large)
                .accessibilityIdentifier("title.adminDownloadButton")
            }
        }
    }

    private func creditsSection(for title: CatalogMetaDTO) -> some View {
        let visibleCast = (showAllCast || title.cast.count <= defaultCastLimit)
            ? title.cast
            : Array(title.cast.prefix(defaultCastLimit))

        return EditorialCardContainer(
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
                                .foregroundStyle(Color.watchAccent)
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
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.watchPaper, in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("title.credit.\(person)")
    }

    private var seasonsSection: some View {
        EditorialCardContainer(
            title: "Seasons & Episodes",
            trailing: "\(sortedSeasons.count) season\(sortedSeasons.count == 1 ? "" : "s")"
        ) {
            if sortedSeasons.isEmpty {
                Text("No season metadata available.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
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
                                        .foregroundStyle(.green)
                                } else {
                                    Text("\(season.episodes.count) ep\(season.episodes.count == 1 ? "" : "s")")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .tint(Color.watchAccent)
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("title.season.\(season.season)")
                    }
                }
            }
        }
        .accessibilityIdentifier("title.seasonsCard")
    }

    private func episodeRow(_ episode: CatalogEpisodeDTO) -> some View {
        let inLib = availableEpisodeKeys.contains(episode.key)

        return HStack(alignment: .top, spacing: 10) {
            Text(WatchFormatting.episodeCode(season: episode.season, episode: episode.episode))
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.watchAccent)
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
                        Text("Unreleased")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                }
            }

            Spacer(minLength: 6)

            if inLib {
                Image(systemName: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.green)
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
                        .foregroundStyle(Color.watchAccent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Download \(WatchFormatting.episodeCode(season: episode.season, episode: episode.episode))")
                .accessibilityIdentifier("title.episodeDownload.\(episode.season).\(episode.episode)")
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("title.episode.\(episode.season).\(episode.episode)")
    }

    // MARK: - Data Loading

    private func loadTitle() async {
        guard let token = session.activeToken else { return }
        isLoading = true
        errorMessage = nil

        let apiClient = session.apiClient
        let baseURL = server.baseURL
        let serverID = server.id
        let mediaType = self.mediaType
        let imdbId = self.imdbId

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

        let (fetchedMeta, fetchedAvailability) = await (metaResult, availabilityResult)
        availability = fetchedAvailability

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
}

// MARK: - Wrapping Flow Layout for Chips

struct FlowChipsLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxLineWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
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
        return CGSize(width: maxLineWidth, height: currentY + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > bounds.maxX, currentX > bounds.minX {
                currentX = bounds.minX
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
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
                VStack(alignment: .leading, spacing: EditorialLayoutMetrics.sectionSpacing) {
                    ForEach(seasons) { season in
                        EditorialCardContainer(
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
                                        Image(systemName: allSelected ? "checkmark.square.fill" : "square")
                                            .foregroundStyle(Color.watchAccent)
                                        Text(allSelected ? "Deselect Entire Season" : "Select Entire Season")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                    }
                                    .padding(8)
                                    .editorialInsetSubCard()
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
                                                .foregroundStyle(isSelected ? Color.watchAccent : .secondary)
                                            Text(WatchFormatting.episodeCode(season: episode.season, episode: episode.episode))
                                                .font(.caption.weight(.bold).monospacedDigit())
                                                .foregroundStyle(Color.watchAccent)
                                            Text(episode.title)
                                                .font(.caption)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Spacer()
                                            if availableKeys.contains(episode.key) {
                                                Text("In Library")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.green)
                                            }
                                        }
                                        .padding(8)
                                        .editorialInsetSubCard(highlighted: isSelected)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Select Episodes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Find Sources (\(selectedKeys.count))") {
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
                    }
                    .fontWeight(.semibold)
                    .disabled(selectedKeys.isEmpty)
                    .accessibilityIdentifier("title.episodePicker.confirmButton")
                }
            }
        }
    }
}
