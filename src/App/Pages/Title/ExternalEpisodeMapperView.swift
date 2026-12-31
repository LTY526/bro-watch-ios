import SwiftUI

struct ExternalEpisodeMapperView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let context: SourcePickerContext
    let candidates: [ExternalSourceCandidate]
    let rootPresets: [DownloadLibraryRootPreset]
    let preferredSubtitleLanguages: [String]

    @Binding var destinationDir: String
    let rememberedDestinationDir: String?
    @Binding var useJellyfinNaming: Bool
    @Binding var smartNaming: Bool
    @Binding var collisionPolicy: CollisionPolicy

    let isSubmitting: Bool
    let submitError: String?
    let onBack: () -> Void
    let onSubmit: (ExternalMapperSubmissionPlan) -> Void

    @State private var rows: [EditableExternalMapperRow] = []
    @State private var seasonHint: Int
    @State private var episodeOffset: Int = 0
    @State private var isMapping: Bool = false
    @State private var mapError: String?
    @State private var mapSeq: Int = 0

    @State private var pathPreview: PreviewPathResponse?
    @State private var isLoadingPreview: Bool = false
    @State private var previewSeq: Int = 0
    @State private var showingFolderBrowser: Bool = false

    init(
        server: ServerProfile,
        context: SourcePickerContext,
        candidates: [ExternalSourceCandidate],
        rootPresets: [DownloadLibraryRootPreset],
        preferredSubtitleLanguages: [String],
        destinationDir: Binding<String>,
        rememberedDestinationDir: String?,
        useJellyfinNaming: Binding<Bool>,
        smartNaming: Binding<Bool>,
        collisionPolicy: Binding<CollisionPolicy>,
        isSubmitting: Bool,
        submitError: String?,
        onBack: @escaping () -> Void,
        onSubmit: @escaping (ExternalMapperSubmissionPlan) -> Void
    ) {
        self.server = server
        self.context = context
        self.candidates = candidates
        self.rootPresets = rootPresets
        self.preferredSubtitleLanguages = preferredSubtitleLanguages
        self._destinationDir = destinationDir
        self.rememberedDestinationDir = rememberedDestinationDir
        self._useJellyfinNaming = useJellyfinNaming
        self._smartNaming = smartNaming
        self._collisionPolicy = collisionPolicy
        self.isSubmitting = isSubmitting
        self.submitError = submitError
        self.onBack = onBack
        self.onSubmit = onSubmit
        let initialSeason = context.episodes.first(where: { $0.season >= 0 })?.season ?? 1
        _seasonHint = State(initialValue: initialSeason)
    }

    private var defaultSubtitleLanguage: String {
        preferredSubtitleLanguages.first ?? "zh-cn"
    }

    private var languageChoices: [String] {
        var seen = Set<String>()
        var list: [String] = []
        for lang in preferredSubtitleLanguages + ExternalFulfillmentUtils.externalSubtitleLanguageChoices {
            let norm = lang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !norm.isEmpty && seen.insert(norm).inserted {
                list.append(norm)
            }
        }
        return list
    }

    private var subtitlePairing: [String: ExternalSubtitlePairingMode] {
        ExternalFulfillmentUtils.resolveSubtitlePairingStatus(rows: rows, mediaType: context.mediaType)
    }

    private var submissionPlan: ExternalMapperSubmissionPlan {
        ExternalFulfillmentUtils.partitionExternalMapperSubmission(
            rows: rows,
            context: context,
            options: ExternalMapperSubmissionOptions(
                destinationDir: destinationDir,
                useJellyfinNaming: useJellyfinNaming,
                smartNaming: context.mediaType == .series ? smartNaming : nil,
                collisionPolicy: collisionPolicy
            )
        )
    }

    private var previewRepresentativeRow: EditableExternalMapperRow? {
        rows.first(where: { $0.action == .download && $0.role == .video })
            ?? rows.first(where: { $0.action == .download && $0.role == .uncategorized })
    }

    private var previewFileRole: DownloadFileRole? {
        guard let rep = previewRepresentativeRow else { return nil }
        return rep.role == .uncategorized ? .uncategorized : .video
    }

    private var canSubmitPlan: Bool {
        let plan = submissionPlan
        guard plan.errors.isEmpty, plan.counts.actionableTotal > 0, !isMapping, !isSubmitting else {
            return false
        }
        if pathPreview?.collision == true && collisionPolicy == .error {
            return false
        }
        return true
    }

    private var submitButtonLabel: String {
        let c = submissionPlan.counts
        var parts: [String] = []
        if c.keptVideos > 0 {
            parts.append("\(c.keptVideos) Video\(c.keptVideos == 1 ? "" : "s")")
        }
        let totalSubs = c.pairedSubtitles + c.standaloneSubtitles
        if totalSubs > 0 {
            parts.append("\(totalSubs) Sub\(totalSubs == 1 ? "" : "s")")
        }
        if c.keptUncategorized > 0 {
            parts.append("\(c.keptUncategorized) Extra\(c.keptUncategorized == 1 ? "" : "s")")
        }
        if parts.isEmpty {
            return "Nothing Selected"
        }
        if c.keptVideos == 0 && c.keptUncategorized == 0 && c.standaloneSubtitles > 0 {
            return "Install \(c.standaloneSubtitles) Subtitle\(c.standaloneSubtitles == 1 ? "" : "s")"
        }
        return "Queue \(parts.joined(separator: " · "))"
    }

    private var previewTriggerKey: String {
        let rep = previewRepresentativeRow
        return "\(destinationDir)|\(useJellyfinNaming)|\(smartNaming)|\(collisionPolicy.rawValue)|\(rep?.id ?? "")|\(rep?.role.rawValue ?? "")|\(rep?.season ?? -1)|\(rep?.episode ?? -1)|\(rep?.extension ?? "")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: BroLayoutMetrics.sectionSpacing) {
            summaryAndControlsCard

            if let mapError {
                BroInlineStatusBanner(message: mapError, style: .error)
                    .accessibilityIdentifier("externalMapper.mapErrorBanner")
            }

            if isMapping {
                BroCardContainer(title: "Mapping Files") {
                    HStack(spacing: 10) {
                        ProgressView()
                            .tint(BroColor.accent)
                        Text("Analyzing filenames, episodes, subtitle languages, and Jellyfin availability…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 14)
                }
            } else {
                mappedRowsCard
            }

            destinationCard

            if !submissionPlan.errors.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(submissionPlan.errors, id: \.self) { err in
                        BroInlineStatusBanner(message: err, style: .warning)
                    }
                }
                .accessibilityIdentifier("externalMapper.validationBanner")
            }

            if let submitError {
                BroInlineStatusBanner(message: submitError, style: .error)
                    .accessibilityIdentifier("externalMapper.submitErrorBanner")
            }

            submitCard
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("externalMapper.root")
        .sheet(isPresented: $showingFolderBrowser) {
            let rep = previewRepresentativeRow
            FolderBrowserSheet(
                server: server,
                mediaType: context.mediaType,
                imdbId: context.imdbId,
                title: context.title,
                year: context.year,
                season: context.mediaType == .series ? (rep?.season ?? seasonHint) : nil,
                episode: context.mediaType == .series ? (rep?.episode ?? 1) : nil,
                episodeTitle: context.episodes.first(where: { $0.season == rep?.season && $0.episode == rep?.episode })?.episodeTitle,
                originalFilename: rep?.filename,
                fileRole: previewFileRole,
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
                if let updatedPreview {
                    pathPreview = updatedPreview
                } else {
                    Task { await refreshPathPreview() }
                }
            }
        }
        .task(id: candidates.map(\.id)) {
            await runServerMapping()
        }
        .task(id: previewTriggerKey) {
            await refreshPathPreview()
        }
    }

    // MARK: - Cards

    private var summaryAndControlsCard: some View {
        let counts = submissionPlan.counts
        return BroCardContainer(
            title: "Episode Mapper",
            trailing: "\(rows.count) file\(rows.count == 1 ? "" : "s")"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button {
                        AppHaptics.selection()
                        onBack()
                    } label: {
                        Label("Change Files", systemImage: "chevron.left")
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.regular)
                    .disabled(isSubmitting)
                    .accessibilityIdentifier("externalMapper.backButton")

                    Spacer()

                    if context.mediaType == .series {
                        Button {
                            AppHaptics.selection()
                            Task { await runServerMapping() }
                        } label: {
                            Label("Re-map", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.broOutline)
                        .controlSize(.regular)
                        .disabled(isMapping || isSubmitting)
                        .accessibilityIdentifier("externalMapper.remapButton")
                    }
                }

                FlowChipsLayout(spacing: 6) {
                    BroStatusPill("\(counts.keptVideos) VIDEO", tint: BroColor.accent)
                    if counts.pairedSubtitles > 0 {
                        BroStatusPill("\(counts.pairedSubtitles) PAIRED SUB", tint: BroColor.accent)
                    }
                    if counts.standaloneSubtitles > 0 {
                        BroStatusPill("\(counts.standaloneSubtitles) STANDALONE SUB", tint: BroColor.statusPositive)
                    }
                    if counts.keptUncategorized > 0 {
                        BroStatusPill("\(counts.keptUncategorized) EXTRA", tint: BroPreset.indigo.palette.accent)
                    }
                    if counts.removed > 0 {
                        BroStatusPill("\(counts.removed) REMOVED", tint: .secondary)
                    }
                }

                if context.mediaType == .series {
                    VStack(spacing: 0) {
                        Stepper(value: $seasonHint, in: 0...999) {
                            HStack {
                                Text("Season Hint")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text("Season \(String(format: "%02d", seasonHint))")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(BroColor.accent)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .accessibilityIdentifier("externalMapper.seasonHintStepper")

                        Divider().padding(.horizontal, 12)

                        Stepper(value: $episodeOffset, in: -999...999) {
                            HStack {
                                Text("Episode Offset")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text(episodeOffset == 0 ? "0" : "\(episodeOffset > 0 ? "+" : "")\(episodeOffset)")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(episodeOffset == 0 ? .secondary : BroColor.accent)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .accessibilityIdentifier("externalMapper.episodeOffsetStepper")
                    }
                    .broInsetSubCard()
                }
            }
        }
    }

    private var mappedRowsCard: some View {
        BroCardContainer(
            title: "Mapped Files",
            trailing: "\(submissionPlan.counts.actionableTotal) kept"
        ) {
            LazyVStack(spacing: 10) {
                ForEach(rows) { row in
                    mapperRowCard(row)
                }
            }
        }
    }

    private func mapperRowCard(_ row: EditableExternalMapperRow) -> some View {
        let pairing = subtitlePairing[row.id]
        let isRemoved = row.action == .remove
        let roleIcon: String = switch row.role {
        case .video: "film"
        case .subtitle: "captions.bubble"
        default: "doc"
        }

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: roleIcon)
                    .font(.subheadline)
                    .foregroundStyle(row.role == .video ? BroColor.accent : (row.role == .subtitle ? BroColor.accent : .secondary))
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    Text(row.filename)
                        .font(.caption.weight(.semibold).monospaced())
                        .foregroundStyle(.primary)
                        .lineLimit(3)

                    FlowChipsLayout(spacing: 5) {
                        if let size = row.sizeBytes, size > 0 {
                            BroStatusPill(WatchFormatting.byteSize(size), tint: .secondary)
                        }
                        if row.inLibrary {
                            BroStatusPill("IN LIBRARY", tint: BroColor.statusPositive)
                        }
                        if row.alreadyDownloaded {
                            BroStatusPill("ALREADY DOWNLOADED", tint: BroColor.statusWarning)
                        }
                        if row.role == .subtitle && !isRemoved, let pairing {
                            BroStatusPill(
                                pairing == .paired ? "PAIRED WITH VIDEO" : "STANDALONE INSTALL",
                                tint: pairing == .paired ? BroColor.accent : BroColor.statusPositive
                            )
                        }
                        if row.role != .uncategorized && row.confidence != .none {
                            BroStatusPill(row.confidence.rawValue.uppercased(), tint: .secondary)
                        }
                    }
                }
                Spacer(minLength: 4)
            }

            // Role selector & Keep/Remove controls
            HStack(spacing: 8) {
                Menu {
                    ForEach(EpisodeMapperRole.selectableCases, id: \.self) { roleOption in
                        Button {
                            AppHaptics.selection()
                            mutateRow(id: row.id) { current in
                                ExternalFulfillmentUtils.applyMapperRowRoleChange(
                                    current,
                                    to: roleOption,
                                    mediaType: context.mediaType,
                                    defaultSubtitleLanguage: defaultSubtitleLanguage,
                                    defaultSeason: seasonHint
                                )
                            }
                        } label: {
                            if row.role == roleOption {
                                Label(roleOption.displayLabel, systemImage: "checkmark")
                            } else {
                                Text(roleOption.displayLabel)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(row.role.displayLabel)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(minHeight: 36)
                    .broInsetSubCard()
                }
                .accessibilityIdentifier("externalMapper.role.\(row.id)")

                Spacer()

                if row.role == .uncategorized {
                    HStack(spacing: 6) {
                        Button {
                            AppHaptics.selection()
                            setRowAction(id: row.id, action: .download)
                        } label: {
                            Text("Download")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(minHeight: 36)
                                .background(
                                    row.action == .download ? BroColor.accent : BroColor.card,
                                    in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                                )
                                .foregroundStyle(row.action == .download ? BroColor.onAccent : .secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("externalMapper.uncategorizedDownload.\(row.id)")

                        Button {
                            AppHaptics.selection()
                            setRowAction(id: row.id, action: .remove)
                        } label: {
                            Text("Remove")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(minHeight: 36)
                                .background(
                                    row.action == .remove ? BroColor.statusNegative.opacity(0.18) : BroColor.card,
                                    in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                                )
                                .foregroundStyle(row.action == .remove ? BroColor.statusNegative : .secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("externalMapper.uncategorizedRemove.\(row.id)")
                    }
                } else {
                    Button {
                        AppHaptics.selection()
                        setRowAction(id: row.id, action: isRemoved ? .download : .remove)
                    } label: {
                        Label(
                            isRemoved ? "Keep" : "Remove",
                            systemImage: isRemoved ? "plus.circle" : "minus.circle"
                        )
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.regular)
                    .accessibilityIdentifier("externalMapper.toggleAction.\(row.id)")
                }
            }

            // Target & role-specific controls when kept
            if !isRemoved && row.role != .uncategorized {
                if context.mediaType == .series {
                    seriesTargetControls(row)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "film.stack")
                            .font(.caption)
                            .foregroundStyle(BroColor.accent)
                        Text("Mapped to movie: \(context.title)")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                if row.role == .video {
                    let effExt = ExternalFulfillmentUtils.normalizeExtensionWithDot(row.extension)
                        ?? ExternalFulfillmentUtils.extractDotExtension(row.filename)
                    if !ExternalFulfillmentUtils.isAllowedVideoExtension(effExt) {
                        extensionSelectorRow(
                            title: "Video Container",
                            current: effExt,
                            choices: ExternalFulfillmentUtils.directURLVideoExtensionChoices,
                            rowID: row.id
                        )
                    }
                } else if row.role == .subtitle {
                    subtitleControls(row)
                }
            } else if !isRemoved && row.role == .uncategorized {
                Text("Downloads with raw filename into the destination show/movie folder (any file type allowed, isolated from requests).")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(11)
        .broInsetSubCard(highlighted: !isRemoved)
        .opacity(isRemoved ? 0.62 : 1.0)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("externalMapper.row.\(row.id)")
    }

    private func seriesTargetControls(_ row: EditableExternalMapperRow) -> some View {
        let currentSeason = row.season ?? seasonHint
        let currentEpisode = row.episode ?? 1

        return VStack(alignment: .leading, spacing: 6) {
            if !context.episodes.isEmpty {
                Menu {
                    ForEach(context.episodes) { ep in
                        let code = WatchFormatting.episodeCode(season: ep.season, episode: ep.episode)
                        let label = ep.episodeTitle.map { "\(code) — \($0)" } ?? code
                        Button {
                            AppHaptics.selection()
                            mutateRow(id: row.id) { current in
                                var copy = current
                                copy.season = ep.season
                                copy.episode = ep.episode
                                copy.requestItemId = ep.requestItemId
                                return copy
                            }
                        } label: {
                            if row.season == ep.season && row.episode == ep.episode {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tv")
                            .font(.caption)
                            .foregroundStyle(BroColor.accent)
                        Text(
                            row.season.flatMap { season in
                                row.episode.map { episode in
                                    WatchFormatting.episodeCode(season: season, episode: episode)
                                }
                            } ?? "Pick Episode Target"
                        )
                        .font(.caption.weight(.bold).monospacedDigit())
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(minHeight: 38)
                    .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                            .strokeBorder(BroColor.border, lineWidth: BroBorder.standard)
                    }
                }
                .accessibilityIdentifier("externalMapper.episodePicker.\(row.id)")
            }

            HStack(spacing: 8) {
                Stepper(
                    value: Binding(
                        get: { currentSeason },
                        set: { next in
                            mutateRow(id: row.id) { current in
                                var copy = current
                                copy.season = max(0, next)
                                copy.episode = copy.episode ?? currentEpisode
                                return copy
                            }
                        }
                    ),
                    in: 0...999
                ) {
                    Text("S\(String(format: "%02d", currentSeason))")
                        .font(.caption.weight(.bold).monospacedDigit())
                }
                .labelsHidden()

                Text("S\(String(format: "%02d", currentSeason))")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(BroColor.accent)

                Spacer(minLength: 4)

                Text(row.episode != nil ? "E\(String(format: "%02d", currentEpisode))" : "E??")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(row.episode != nil ? BroColor.accent : BroColor.statusWarning)

                Stepper(
                    value: Binding(
                        get: { currentEpisode },
                        set: { next in
                            mutateRow(id: row.id) { current in
                                var copy = current
                                copy.season = copy.season ?? currentSeason
                                copy.episode = max(0, next)
                                return copy
                            }
                        }
                    ),
                    in: 0...9999
                ) {
                    Text("E\(String(format: "%02d", currentEpisode))")
                        .font(.caption.weight(.bold).monospacedDigit())
                }
                .labelsHidden()
            }
        }
    }

    private func subtitleControls(_ row: EditableExternalMapperRow) -> some View {
        let currentLang = row.subtitleLanguage ?? defaultSubtitleLanguage
        let effExt = ExternalFulfillmentUtils.normalizeExtensionWithDot(row.extension)
            ?? ExternalFulfillmentUtils.extractDotExtension(row.filename)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Subtitle Language")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    ForEach(languageChoices, id: \.self) { lang in
                        Button {
                            AppHaptics.selection()
                            mutateRow(id: row.id) { current in
                                var copy = current
                                copy.subtitleLanguage = lang
                                return copy
                            }
                        } label: {
                            let label = "\(SubtitlePickerUtils.formatLanguageCode(lang)) · \(SubtitlePickerUtils.languageName(lang))"
                            if currentLang.lowercased() == lang {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(SubtitlePickerUtils.formatLanguageCode(currentLang))
                            .font(.caption.weight(.bold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(BroColor.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(minHeight: 34)
                    .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                            .strokeBorder(BroColor.border, lineWidth: BroBorder.standard)
                    }
                }
                .accessibilityIdentifier("externalMapper.subtitleLang.\(row.id)")
            }

            if !ExternalFulfillmentUtils.isAllowedSubtitleExtension(effExt) {
                extensionSelectorRow(
                    title: "Subtitle Extension",
                    current: effExt,
                    choices: ExternalFulfillmentUtils.subtitleExtensionChoices,
                    rowID: row.id
                )
            }
        }
    }

    private func extensionSelectorRow(
        title: String,
        current: String?,
        choices: [String],
        rowID: String
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(BroColor.statusWarning)
            Spacer()
            Menu {
                ForEach(choices, id: \.self) { choice in
                    Button(choice) {
                        AppHaptics.selection()
                        mutateRow(id: rowID) { row in
                            var copy = row
                            copy.extension = choice
                            return copy
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(current ?? "Select Extension")
                        .font(.caption.weight(.semibold).monospaced())
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                }
                .foregroundStyle(BroColor.statusWarning)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: 34)
                .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
            }
        }
    }

    private var destinationCard: some View {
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
                    .accessibilityIdentifier("externalMapper.browseFolderButton")
                }
                .padding(10)
                .broInsetSubCard()

                VStack(spacing: 0) {
                    Toggle("Jellyfin Naming", isOn: $useJellyfinNaming)
                        .font(.subheadline.weight(.medium))
                        .tint(BroColor.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)

                    if context.mediaType == .series {
                        Divider().padding(.horizontal, 12)
                        Toggle("Smart Naming (Match existing)", isOn: $smartNaming)
                            .font(.subheadline.weight(.medium))
                            .tint(BroColor.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                    }
                }
                .broInsetSubCard()

                if isLoadingPreview {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Resolving destination path…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else if let preview = pathPreview {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(preview.resolvedPath)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("externalMapper.previewPath")

                        if preview.collision && collisionPolicy == .error {
                            HStack(spacing: 8) {
                                Text("File exists under No-Clobber.")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(BroColor.statusNegative)
                                Spacer()
                                Button("Keep Both") {
                                    collisionPolicy = .suffix
                                }
                                .buttonStyle(.broOutline)
                                .controlSize(.regular)
                                Button("Overwrite", role: .destructive) {
                                    collisionPolicy = .overwrite
                                }
                                .buttonStyle(.broDestructive)
                                .controlSize(.regular)
                            }
                        }
                    }
                }
            }
        }
    }

    private var submitCard: some View {
        BroCardContainer(title: "Submit Fulfillment") {
            Button {
                AppHaptics.selection()
                onSubmit(submissionPlan)
            } label: {
                HStack(spacing: 8) {
                    if isSubmitting {
                        ProgressView()
                            .controlSize(.small)
                        Text("Submitting…")
                    } else {
                        Label(submitButtonLabel, systemImage: "arrow.down.circle.fill")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bro)
            .controlSize(.large)
            .disabled(!canSubmitPlan)
            .accessibilityIdentifier("externalMapper.submitButton")
        }
    }

    // MARK: - Helpers & Networking

    private func mutateRow(id: String, updater: (EditableExternalMapperRow) -> EditableExternalMapperRow) {
        rows = rows.map { $0.id == id ? updater($0) : $0 }
    }

    private func setRowAction(id: String, action: EpisodeMapperAction) {
        mutateRow(id: id) { current in
            var copy = current
            copy.action = action
            return copy
        }
    }

    private func runServerMapping() async {
        guard !candidates.isEmpty, let token = session.activeToken else { return }
        mapSeq += 1
        let seq = mapSeq
        isMapping = true
        mapError = nil

        defer {
            if seq == mapSeq {
                isMapping = false
            }
        }

        do {
            let requests = ExternalFulfillmentUtils.buildEpisodeMapRequests(
                context: context,
                candidates: candidates,
                seasonHint: context.mediaType == .series ? seasonHint : nil,
                episodeOffset: episodeOffset
            )
            var responses: [MapEpisodesResponse] = []
            for reqPayload in requests {
                let res = try await session.apiClient.mapExternalEpisodes(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    payload: reqPayload
                )
                guard seq == mapSeq else { return }
                responses.append(res)
            }
            guard seq == mapSeq else { return }
            rows = ExternalFulfillmentUtils.mergeMappedEpisodeRows(candidates: candidates, responses: responses)
        } catch {
            guard seq == mapSeq else { return }
            mapError = error.localizedDescription
        }
    }

    private func refreshPathPreview() async {
        guard let token = session.activeToken,
              let rep = previewRepresentativeRow else {
            pathPreview = nil
            return
        }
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

        let isExtra = rep.role == .uncategorized
        let payload = PreviewPathPayload(
            baseDir: baseDir,
            mediaType: context.mediaType,
            title: context.title,
            year: context.year,
            season: (!isExtra && context.mediaType == .series) ? (rep.season ?? seasonHint) : nil,
            episode: (!isExtra && context.mediaType == .series) ? (rep.episode ?? 1) : nil,
            episodeTitle: (!isExtra && context.mediaType == .series)
                ? context.episodes.first(where: { $0.season == rep.season && $0.episode == rep.episode })?.episodeTitle
                : nil,
            originalFilename: rep.filename,
            extension: isExtra ? rep.extension : (ExternalFulfillmentUtils.normalizeExtensionWithDot(rep.extension) ?? ExternalFulfillmentUtils.extractDotExtension(rep.filename)),
            useJellyfinNaming: useJellyfinNaming,
            smartNaming: context.mediaType == .series ? smartNaming : false,
            collisionPolicy: collisionPolicy,
            fileRole: isExtra ? .uncategorized : .video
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
}
