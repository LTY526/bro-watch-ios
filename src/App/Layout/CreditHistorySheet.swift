import SwiftUI

struct CreditHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.registryTheme) private var theme
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore

    let server: ServerProfile

    @State private var summary: CreditSummaryDTO?
    @State private var entries: [CreditLedgerEntryDTO] = []
    @State private var currentPage: Int = 1
    @State private var totalPages: Int = 1
    @State private var loadGeneration: Int = 0
    @State private var isLoading: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var errorMessage: String?

    private var displaySummary: CreditSummaryDTO? {
        summary ?? liveStore.creditSummary
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        InlineStatusBanner(
                            message: errorMessage,
                            style: .warning,
                            actionTitle: "Retry"
                        ) {
                            Task { await loadPage(1, replace: true) }
                        }
                    }

                    if let displaySummary {
                        summaryHeroCard(displaySummary)
                    } else if isLoading {
                        ProgressView()
                            .tint(Color.watchAccent)
                            .padding(.vertical, 32)
                    }

                    ledgerCard
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
            .refreshable {
                await loadPage(1, replace: true)
            }
            .navigationTitle("Request Credits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("credits.doneButton")
                }
            }
        }
        .tint(Color.watchAccent)
        .accessibilityIdentifier("credits.sheet")
        .task {
            summary = liveStore.creditSummary
            if !liveStore.creditsEnabled && liveStore.creditSummary != nil {
                dismiss()
                return
            }
            await loadPage(1, replace: true)
        }
        .onChange(of: liveStore.creditsEnabled) { _, enabled in
            if !enabled {
                dismiss()
            }
        }
        .onChange(of: liveStore.creditsRevision) { _, _ in
            guard liveStore.creditsEnabled else {
                dismiss()
                return
            }
            Task { await loadPage(1, replace: false, silent: true) }
        }
    }

    private func summaryHeroCard(_ summary: CreditSummaryDTO) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("CURRENT BALANCE")
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(Color.watchHeroHighlight.opacity(0.85))

                    if summary.unlimited {
                        HStack(spacing: 8) {
                            Text("Unlimited")
                                .font(.title.weight(.bold))
                                .foregroundStyle(.white)
                            Text("ADMIN")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.watchHeroSurface)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.watchHeroHighlight, in: Capsule())
                        }
                    } else {
                        let balance = summary.balance ?? 0
                        let daily = summary.dailyAllowance ?? summary.defaultDailyCredits
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(balance)")
                                .font(.largeTitle.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                            Text("/ \(daily) daily")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.watchHeroHighlight)
                            if summary.dailyAllowanceOverride != nil {
                                Text("OVERRIDE")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.watchHeroSurface)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.watchHeroHighlight, in: Capsule())
                                    .accessibilityIdentifier("credits.overrideBadge")
                            }
                        }
                    }
                }

                Spacer()

                Image(systemName: summary.unlimited ? "infinity.circle.fill" : "sparkles")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.watchHeroHighlight)
                    .frame(width: 48, height: 48)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
            }

            if summary.unlimited {
                Text("Admin accounts have unlimited request credits and do not consume daily allowances.")
                    .font(.caption)
                    .foregroundStyle(Color.watchHeroHighlight.opacity(0.92))
            } else {
                let daily = summary.dailyAllowance ?? summary.defaultDailyCredits
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.watchHeroHighlight)
                            Text("Next refill: \(CreditUtils.formatRefillCountdown(nextRefillAt: summary.nextRefillAt, serverTimezone: summary.serverTimezone, now: context.date))")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.watchHeroHighlight.opacity(0.95))
                        }
                        Text("Tops up to \(daily) if below daily allowance.")
                            .font(.caption2)
                            .foregroundStyle(Color.watchHeroHighlight.opacity(0.82))
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.watchHeroSurface, in: shape)
        .overlay {
            shape.stroke(Color.watchHeroHighlight.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("credits.summaryCard")
    }

    private var ledgerCard: some View {
        EditorialCardContainer(
            title: "Credit Ledger",
            trailing: entries.isEmpty ? nil : "\(entries.count) shown"
        ) {
            if isLoading && entries.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                        .tint(Color.watchAccent)
                    Spacer()
                }
                .padding(.vertical, 20)
            } else if entries.isEmpty {
                EditorialEmptyStateCard(
                    systemImage: "sparkles",
                    title: "No Credit Activity Yet",
                    subtitle: "Credit grants, daily refills, and request spends will appear here.",
                    inSurface: false
                )
                .accessibilityIdentifier("credits.emptyLedger")
            } else {
                VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                    ForEach(entries) { entry in
                        CreditLedgerRow(
                            entry: entry,
                            serverTimezone: displaySummary?.serverTimezone,
                            identifierPrefix: "credits.ledgerRow"
                        )
                    }

                    if currentPage < totalPages {
                        Button {
                            Task { await loadPage(currentPage + 1, replace: false) }
                        } label: {
                            HStack(spacing: 8) {
                                if isLoadingMore {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Text(isLoadingMore ? "Loading…" : "Load More")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.registryOutline)
                        .disabled(isLoadingMore || isLoading)
                        .padding(.top, 4)
                        .accessibilityIdentifier("credits.loadMoreButton")
                    }
                }
            }
        }
    }

    private func loadPage(_ page: Int, replace: Bool, silent: Bool = false) async {
        guard let token = session.activeToken else { return }
        if !replace && page > 1 && isLoadingMore { return }

        loadGeneration += 1
        let gen = loadGeneration
        if !silent {
            errorMessage = nil
        }

        if replace {
            isLoading = true
            isLoadingMore = false
        } else if page > 1 {
            isLoadingMore = true
        }

        defer {
            if gen == loadGeneration {
                isLoading = false
                isLoadingMore = false
            }
        }

        do {
            let response = try await session.apiClient.fetchMyCredits(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                page: page,
                pageSize: CreditUtils.defaultLedgerPageSize
            )
            guard gen == loadGeneration else { return }
            summary = response.summary
            liveStore.applyCreditSummary(response.summary, bumpRevision: false)
            if !response.summary.enabled {
                dismiss()
                return
            }
            totalPages = max(1, response.pagination.totalPages)
            currentPage = CreditUtils.resolvedCurrentPage(
                existingPage: currentPage,
                responsePage: response.pagination.page,
                totalPages: totalPages,
                replace: replace
            )
            if replace {
                entries = CreditUtils.mergeLedgerEntries(existing: [], incoming: response.entries)
            } else {
                entries = CreditUtils.mergeLedgerEntries(existing: entries, incoming: response.entries)
            }
            errorMessage = nil
        } catch {
            guard gen == loadGeneration else { return }
            if !silent {
                errorMessage = error.localizedDescription
            }
        }
    }
}
