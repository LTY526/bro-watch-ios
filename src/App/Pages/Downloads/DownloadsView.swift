import SwiftUI

struct DownloadsView: View {
    @Environment(LiveSessionStore.self) private var liveStore

    let user: AuthUser
    let server: ServerProfile
    let store: DownloadsStore

    @State private var segment: DownloadsSegment = .active
    @State private var directURLRetryTarget: DownloadDTO?

    private var currentDownloads: [DownloadDTO] {
        segment == .active ? store.filteredActiveDownloads : store.historyDownloads
    }

    private var selectedProviderFilterLabel: String? {
        guard let selectedID = store.selectedProviderFilter else { return nil }
        if let option = store.activeProviderFilterOptions.first(where: { $0.id == selectedID }) {
            return option.label
        }
        return ExternalFulfillmentUtils.formatFallbackProviderLabel(selectedID)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                headerStatusRow

                Picker("Downloads View", selection: $segment) {
                    Text("Active (\(store.filteredActiveDownloads.count))")
                        .tag(DownloadsSegment.active)
                    Text("History (\(store.historyTotal))")
                        .tag(DownloadsSegment.history)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("downloads.segmentPicker")

                providerFilterSection

                if let feedback = store.feedbackMessage {
                    InlineStatusBanner(
                        message: feedback,
                        style: .success,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("downloads.feedbackBanner")
                }

                if let actionError = store.actionError {
                    InlineStatusBanner(
                        message: actionError,
                        style: .error,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("downloads.actionErrorBanner")
                }

                if segment == .active, let activeError = store.activeError {
                    InlineStatusBanner(
                        message: activeError,
                        style: .error,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("downloads.activeErrorBanner")
                }

                if segment == .history, let historyError = store.historyError {
                    InlineStatusBanner(
                        message: historyError,
                        style: .error,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("downloads.historyErrorBanner")
                }

                if segment == .history && store.historyTotal > 0 {
                    Text("Removing a history entry deletes only the queue record — downloaded media files remain untouched.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if isInitialLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(Color.watchAccent)
                        Text(segment == .active ? "Loading active transfers…" : "Loading download history…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                } else if currentDownloads.isEmpty {
                    emptyStateCard
                } else {
                    ForEach(currentDownloads) { download in
                        downloadCard(download)
                            .onAppear {
                                if segment == .history,
                                   download.id == store.historyDownloads.last?.id,
                                   store.hasMoreHistory {
                                    Task { await store.loadNextHistoryPage() }
                                }
                            }
                    }

                    if segment == .history && store.hasMoreHistory {
                        Button {
                            Task { await store.loadNextHistoryPage() }
                        } label: {
                            HStack(spacing: 8) {
                                if store.isLoadingMoreHistory {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Text(store.isLoadingMoreHistory ? "Loading…" : "Load More History")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.registryOutline)
                        .disabled(store.isLoadingMoreHistory)
                        .accessibilityIdentifier("downloads.loadMoreButton")
                    }
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.top, EditorialLayoutMetrics.sectionSpacing)
            .padding(.bottom, EditorialLayoutMetrics.tabBarScrollClearance)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Downloads")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: TitleRouteTarget.self) { target in
            TitleDetailView(
                user: user,
                server: server,
                mediaType: target.mediaType,
                imdbId: target.imdbId,
                previewTitle: target.title,
                previewPosterUrl: target.posterUrl,
                onSearchPerson: { _ in }
            )
        }
        .refreshable {
            await store.refreshAll()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("downloads.root")
        .task {
            await store.loadProvidersIfNeeded()
            await store.loadInitialActiveIfNeeded()
            await store.loadInitialHistoryIfNeeded()
        }
        .onChange(of: segment) { _, next in
            AppHaptics.selection()
            if next == .history {
                Task { await store.refreshHistoryPageOne(silent: !store.historyDownloads.isEmpty) }
            } else {
                Task { await store.refreshActive(silent: !store.activeDownloads.isEmpty) }
            }
        }
        .sheet(item: $directURLRetryTarget) { target in
            DirectURLRetrySheet(
                download: target,
                providerLabel: ExternalFulfillmentUtils.providerBadgeLabel(
                    for: target.sourceProvider,
                    providerMap: store.providerMap
                ) ?? "Direct URL",
                store: store
            ) {
                segment = .active
            }
        }
    }

    private var isInitialLoading: Bool {
        if segment == .active {
            return store.isLoadingActive && store.activeDownloads.isEmpty
        }
        return store.isLoadingHistory && store.historyDownloads.isEmpty
    }

    // MARK: - Subviews

    @ViewBuilder
    private var providerFilterSection: some View {
        if segment == .history && store.isLegacyFallbackMode {
            InlineStatusBanner(
                message: "Filtering download history by provider requires bro-watch v0.5.0 or newer.",
                style: .info
            )
            .accessibilityIdentifier("downloads.historyLegacyFilterNote")
        } else if !store.activeProviderFilterOptions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    EditorialFilterChip(
                        title: "All",
                        count: segment == .active ? store.activeDownloads.count : nil,
                        isSelected: store.selectedProviderFilter == nil
                    ) {
                        AppHaptics.selection()
                        Task { await store.setProviderFilter(nil) }
                    }
                    .accessibilityIdentifier("downloads.providerFilter.all")

                    ForEach(store.activeProviderFilterOptions) { option in
                        EditorialFilterChip(
                            title: option.label,
                            systemImage: option.sfSymbolName,
                            count: segment == .active ? option.activeCount : nil,
                            isSelected: store.selectedProviderFilter == option.id
                        ) {
                            AppHaptics.selection()
                            Task { await store.setProviderFilter(option.id) }
                        }
                        .accessibilityIdentifier("downloads.providerFilter.\(option.id)")
                    }
                }
                .padding(.vertical, 2)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("downloads.providerFilterBar")
        }
    }

    private var headerStatusRow: some View {
        HStack {
            HStack(spacing: 6) {
                Circle()
                    .fill(liveIndicatorColor)
                    .frame(width: 8, height: 8)
                Text(liveStore.connectionState.statusLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.watchCard, in: Capsule())
            .overlay {
                Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            }
            .accessibilityIdentifier("downloads.liveStatusPill")

            Spacer()
        }
    }

    private func downloadCard(_ dl: DownloadDTO) -> some View {
        let percent = DownloadUtils.computePercent(for: dl)
        let isBusy = store.busyDownloadID == dl.id
        let denominator = dl.totalBytes > 0 ? dl.totalBytes : dl.expectedBytes

        return EditorialCardContainer(
            title: dl.mediaType == .series ? "Series Download" : "Movie Download",
            trailing: "#\(dl.id)"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            NavigationLink(
                                value: TitleRouteTarget(
                                    mediaType: dl.mediaType,
                                    imdbId: dl.imdbId,
                                    title: dl.title,
                                    posterUrl: nil
                                )
                            ) {
                                HStack(spacing: 4) {
                                    Text(dl.title)
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("downloads.titleLink.\(dl.id)")

                            if dl.mediaType == .series && dl.seasonKey >= 0 && dl.episodeKey >= 0 {
                                StatusPillBadge(
                                    WatchFormatting.episodeCode(season: dl.seasonKey, episode: dl.episodeKey),
                                    tint: Color.watchAccent
                                )
                            }
                        }

                        let providerBadge = ExternalFulfillmentUtils.providerBadgeInfo(
                            for: dl.sourceProvider,
                            providerMap: store.providerMap
                        )
                        if providerBadge != nil || ExternalFulfillmentUtils.isUncategorizedDownload(dl) {
                            FlowChipsLayout(spacing: 5) {
                                if let providerBadge {
                                    StatusPillBadge(
                                        providerBadge.label.uppercased(),
                                        tint: FulfillmentProviderDTO.color(forAccentToken: providerBadge.accentToken)
                                    )
                                    .accessibilityIdentifier("downloads.providerBadge.\(dl.id)")
                                }
                                if ExternalFulfillmentUtils.isUncategorizedDownload(dl) {
                                    StatusPillBadge("EXTRA", tint: .orange)
                                        .accessibilityIdentifier("downloads.extraBadge.\(dl.id)")
                                }
                            }
                        }

                        if !dl.destinationPath.isEmpty {
                            Text(dl.destinationPath)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: 6)

                    statusPill(dl.status)
                }

                if let errorMessage = dl.errorMessage, !errorMessage.isEmpty {
                    InlineStatusBanner(message: errorMessage, style: .error)
                        .accessibilityIdentifier("downloads.error.\(dl.id)")
                }

                VStack(alignment: .leading, spacing: 5) {
                    ProgressView(value: Double(percent), total: 100)
                        .tint(progressTint(for: dl.status))

                    HStack {
                        Text("\(WatchFormatting.byteSize(dl.downloadedBytes)) / \(WatchFormatting.byteSize(denominator)) (\(percent)%)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)

                        Spacer()

                        Text(DownloadUtils.statusTelemetry(for: dl))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(dl.status == .downloading ? Color.watchAccent : .secondary)
                    }
                }
                .padding(10)
                .editorialInsetSubCard()

                controlsRow(for: dl, isBusy: isBusy)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("downloads.card.\(dl.id)")
    }

    @ViewBuilder
    private func controlsRow(for dl: DownloadDTO, isBusy: Bool) -> some View {
        HStack(spacing: 8) {
            if dl.status == .downloading || dl.status == .queued {
                Button {
                    AppHaptics.selection()
                    Task {
                        let ok = await store.pauseDownload(id: dl.id)
                        ok ? AppHaptics.success() : AppHaptics.error()
                    }
                } label: {
                    Label("Pause", systemImage: "pause.fill")
                }
                .buttonStyle(.registryOutline)
                .controlSize(.small)
                .disabled(isBusy || store.busyDownloadID != nil)
                .accessibilityIdentifier("downloads.pause.\(dl.id)")
            }

            if dl.status == .paused {
                Button {
                    AppHaptics.selection()
                    Task {
                        let ok = await store.resumeDownload(id: dl.id)
                        ok ? AppHaptics.success() : AppHaptics.error()
                    }
                } label: {
                    Label("Resume", systemImage: "play.fill")
                }
                .buttonStyle(.registry)
                .controlSize(.small)
                .disabled(isBusy || store.busyDownloadID != nil)
                .accessibilityIdentifier("downloads.resume.\(dl.id)")
            }

            if dl.status.isActive {
                Button(role: .destructive) {
                    AppHaptics.selection()
                    Task {
                        let ok = await store.cancelDownload(id: dl.id)
                        ok ? AppHaptics.success() : AppHaptics.error()
                    }
                } label: {
                    Label("Cancel", systemImage: "xmark.circle.fill")
                }
                .buttonStyle(.registryOutline)
                .controlSize(.small)
                .disabled(isBusy || store.busyDownloadID != nil)
                .accessibilityIdentifier("downloads.cancel.\(dl.id)")
            }

            if dl.status == .failed || dl.status == .cancelled {
                let needsFreshURL = ExternalFulfillmentUtils.requiresFreshURLRetry(
                    dl,
                    providerMap: store.providerMap
                )
                Button {
                    AppHaptics.selection()
                    if needsFreshURL {
                        directURLRetryTarget = dl
                    } else {
                        Task {
                            let ok = await store.retryDownload(id: dl.id)
                            if ok {
                                AppHaptics.success()
                                segment = .active
                            } else {
                                AppHaptics.error()
                            }
                        }
                    }
                } label: {
                    Label(
                        ExternalFulfillmentUtils.retryButtonLabel(for: dl, providerMap: store.providerMap),
                        systemImage: "arrow.clockwise"
                    )
                }
                .buttonStyle(.registry)
                .controlSize(.small)
                .disabled(isBusy || store.busyDownloadID != nil)
                .accessibilityIdentifier("downloads.retry.\(dl.id)")
            }

            if dl.status.isTerminal {
                Button(role: .destructive) {
                    AppHaptics.selection()
                    Task {
                        let ok = await store.deleteHistory(id: dl.id)
                        ok ? AppHaptics.success() : AppHaptics.error()
                    }
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .buttonStyle(.registryOutline)
                .controlSize(.small)
                .disabled(isBusy || store.busyDownloadID != nil)
                .accessibilityIdentifier("downloads.delete.\(dl.id)")
            }

            Spacer()

            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .tint(Color.watchAccent)
            }
        }
    }

    private func statusPill(_ status: DownloadStatus) -> some View {
        let tint: Color = switch status {
        case .completed: .green
        case .failed: .red
        case .downloading, .validating, .moving: Color.watchAccent
        case .paused: .orange
        case .queued, .cancelled, .unknown: .secondary
        }

        return StatusPillBadge(status.displayLabel.uppercased(), tint: tint)
    }

    private func progressTint(for status: DownloadStatus) -> Color {
        switch status {
        case .completed: .green
        case .failed: .red
        case .paused: .orange
        case .queued: .secondary
        default: Color.watchAccent
        }
    }

    private var emptyStateCard: some View {
        let isFiltered = store.selectedProviderFilter != nil
            && (segment == .active || !store.isLegacyFallbackMode)
        return VStack(spacing: 10) {
            EditorialEmptyStateCard(
                systemImage: segment == .active ? "arrow.down.circle" : "clock.arrow.circlepath",
                title: isFiltered
                    ? "No Matching Downloads"
                    : (segment == .active ? "No Active Downloads" : "No Download History"),
                subtitle: {
                    if isFiltered, let label = selectedProviderFilterLabel {
                        return segment == .active
                            ? "No active transfers for \(label)."
                            : "No download history entries for \(label)."
                    }
                    return segment == .active
                        ? "Queue a title from Discover or fulfill a pending request to monitor live aria2 transfers here."
                        : "Completed, failed, and cancelled transfers will appear here."
                }()
            )

            if isFiltered {
                Button("Show All Providers") {
                    AppHaptics.selection()
                    Task { await store.setProviderFilter(nil) }
                }
                .buttonStyle(.registryOutline)
                .controlSize(.small)
                .accessibilityIdentifier("downloads.clearProviderFilterButton")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("downloads.emptyState")
    }

    private var liveIndicatorColor: Color {
        switch liveStore.connectionState {
        case .connected: .green
        case .connecting, .reconnecting: .orange
        case .paused, .disconnected: .secondary
        }
    }
}

// MARK: - Retry with Fresh URL Sheet (Direct URL Downloads)

private struct DirectURLRetrySheet: View {
    @Environment(\.dismiss) private var dismiss

    let download: DownloadDTO
    let providerLabel: String
    let store: DownloadsStore
    let onRetried: () -> Void

    @State private var draft = DirectURLRetryDraft()
    @State private var headersExpanded: Bool = false
    @State private var validationErrors: [String] = []
    @State private var submitError: String?
    @State private var isSubmitting: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: EditorialLayoutMetrics.sectionSpacing) {
                    EditorialCardContainer(
                        title: "Download #\(download.id)",
                        trailing: providerLabel
                    ) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(download.title)
                                .font(.headline.weight(.bold))
                            if !download.destinationPath.isEmpty {
                                Text(download.destinationPath)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            if let err = download.errorMessage, !err.isEmpty {
                                InlineStatusBanner(message: err, style: .error)
                            }
                        }
                    }

                    EditorialCardContainer(
                        title: "Fresh Replacement URL",
                        footer: "Enter a new http:// or https:// link. Existing destination path, role, and provenance are preserved."
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            TextField("https://cdn.example.com/fresh-link.mp4", text: $draft.url)
                                .font(.subheadline)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("downloads.retrySheet.urlField")

                            Toggle("Skip redirect pre-probe (recommended)", isOn: $draft.skipRedirectResolve)
                                .font(.subheadline.weight(.medium))
                                .tint(Color.watchAccent)
                                .accessibilityIdentifier("downloads.retrySheet.skipRedirectToggle")
                        }
                    }

                    EditorialCardContainer(
                        title: "Optional Request Headers",
                        trailing: headersExpanded ? "Hide" : "Optional"
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            Button {
                                AppHaptics.selection()
                                withAnimation(.snappy(duration: 0.2)) {
                                    headersExpanded.toggle()
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "lock.doc")
                                        .foregroundStyle(Color.watchAccent)
                                    Text("Add User-Agent, Cookie, Referer, or custom headers")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: headersExpanded ? "chevron.up" : "chevron.down")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(10)
                                .frame(minHeight: 44)
                                .editorialInsetSubCard()
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("downloads.retrySheet.headersToggle")

                            if headersExpanded {
                                VStack(alignment: .leading, spacing: 8) {
                                    TextField("User-Agent", text: $draft.userAgent)
                                        .font(.subheadline)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .editorialInsetSubCard()
                                        .accessibilityIdentifier("downloads.retrySheet.userAgentField")

                                    SecureField("Cookie", text: $draft.cookie)
                                        .font(.subheadline)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .editorialInsetSubCard()
                                        .accessibilityIdentifier("downloads.retrySheet.cookieField")

                                    TextField("Referer", text: $draft.referer)
                                        .font(.subheadline)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .editorialInsetSubCard()
                                        .accessibilityIdentifier("downloads.retrySheet.refererField")

                                    TextEditor(text: $draft.customHeaders)
                                        .font(.caption.monospaced())
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .scrollContentBackground(.hidden)
                                        .frame(minHeight: 60)
                                        .padding(6)
                                        .editorialInsetSubCard()
                                        .accessibilityIdentifier("downloads.retrySheet.customHeadersEditor")
                                }
                            }
                        }
                    }

                    if !validationErrors.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(validationErrors, id: \.self) { err in
                                InlineStatusBanner(message: err, style: .error)
                            }
                        }
                        .accessibilityIdentifier("downloads.retrySheet.errorBanner")
                    }

                    if let submitError {
                        InlineStatusBanner(message: submitError, style: .error)
                            .accessibilityIdentifier("downloads.retrySheet.errorBanner")
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Retry with Fresh URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isSubmitting)
                }
            }
            .safeAreaInset(edge: .bottom) {
                EditorialStickyFooterBar {
                    Button {
                        Task { await submitRetry() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Re-queueing…")
                            } else {
                                Label("Retry Download", systemImage: "arrow.clockwise")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .controlSize(.large)
                    .disabled(isSubmitting || draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("downloads.retrySheet.submitButton")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("downloads.retrySheet.root")
        }
        .tint(Color.watchAccent)
        .interactiveDismissDisabled(isSubmitting)
    }

    private func submitRetry() async {
        validationErrors = []
        submitError = nil

        let built = ExternalFulfillmentUtils.buildDirectURLRetryPayload(draft)
        guard let payload = built.payload else {
            validationErrors = built.errors
            AppHaptics.error()
            return
        }

        isSubmitting = true
        defer { isSubmitting = false }

        let ok = await store.retryDownload(id: download.id, payload: payload)
        if ok {
            AppHaptics.success()
            onRetried()
            dismiss()
        } else {
            AppHaptics.error()
            submitError = store.actionError ?? "Failed to retry download."
        }
    }
}
