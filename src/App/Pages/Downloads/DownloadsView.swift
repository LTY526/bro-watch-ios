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
                    bannerRow(text: feedback, icon: "checkmark.circle.fill", tint: .green, identifier: "downloads.feedbackBanner")
                }

                if let actionError = store.actionError {
                    bannerRow(text: actionError, icon: "exclamationmark.triangle.fill", tint: .red, identifier: "downloads.actionErrorBanner")
                }

                if segment == .active, let activeError = store.activeError {
                    bannerRow(text: activeError, icon: "exclamationmark.triangle.fill", tint: .red, identifier: "downloads.activeErrorBanner")
                }

                if segment == .history, let historyError = store.historyError {
                    bannerRow(text: historyError, icon: "exclamationmark.triangle.fill", tint: .red, identifier: "downloads.historyErrorBanner")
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
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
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

            Button {
                AppHaptics.selection()
                Task { await store.refreshAll() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.watchAccent)
            }
            .buttonStyle(.plain)
            .disabled(store.isLoadingActive || store.isLoadingHistory)
            .accessibilityIdentifier("downloads.refreshButton")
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
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("downloads.titleLink.\(dl.id)")

                            if dl.mediaType == .series && dl.seasonKey >= 0 && dl.episodeKey >= 0 {
                                Text(WatchFormatting.episodeCode(season: dl.seasonKey, episode: dl.episodeKey))
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(Color.watchAccent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.watchAccent.opacity(0.14), in: Capsule())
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
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                        .font(.caption.weight(.semibold))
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
                        .font(.caption.weight(.semibold))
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
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.registryDestructive)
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
                        .font(.caption.weight(.semibold))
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
                        .font(.caption.weight(.semibold))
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

        return Text(status.displayLabel.uppercased())
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(tint.opacity(0.14), in: Capsule())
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
        EditorialCardContainer(
            title: segment == .active ? "No Active Downloads" : "No Download History"
        ) {
            VStack(spacing: 10) {
                Image(systemName: segment == .active ? "arrow.down.circle" : "clock.arrow.circlepath")
                    .font(.title2)
                    .foregroundStyle(Color.watchAccent)
                Text(
                    segment == .active
                        ? "Queue a title from Discover or fulfill a pending request to monitor live aria2 transfers here."
                        : "Completed, failed, and cancelled transfers will appear here."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
        .accessibilityIdentifier("downloads.emptyState")
    }

    private func bannerRow(text: String, icon: String, tint: Color, identifier: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                store.clearBanners()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .editorialInsetSubCard(highlighted: tint == .orange)
        .accessibilityIdentifier(identifier)
    }

    private var liveIndicatorColor: Color {
        switch liveStore.connectionState {
        case .connected: .green
        case .connecting, .reconnecting: .orange
        case .paused, .disconnected: .secondary
        }
    }
}
