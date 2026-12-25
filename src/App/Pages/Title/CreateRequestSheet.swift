import SwiftUI

struct CreateRequestSheet: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore
    @Environment(\.dismiss) private var dismiss

    let user: AuthUser
    let server: ServerProfile
    let meta: CatalogMetaDTO
    let availability: LibraryAvailabilityResult?

    @State private var scopeMode: RequestScopeMode = .entireSeries
    @State private var selectedSeasons: Set<Int> = []
    @State private var selectedEpisodeKeys: Set<EpisodeKey> = []

    @State private var note: String = ""

    @State private var savedTargets: [NotificationTargetDTO] = []
    @State private var isLoadingTargets: Bool = false
    @State private var targetsError: String?
    @State private var notifyByEmail: Bool = false
    @State private var selectedEmails: [String] = []

    @State private var idempotencyCoordinator = RequestIdempotencyCoordinator()
    @State private var isSubmitting: Bool = false
    @State private var submitError: String?
    @State private var insufficientCreditsMessage: String?
    @State private var submittedResponse: CreateRequestResponse?

    private var sortedSeasons: [CatalogSeasonDTO] {
        TitleCatalogUtils.sortedSeasons(meta.seasons ?? [])
    }

    private var inLibraryKeys: Set<EpisodeKey> {
        TitleCatalogUtils.availableEpisodeKeys(from: availability)
    }

    private var selectedEpisodes: [CreateRequestEpisodePayload] {
        guard meta.mediaType == .series else { return [] }
        return RequestScopeSelector.selectedEpisodes(
            mode: scopeMode,
            seasons: sortedSeasons,
            inLibrary: inLibraryKeys,
            selectedSeasons: selectedSeasons,
            selectedEpisodeKeys: selectedEpisodeKeys
        )
    }

    private var seriesScopeValidationError: String? {
        guard meta.mediaType == .series else { return nil }
        return RequestScopeSelector.validationError(selectedCount: selectedEpisodes.count, mode: scopeMode)
    }

    private var creditSummary: CreditSummaryDTO? {
        liveStore.creditSummary
    }

    private var blockedByCredits: Bool {
        RequestCostCalculator.isRequestBlockedByCredits(creditSummary)
    }

    private var notifyTargetsPayload: [CreateRequestNotifyTargetPayload]? {
        RequestNotificationSelectionUtils.buildNotifyTargets(
            enabled: notifyByEmail,
            selectedEmails: selectedEmails,
            savedTargets: savedTargets
        )
    }

    private var notifyNeedsSelection: Bool {
        notifyByEmail && !isLoadingTargets && notifyTargetsPayload == nil
    }

    private var canSubmit: Bool {
        !isSubmitting
            && !isLoadingTargets
            && !blockedByCredits
            && !notifyNeedsSelection
            && seriesScopeValidationError == nil
    }

    var body: some View {
        NavigationStack {
            Group {
                if let response = submittedResponse {
                    postSubmitSummaryView(response)
                } else {
                    formContent
                }
            }
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle(submittedResponse == nil ? "Request \(meta.title)" : "Request Submitted")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if submittedResponse == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            dismiss()
                        }
                        .disabled(isSubmitting)
                        .accessibilityIdentifier("requestSheet.cancelButton")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            Task { await submitRequest() }
                        } label: {
                            if isSubmitting {
                                ProgressView()
                            } else {
                                Text("Submit")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(!canSubmit)
                        .accessibilityIdentifier("requestSheet.submitButton")
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            dismiss()
                        }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("requestSheet.doneButton")
                    }
                }
            }
            .task {
                if meta.mediaType == .series {
                    selectedSeasons = RequestScopeSelector.defaultSelectedSeasons(
                        seasons: sortedSeasons,
                        inLibrary: inLibraryKeys
                    )
                }
                async let creditsRefresh: Void = liveStore.refreshCredits()
                async let targetsLoad: Void = loadEmailTargets()
                _ = await (creditsRefresh, targetsLoad)
            }
        }
        .accessibilityIdentifier("requestSheet.root")
    }

    // MARK: - Form Sections

    private var formContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: EditorialLayoutMetrics.sectionSpacing) {
                summarySection

                if meta.mediaType == .series {
                    seriesScopeSection
                }

                if liveStore.creditsEnabled, let summary = creditSummary {
                    creditsSection(summary)
                }

                noteSection
                emailNotificationSection

                if let insufficientCreditsMessage {
                    errorBanner(title: "Insufficient Request Credits", message: insufficientCreditsMessage)
                } else if let submitError {
                    errorBanner(title: "Request Failed", message: submitError)
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
    }

    private var summarySection: some View {
        EditorialCardContainer(title: meta.mediaType == .movie ? "Movie Request" : "Series Request") {
            HStack(spacing: 12) {
                ArtworkImageView(urlString: meta.posterUrl, mediaType: meta.mediaType, cornerRadius: 10)
                    .frame(width: 48, height: 72)

                VStack(alignment: .leading, spacing: 4) {
                    Text(meta.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    Text([meta.mediaType.displayName, meta.year].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if meta.mediaType == .series {
                        Text("\(selectedEpisodes.count) episode\(selectedEpisodes.count == 1 ? "" : "s") selected")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(seriesScopeValidationError == nil ? Color.watchAccent : .red)
                            .accessibilityIdentifier("requestSheet.selectedEpisodesCount")
                    }
                }
                Spacer()
            }
        }
    }

    private var seriesScopeSection: some View {
        EditorialCardContainer(
            title: "Episodes to Request",
            footer: "Episodes already in Jellyfin are automatically excluded."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Scope", selection: $scopeMode) {
                    ForEach(RequestScopeMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("requestSheet.scopePicker")

                switch scopeMode {
                case .entireSeries:
                    let totalRegular = sortedSeasons.filter { $0.season > 0 }.reduce(0) { $0 + $1.episodes.count }
                    let skippedInLib = max(0, totalRegular - selectedEpisodes.count)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Requests all missing episodes across regular seasons.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if skippedInLib > 0 {
                            Text("\(skippedInLib) episode\(skippedInLib == 1 ? "" : "s") already in library will be skipped.")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.green)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .editorialInsetSubCard()

                case .wholeSeasons:
                    VStack(spacing: 8) {
                        ForEach(sortedSeasons) { season in
                            let eligibleCount = season.episodes.filter { !inLibraryKeys.contains($0.key) }.count
                            let isSelected = selectedSeasons.contains(season.season)

                            Button {
                                AppHaptics.selection()
                                if isSelected {
                                    selectedSeasons.remove(season.season)
                                } else {
                                    selectedSeasons.insert(season.season)
                                }
                            } label: {
                                HStack {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isSelected ? Color.watchAccent : .secondary)
                                    Text(season.isSpecials ? "Season 00 · Specials" : season.label)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(eligibleCount == 0 ? "In Library" : "\(eligibleCount) missing")
                                        .font(.caption)
                                        .foregroundStyle(eligibleCount == 0 ? .green : .secondary)
                                }
                                .padding(10)
                                .editorialInsetSubCard(highlighted: isSelected)
                            }
                            .buttonStyle(.plain)
                            .disabled(eligibleCount == 0)
                            .accessibilityIdentifier("requestSheet.seasonToggle.\(season.season)")
                        }
                    }

                case .individualEpisodes:
                    VStack(spacing: 10) {
                        ForEach(sortedSeasons) { season in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(season.isSpecials ? "Season 00 · Specials" : season.label)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.secondary)

                                ForEach(season.episodes) { ep in
                                    let inLib = inLibraryKeys.contains(ep.key)
                                    let isSelected = !inLib && selectedEpisodeKeys.contains(ep.key)
                                    Button {
                                        AppHaptics.selection()
                                        if isSelected {
                                            selectedEpisodeKeys.remove(ep.key)
                                        } else {
                                            selectedEpisodeKeys.insert(ep.key)
                                        }
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: inLib ? "checkmark.seal.fill" : (isSelected ? "checkmark.circle.fill" : "circle"))
                                                .foregroundStyle(inLib ? .green : (isSelected ? Color.watchAccent : .secondary))
                                            Text(WatchFormatting.episodeCode(season: ep.season, episode: ep.episode))
                                                .font(.caption.weight(.bold))
                                                .monospacedDigit()
                                                .foregroundStyle(Color.watchAccent)
                                            Text(ep.title)
                                                .font(.caption)
                                                .foregroundStyle(inLib ? .secondary : .primary)
                                                .lineLimit(1)
                                            Spacer()
                                            if inLib {
                                                Text("In Library")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.green)
                                            }
                                        }
                                        .padding(8)
                                        .editorialInsetSubCard(highlighted: isSelected)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(inLib)
                                    .accessibilityIdentifier("requestSheet.episodeToggle.\(ep.season).\(ep.episode)")
                                }
                            }
                        }
                    }
                }

                if let error = seriesScopeValidationError {
                    Text(error)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("requestSheet.scopeError")
                }
            }
        }
    }

    private func creditsSection(_ summary: CreditSummaryDTO) -> some View {
        EditorialCardContainer(title: "Request Credits") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: summary.unlimited ? "infinity" : "sparkles")
                        .font(.headline)
                        .foregroundStyle(Color.watchAccent)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(RequestCostCalculator.costHeadline(for: summary))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(RequestCostCalculator.costFootnote(for: summary))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(CreditUtils.formatBalancePill(summary))
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(blockedByCredits ? .red : Color.watchAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            (blockedByCredits ? Color.red : Color.watchAccent).opacity(0.14),
                            in: Capsule()
                        )
                }

                if blockedByCredits && insufficientCreditsMessage == nil {
                    let daily = summary.dailyAllowance ?? summary.defaultDailyCredits
                    let refill = CreditUtils.formatRefillCountdown(
                        nextRefillAt: summary.nextRefillAt,
                        serverTimezone: summary.serverTimezone
                    )
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text("You have 0 of \(daily) daily credits remaining. Credits refill: \(refill).")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityIdentifier("requestSheet.insufficientCreditsBanner")
                }
            }
        }
        .accessibilityIdentifier("requestSheet.creditsCard")
    }

    private var noteSection: some View {
        EditorialCardContainer(
            title: "Note for Admin",
            trailing: "\(note.count)/1000"
        ) {
            TextField(
                "Optional note (e.g. prefer 4K HDR or dual audio)",
                text: $note,
                axis: .vertical
            )
            .lineLimit(3...6)
            .padding(10)
            .editorialInsetSubCard()
            .onChange(of: note) { _, next in
                if next.count > 1000 {
                    note = String(next.prefix(1000))
                }
            }
            .accessibilityIdentifier("requestSheet.noteField")
        }
    }

    private var emailNotificationSection: some View {
        EditorialCardContainer(title: "Email Notifications") {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Notify me by email when ready", isOn: Binding(
                    get: { notifyByEmail },
                    set: { enabled in
                        AppHaptics.selection()
                        notifyByEmail = enabled
                        if enabled && selectedEmails.isEmpty {
                            let defaults = RequestNotificationSelectionUtils.computeInitialSelection(from: savedTargets).selectedEmails
                            if !defaults.isEmpty {
                                selectedEmails = defaults
                            }
                        }
                    }
                ))
                .font(.subheadline.weight(.semibold))
                .tint(Color.watchAccent)
                .disabled(isSubmitting)
                .accessibilityIdentifier("requestSheet.notifyToggle")

                if notifyByEmail {
                    if isLoadingTargets {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Loading saved emails…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if let targetsError {
                        Text(targetsError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else if savedTargets.isEmpty {
                        Text("No saved email addresses yet. Add one in Account → Email Notifications, or turn off email notifications.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(savedTargets) { target in
                                let selected = RequestNotificationSelectionUtils.isSelected(target.target, in: selectedEmails)
                                Button {
                                    AppHaptics.selection()
                                    selectedEmails = RequestNotificationSelectionUtils.toggle(target.target, in: selectedEmails)
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: selected ? "checkmark.square.fill" : "square")
                                            .foregroundStyle(selected ? Color.watchAccent : .secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(target.target)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            if let label = target.label, !label.isEmpty {
                                                Text(label)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        if target.isDefault {
                                            Text("Default")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(Color.watchAccent)
                                        }
                                    }
                                    .padding(10)
                                    .editorialInsetSubCard(highlighted: selected)
                                }
                                .buttonStyle(.plain)
                                .disabled(isSubmitting)
                                .accessibilityIdentifier("requestSheet.emailTarget.\(target.id)")
                            }
                        }

                        if notifyNeedsSelection {
                            Text("Select at least one saved email above, or turn off email notifications.")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("requestSheet.emailSection")
    }

    private func errorBanner(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(.red)
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.red.opacity(0.3), lineWidth: 1)
        )
        .accessibilityIdentifier("requestSheet.errorBanner")
    }

    // MARK: - Post-Submit Summary

    private func postSubmitSummaryView(_ response: CreateRequestResponse) -> some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                EditorialCardContainer(title: "Submission Summary") {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: response.addedCount > 0 ? "checkmark.circle.fill" : "info.circle.fill")
                                .font(.title2)
                                .foregroundStyle(response.addedCount > 0 ? .green : Color.watchAccent)
                            Text(RequestCostCalculator.formatDedupeSummary(response))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack(spacing: 10) {
                            summaryCountTile(label: "Added", count: response.addedCount, tint: .green)
                            summaryCountTile(label: "Duplicates", count: response.skippedDuplicateCount, tint: .orange)
                            summaryCountTile(label: "In Library", count: response.skippedLibraryCount, tint: Color.watchAccent)
                        }
                    }
                }
                .accessibilityIdentifier("requestSheet.summaryCard")

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.registry)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
    }

    private func summaryCountTile(label: String, count: Int, tint: Color) -> some View {
        VStack(spacing: 4) {
            Text("\(count)")
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(tint)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .editorialInsetSubCard()
    }

    // MARK: - Networking

    private func loadEmailTargets() async {
        guard let token = session.activeToken else { return }
        isLoadingTargets = true
        targetsError = nil
        defer { isLoadingTargets = false }

        do {
            let response = try await session.apiClient.fetchNotificationTargets(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                channel: "email"
            )
            savedTargets = response.targets
            let initial = RequestNotificationSelectionUtils.computeInitialSelection(from: response.targets)
            notifyByEmail = initial.enabled
            selectedEmails = initial.selectedEmails
        } catch {
            targetsError = error.localizedDescription
            notifyByEmail = false
            selectedEmails = []
        }
    }

    private func submitRequest() async {
        guard canSubmit, let token = session.activeToken else { return }

        let payload: CreateRequestPayload
        if meta.mediaType == .movie {
            payload = .movie(
                imdbId: meta.imdbId,
                title: meta.title,
                year: meta.year,
                posterUrl: meta.posterUrl,
                note: note,
                notifyTargets: notifyTargetsPayload
            )
        } else {
            payload = .series(
                imdbId: meta.imdbId,
                title: meta.title,
                year: meta.year,
                posterUrl: meta.posterUrl,
                note: note,
                episodes: selectedEpisodes,
                notifyTargets: notifyTargetsPayload
            )
        }

        let key = idempotencyCoordinator.keyForSubmission(of: payload)
        isSubmitting = true
        submitError = nil
        insufficientCreditsMessage = nil
        defer { isSubmitting = false }

        do {
            let response = try await session.apiClient.createRequest(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: payload,
                idempotencyKey: key
            )
            idempotencyCoordinator.recordSuccess()
            if let summary = response.creditSummary {
                liveStore.applyCreditSummary(summary)
            }
            liveStore.bumpRequestsRevision()
            AppHaptics.success()
            submittedResponse = response
        } catch let apiError as APIError {
            idempotencyCoordinator.recordFailure(apiError)
            AppHaptics.error()
            if let insufficient = CreditUtils.parseInsufficientCreditsError(apiError) {
                await liveStore.refreshCredits()
                insufficientCreditsMessage = CreditUtils.formatInsufficientCreditsDetail(
                    insufficient,
                    serverTimezone: creditSummary?.serverTimezone
                )
            } else {
                submitError = apiError.localizedDescription
            }
        } catch {
            AppHaptics.error()
            submitError = error.localizedDescription
        }
    }
}
