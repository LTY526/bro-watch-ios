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
            LazyVStack(spacing: BroLayoutMetrics.sectionSpacing) {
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
                    BroInlineStatusBanner(
                        message: feedback,
                        style: .success,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("downloads.feedbackBanner")
                }

                if let actionError = store.actionError {
                    BroInlineStatusBanner(
                        message: actionError,
                        style: .error,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("downloads.actionErrorBanner")
                }

                if segment == .active, let activeError = store.activeError {
                    BroInlineStatusBanner(
                        message: activeError,
                        style: .error,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("downloads.activeErrorBanner")
                }

                if segment == .history, let historyError = store.historyError {
                    BroInlineStatusBanner(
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
                            .tint(BroColor.accent)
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
                        .buttonStyle(.broOutline)
                        .disabled(store.isLoadingMoreHistory)
                        .accessibilityIdentifier("downloads.loadMoreButton")
                    }
                }
            }
            .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
            .padding(.top, BroLayoutMetrics.sectionSpacing)
            .padding(.bottom, BroLayoutMetrics.tabBarScrollClearance)
        }
        .background(BroColor.paper.ignoresSafeArea())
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
            BroInlineStatusBanner(
                message: "Filtering download history by provider requires bro-watch v0.5.0 or newer.",
                style: .info
            )
            .accessibilityIdentifier("downloads.historyLegacyFilterNote")
        } else if !store.activeProviderFilterOptions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    BroFilterChip(
                        title: "All",
                        count: segment == .active ? store.activeDownloads.count : nil,
                        isSelected: store.selectedProviderFilter == nil
                    ) {
                        AppHaptics.selection()
                        Task { await store.setProviderFilter(nil) }
                    }
                    .accessibilityIdentifier("downloads.providerFilter.all")

                    ForEach(store.activeProviderFilterOptions) { option in
                        BroFilterChip(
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
            .background(BroColor.card, in: Capsule())
            .overlay {
                Capsule().strokeBorder(BroColor.border, lineWidth: BroBorder.standard)
            }
            .accessibilityIdentifier("downloads.liveStatusPill")

            Spacer()
        }
    }

    private func downloadCard(_ dl: DownloadDTO) -> some View {
        let percent = DownloadUtils.computePercent(for: dl)
        let isBusy = store.busyDownloadID == dl.id
        let denominator = dl.totalBytes > 0 ? dl.totalBytes : dl.expectedBytes

        return BroCardContainer(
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
                                BroStatusPill(
                                    WatchFormatting.episodeCode(season: dl.seasonKey, episode: dl.episodeKey),
                                    tint: BroColor.accent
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
                                    BroStatusPill(
                                        providerBadge.label.uppercased(),
                                        tint: FulfillmentProviderDTO.color(forAccentToken: providerBadge.accentToken)
                                    )
                                    .accessibilityIdentifier("downloads.providerBadge.\(dl.id)")
                                }
                                if ExternalFulfillmentUtils.isUncategorizedDownload(dl) {
                                    BroStatusPill("EXTRA", tint: BroColor.statusWarning)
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
                    BroInlineStatusBanner(message: errorMessage, style: .error)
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
                            .foregroundStyle(dl.status == .downloading ? BroColor.accent : .secondary)
                    }
                }
                .padding(10)
                .broInsetSubCard()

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
                .buttonStyle(.broOutline)
                .controlSize(.regular)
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
                .buttonStyle(.bro)
                .controlSize(.regular)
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
                .buttonStyle(.broOutline)
                .controlSize(.regular)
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
                .buttonStyle(.bro)
                .controlSize(.regular)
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
                .buttonStyle(.broOutline)
                .controlSize(.regular)
                .disabled(isBusy || store.busyDownloadID != nil)
                .accessibilityIdentifier("downloads.delete.\(dl.id)")
            }

            Spacer()

            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .tint(BroColor.accent)
            }
        }
    }

    private func statusPill(_ status: DownloadStatus) -> some View {
        let tint: Color = switch status {
        case .completed: BroColor.statusPositive
        case .failed: BroColor.statusNegative
        case .downloading, .validating, .moving: BroColor.accent
        case .paused: BroColor.statusWarning
        case .queued, .cancelled, .unknown: .secondary
        }

        return BroStatusPill(status.displayLabel.uppercased(), tint: tint)
    }

    private func progressTint(for status: DownloadStatus) -> Color {
        switch status {
        case .completed: BroColor.statusPositive
        case .failed: BroColor.statusNegative
        case .paused: BroColor.statusWarning
        case .queued: .secondary
        default: BroColor.accent
        }
    }

    private var emptyStateCard: some View {
        let isFiltered = store.selectedProviderFilter != nil
            && (segment == .active || !store.isLegacyFallbackMode)
        let descriptionText: String = {
            if isFiltered, let label = selectedProviderFilterLabel {
                return segment == .active
                    ? "No active transfers for \(label)."
                    : "No download history entries for \(label)."
            }
            return segment == .active
                ? "Queue a title from Discover or fulfill a pending request to monitor live aria2 transfers here."
                : "Completed, failed, and cancelled transfers will appear here."
        }()

        return ContentUnavailableView {
            Label(
                isFiltered
                    ? "No Matching Downloads"
                    : (segment == .active ? "No Active Downloads" : "No Download History"),
                systemImage: segment == .active ? "arrow.down.circle" : "clock.arrow.circlepath"
            )
        } description: {
            Text(descriptionText)
        } actions: {
            if isFiltered {
                Button("Show All Providers") {
                    AppHaptics.selection()
                    Task { await store.setProviderFilter(nil) }
                }
                .buttonStyle(.broOutline)
                .controlSize(.regular)
                .accessibilityIdentifier("downloads.clearProviderFilterButton")
            }
        }
        .padding(.vertical, BroSpacing.xxl)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("downloads.emptyState")
    }

    private var liveIndicatorColor: Color {
        switch liveStore.connectionState {
        case .connected: BroColor.statusPositive
        case .connecting, .reconnecting: BroColor.statusWarning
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
                VStack(alignment: .leading, spacing: BroLayoutMetrics.sectionSpacing) {
                    BroCardContainer(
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
                                BroInlineStatusBanner(message: err, style: .error)
                            }
                        }
                    }

                    BroCardContainer(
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
                                .broInsetSubCard()
                                .accessibilityIdentifier("downloads.retrySheet.urlField")

                            Toggle("Skip redirect pre-probe (recommended)", isOn: $draft.skipRedirectResolve)
                                .font(.subheadline.weight(.medium))
                                .tint(BroColor.accent)
                                .accessibilityIdentifier("downloads.retrySheet.skipRedirectToggle")
                        }
                    }

                    BroCardContainer(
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
                                        .foregroundStyle(BroColor.accent)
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
                                .broInsetSubCard()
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
                                        .broInsetSubCard()
                                        .accessibilityIdentifier("downloads.retrySheet.userAgentField")

                                    SecureField("Cookie", text: $draft.cookie)
                                        .font(.subheadline)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .broInsetSubCard()
                                        .accessibilityIdentifier("downloads.retrySheet.cookieField")

                                    TextField("Referer", text: $draft.referer)
                                        .font(.subheadline)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .broInsetSubCard()
                                        .accessibilityIdentifier("downloads.retrySheet.refererField")

                                    TextEditor(text: $draft.customHeaders)
                                        .font(.caption.monospaced())
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .scrollContentBackground(.hidden)
                                        .frame(minHeight: 60)
                                        .padding(6)
                                        .broInsetSubCard()
                                        .accessibilityIdentifier("downloads.retrySheet.customHeadersEditor")
                                }
                            }
                        }
                    }

                    if !validationErrors.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(validationErrors, id: \.self) { err in
                                BroInlineStatusBanner(message: err, style: .error)
                            }
                        }
                        .accessibilityIdentifier("downloads.retrySheet.errorBanner")
                    }

                    if let submitError {
                        BroInlineStatusBanner(message: submitError, style: .error)
                            .accessibilityIdentifier("downloads.retrySheet.errorBanner")
                    }
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, BroLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(BroColor.paper.ignoresSafeArea())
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
                BroStickyFooterBar {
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
                    .buttonStyle(.bro)
                    .controlSize(.large)
                    .disabled(isSubmitting || draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("downloads.retrySheet.submitButton")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("downloads.retrySheet.root")
        }
        .tint(BroColor.accent)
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
