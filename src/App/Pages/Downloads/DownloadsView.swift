import SwiftUI

struct DownloadsView: View {
    @Environment(LiveSessionStore.self) private var liveStore

    let user: AuthUser
    let server: ServerProfile
    let store: DownloadsStore

    @State private var segment: DownloadsSegment = .active

    private var currentDownloads: [DownloadDTO] {
        segment == .active ? store.activeDownloads : store.historyDownloads
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                headerStatusRow

                Picker("Downloads View", selection: $segment) {
                    Text("Active (\(store.activeDownloads.count))")
                        .tag(DownloadsSegment.active)
                    Text("History (\(store.historyTotal))")
                        .tag(DownloadsSegment.history)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("downloads.segmentPicker")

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
    }

    private var isInitialLoading: Bool {
        if segment == .active {
            return store.isLoadingActive && store.activeDownloads.isEmpty
        }
        return store.isLoadingHistory && store.historyDownloads.isEmpty
    }

    // MARK: - Subviews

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
                Button {
                    AppHaptics.selection()
                    Task {
                        let ok = await store.retryDownload(id: dl.id)
                        if ok {
                            AppHaptics.success()
                            segment = .active
                        } else {
                            AppHaptics.error()
                        }
                    }
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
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
        default: Color.watchAccent
        }
    }

    private var emptyStateCard: some View {
        EditorialEmptyStateCard(
            systemImage: segment == .active ? "arrow.down.circle" : "clock.arrow.circlepath",
            title: segment == .active ? "No Active Downloads" : "No Download History",
            subtitle: segment == .active
                ? "Queue a title from Discover or fulfill a pending request to monitor live aria2 transfers here."
                : "Completed, failed, and cancelled transfers will appear here."
        )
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
