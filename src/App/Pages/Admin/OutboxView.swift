import SwiftUI

struct OutboxView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile

    @State private var selectedFilter: OutboxFilterTab = .active
    @State private var jobs: [OutboxJobDTO] = []
    @State private var isLoading: Bool = false
    @State private var loadError: String?
    @State private var feedbackMessage: String?
    @State private var retryingJobIDs: Set<Int> = []
    @State private var loadGeneration: Int = 0

    var body: some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                filterBar

                if let feedbackMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.watchAccent)
                        Text(feedbackMessage)
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .editorialInsetSubCard(highlighted: true)
                    .accessibilityIdentifier("admin.outbox.feedbackBanner")
                }

                if let loadError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(loadError)
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.outbox.errorBanner")
                }

                if isLoading && jobs.isEmpty {
                    EditorialCardContainer(title: "Outbox Jobs") {
                        ProgressView("Loading jobs…")
                            .tint(Color.watchAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                } else if jobs.isEmpty {
                    EditorialCardContainer(title: "Outbox Jobs", trailing: selectedFilter.title) {
                        Text("No background jobs match the \(selectedFilter.title.lowercased()) filter.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.outbox.emptyState")
                    }
                } else {
                    EditorialCardContainer(
                        title: "Outbox Jobs",
                        trailing: "\(jobs.count) shown",
                        footer: "Failed and dead jobs can be manually requeued."
                    ) {
                        VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                            ForEach(jobs) { job in
                                jobRow(job)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Outbox Jobs")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await loadJobs(for: selectedFilter) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading)
                .accessibilityLabel("Refresh outbox jobs")
                .accessibilityIdentifier("admin.outbox.refreshButton")
            }
        }
        .refreshable {
            await loadJobs(for: selectedFilter)
        }
        .task {
            await loadJobs(for: selectedFilter)
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(OutboxFilterTab.allCases) { tab in
                    let isSelected = selectedFilter == tab
                    Button {
                        AppHaptics.selection()
                        selectedFilter = tab
                        Task { await loadJobs(for: tab) }
                    } label: {
                        Text(tab.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isSelected ? Color.watchOnAccent : Color.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                isSelected ? Color.watchAccent : Color.watchCard,
                                in: Capsule()
                            )
                            .overlay {
                                Capsule().stroke(
                                    isSelected ? Color.watchAccent : Color.primary.opacity(0.08),
                                    lineWidth: 1
                                )
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("admin.outbox.filter.\(tab.rawValue)")
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func jobRow(_ job: OutboxJobDTO) -> some View {
        let isRetrying = retryingJobIDs.contains(job.id)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text("#\(job.id) · \(job.eventType)")
                    .font(.caption.weight(.bold))
                    .monospaced()
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text(job.status.displayLabel.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(statusForeground(job.status))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(statusBackground(job.status), in: Capsule())
            }

            HStack(spacing: 10) {
                Text("Attempts: \(job.attempts) / \(job.maxAttempts)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Text("Updated \(CreditUtils.formatLedgerTimestamp(epochMs: job.updatedAt))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let dedupeKey = job.dedupeKey, !dedupeKey.isEmpty {
                Text("Key: \(dedupeKey)")
                    .font(.caption2)
                    .monospaced()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let lastError = job.lastError, !lastError.isEmpty {
                Text(lastError)
                    .font(.caption2)
                    .monospaced()
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityIdentifier("admin.outbox.error.\(job.id)")
            }

            if job.status.canRetry {
                Button {
                    Task { await retryJob(job) }
                } label: {
                    Label(isRetrying ? "Retrying…" : "Retry Job", systemImage: "arrow.counterclockwise")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .disabled(isRetrying)
                .accessibilityIdentifier("admin.outbox.retry.\(job.id)")
            }
        }
        .padding(12)
        .editorialInsetSubCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.outbox.job.\(job.id)")
    }

    private func statusForeground(_ status: OutboxJobStatus) -> Color {
        switch status {
        case .dead, .failed: .red
        case .completed: .green
        case .running: Color.watchAccent
        case .pending, .unknown: .secondary
        }
    }

    private func statusBackground(_ status: OutboxJobStatus) -> Color {
        switch status {
        case .dead, .failed: Color.red.opacity(0.14)
        case .completed: Color.green.opacity(0.14)
        case .running: Color.watchAccent.opacity(0.14)
        case .pending, .unknown: Color.primary.opacity(0.08)
        }
    }

    // MARK: - API

    private func loadJobs(for filter: OutboxFilterTab) async {
        guard let token = session.activeToken else { return }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        defer {
            if generation == loadGeneration {
                isLoading = false
            }
        }

        do {
            let response = try await session.apiClient.fetchOutboxJobs(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                statusQuery: filter.statusQuery
            )
            guard generation == loadGeneration else { return }
            jobs = response.jobs
            loadError = nil
        } catch {
            guard generation == loadGeneration else { return }
            loadError = error.localizedDescription
        }
    }

    private func retryJob(_ job: OutboxJobDTO) async {
        guard let token = session.activeToken, !retryingJobIDs.contains(job.id) else { return }
        retryingJobIDs.insert(job.id)
        feedbackMessage = nil
        loadError = nil
        defer { retryingJobIDs.remove(job.id) }

        do {
            let response = try await session.apiClient.retryOutboxJob(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                id: job.id
            )
            if selectedFilter.matches(response.job.status) {
                jobs = jobs.map { $0.id == response.job.id ? response.job : $0 }
            } else {
                jobs.removeAll { $0.id == response.job.id }
            }
            feedbackMessage = "Requeued job #\(job.id) (\(job.eventType))."
            AppHaptics.success()
        } catch {
            loadError = error.localizedDescription
        }
    }
}
