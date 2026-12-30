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
            VStack(spacing: BroLayoutMetrics.sectionSpacing) {
                filterBar

                if let feedbackMessage {
                    BroInlineStatusBanner(
                        message: feedbackMessage,
                        style: .success,
                        onDismiss: { self.feedbackMessage = nil }
                    )
                    .accessibilityIdentifier("admin.outbox.feedbackBanner")
                }

                if let loadError {
                    BroInlineStatusBanner(message: loadError, style: .error)
                        .accessibilityIdentifier("admin.outbox.errorBanner")
                }

                if isLoading && jobs.isEmpty {
                    BroCardContainer(title: "Outbox Jobs") {
                        ProgressView("Loading jobs…")
                            .tint(BroColor.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                } else if jobs.isEmpty {
                    ContentUnavailableView(
                        "No \(selectedFilter.title) Jobs",
                        systemImage: "paperplane.fill",
                        description: Text("No background jobs match the \(selectedFilter.title.lowercased()) filter.")
                    )
                    .padding(.vertical, BroSpacing.xxl)
                    .accessibilityIdentifier("admin.outbox.emptyState")
                } else {
                    BroCardContainer(
                        title: "Outbox Jobs",
                        trailing: "\(jobs.count) shown",
                        footer: "Failed and dead jobs can be manually requeued."
                    ) {
                        VStack(spacing: BroLayoutMetrics.insetRowSpacing) {
                            ForEach(jobs) { job in
                                jobRow(job)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, BroLayoutMetrics.sectionSpacing)
        }
        .background(BroColor.paper.ignoresSafeArea())
        .navigationTitle("Outbox Jobs")
        .navigationBarTitleDisplayMode(.inline)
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
                    BroFilterChip(
                        title: tab.title,
                        isSelected: selectedFilter == tab
                    ) {
                        AppHaptics.selection()
                        selectedFilter = tab
                        Task { await loadJobs(for: tab) }
                    }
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

                BroStatusPill(job.status.displayLabel.uppercased(), tint: statusTint(job.status))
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
                    .foregroundStyle(BroColor.statusNegative)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(BroSpacing.sm)
                    .background(
                        BroColor.statusNegative.opacity(BroOpacity.border),
                        in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                    )
                    .accessibilityIdentifier("admin.outbox.error.\(job.id)")
            }

            if job.status.canRetry {
                Button {
                    Task { await retryJob(job) }
                } label: {
                    Label(isRetrying ? "Retrying…" : "Retry Job", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broOutline)
                .controlSize(.regular)
                .disabled(isRetrying)
                .accessibilityIdentifier("admin.outbox.retry.\(job.id)")
            }
        }
        .padding(12)
        .broInsetSubCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.outbox.job.\(job.id)")
    }

    private func statusTint(_ status: OutboxJobStatus) -> Color {
        switch status {
        case .dead, .failed: BroColor.statusNegative
        case .completed: BroColor.statusPositive
        case .running: BroColor.accent
        case .pending, .unknown: .secondary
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
