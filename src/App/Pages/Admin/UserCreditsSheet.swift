import SwiftUI

struct UserCreditsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthSessionStore.self) private var session

    let targetUser: UserDTO
    let server: ServerProfile
    let onSummaryUpdated: (CreditSummaryDTO) -> Void

    @State private var summary: CreditSummaryDTO?
    @State private var entries: [CreditLedgerEntryDTO] = []
    @State private var pagination: PaginationMeta?
    @State private var isLoading: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var loadGeneration: Int = 0
    @State private var loadError: String?

    @State private var adjustDeltaInput: String = ""
    @State private var adjustNoteInput: String = ""
    @State private var adjustError: String?
    @State private var isSavingAdjust: Bool = false

    @State private var overrideInput: String = ""
    @State private var overrideError: String?
    @State private var isSavingOverride: Bool = false
    @State private var feedbackMessage: String?

    private var isAdminTarget: Bool { targetUser.role == .admin }
    private var currentBalance: Int { summary?.balance ?? targetUser.credits?.balance ?? 0 }

    private var adjustPreview: (delta: Int, nextBalance: Int)? {
        let trimmed = adjustDeltaInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if case .success(let value) = UserAdminUtils.validateCreditAdjustment(trimmed, currentBalance: currentBalance) {
            return value
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if let feedbackMessage {
                        InlineStatusBanner(
                            message: feedbackMessage,
                            style: .success,
                            onDismiss: { self.feedbackMessage = nil }
                        )
                        .accessibilityIdentifier("admin.userCredits.feedbackBanner")
                    }

                    if let loadError {
                        InlineStatusBanner(message: loadError, style: .error)
                    }

                    summaryCard

                    if !isAdminTarget {
                        adjustCard
                        overrideCard
                    }

                    ledgerCard
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.watchPaper.ignoresSafeArea())
            .refreshable {
                await loadPage(1, replace: true)
            }
            .navigationTitle("\(targetUser.username) Credits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("admin.userCredits.doneButton")
                }
            }
            .keyboardDoneToolbar()
            .task {
                if let initial = targetUser.credits {
                    summary = initial
                    if let override = initial.dailyAllowanceOverride {
                        overrideInput = String(override)
                    }
                }
                await loadPage(1, replace: true)
            }
        }
        .tint(Color.watchAccent)
    }

    private var summaryCard: some View {
        EditorialCardContainer(title: "Current Balance") {
            if let summary {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(summary.unlimited ? "∞ Unlimited" : "\(summary.balance ?? 0) / \(summary.dailyAllowance ?? summary.defaultDailyCredits)")
                            .font(.title2.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Color.watchAccent)

                        Spacer()

                        if let override = summary.dailyAllowanceOverride {
                            StatusPillBadge("Override: \(override)/day", tint: Color.watchAccent)
                        }
                    }

                    if !summary.unlimited {
                        TimelineView(.periodic(from: .now, by: 60)) { timeline in
                            Text(CreditUtils.formatRefillCountdown(
                                nextRefillAt: summary.nextRefillAt,
                                serverTimezone: summary.serverTimezone,
                                now: timeline.date
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        let daily = summary.dailyAllowance ?? summary.defaultDailyCredits
                        Text("Tops up to \(daily) if below daily allowance.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .editorialInsetSubCard()
            } else {
                ProgressView()
                    .tint(Color.watchAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
        .accessibilityIdentifier("admin.userCredits.summaryCard")
    }

    private var adjustCard: some View {
        EditorialCardContainer(
            title: "Manual Adjustment",
            footer: "Use positive values to grant credits or negative values to deduct (balance cannot drop below 0)."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if let adjustError {
                    InlineStatusBanner(message: adjustError, style: .error)
                }

                HStack(spacing: 8) {
                    ForEach(UserAdminUtils.adjustPresets, id: \.self) { preset in
                        Button {
                            AppHaptics.selection()
                            adjustDeltaInput = preset > 0 ? "+\(preset)" : "\(preset)"
                            adjustError = nil
                        } label: {
                            Text(preset > 0 ? "+\(preset)" : "\(preset)")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .editorialInsetSubCard(highlighted: adjustDeltaInput == (preset > 0 ? "+\(preset)" : "\(preset)"))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("admin.userCredits.preset.\(preset)")
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Credit Delta")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("Delta (e.g. +5 or -2)", text: $adjustDeltaInput)
                        .font(.subheadline)
                        .keyboardType(.numbersAndPunctuation)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.userCredits.deltaField")
                }

                if let preview = adjustPreview {
                    Text("Resulting balance: \(currentBalance) → \(preview.nextBalance)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.watchAccent)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Note (Optional)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("Optional note (e.g. Weekend bonus)", text: $adjustNoteInput)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.userCredits.noteField")
                }

                Button {
                    Task { await submitAdjust() }
                } label: {
                    Text(isSavingAdjust ? "Applying…" : "Apply Adjustment")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .controlSize(.large)
                .disabled(isSavingAdjust || adjustDeltaInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("admin.userCredits.applyAdjustButton")
            }
        }
    }

    private var overrideCard: some View {
        EditorialCardContainer(
            title: "Daily Allowance Override",
            footer: "Leave blank to inherit the server default (\(summary?.defaultDailyCredits ?? 5))."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if let overrideError {
                    InlineStatusBanner(message: overrideError, style: .error)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Daily Allowance (0–1000)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("0–1000 (blank = default)", text: $overrideInput)
                        .font(.subheadline)
                        .keyboardType(.numberPad)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.userCredits.overrideField")
                }

                HStack(spacing: 10) {
                    if summary?.dailyAllowanceOverride != nil {
                        Button {
                            overrideInput = ""
                            Task { await submitOverride() }
                        } label: {
                            Text("Reset to Default")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.registryOutline)
                        .controlSize(.large)
                        .disabled(isSavingOverride)
                        .accessibilityIdentifier("admin.userCredits.clearOverrideButton")
                    }

                    Button {
                        Task { await submitOverride() }
                    } label: {
                        Text(isSavingOverride ? "Saving…" : "Save Override")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .controlSize(.large)
                    .disabled(isSavingOverride)
                    .accessibilityIdentifier("admin.userCredits.saveOverrideButton")
                }
            }
        }
    }

    private var ledgerCard: some View {
        EditorialCardContainer(
            title: "Credit Ledger",
            trailing: pagination.map { "\($0.total) entries" }
        ) {
            if isLoading && entries.isEmpty {
                ProgressView()
                    .tint(Color.watchAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            } else if entries.isEmpty {
                EditorialEmptyStateCard(
                    systemImage: "sparkles",
                    title: "No Credit Activity Yet",
                    subtitle: "Credit grants, daily refills, and request spends will appear here.",
                    inSurface: false
                )
            } else {
                VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                    ForEach(entries) { entry in
                        CreditLedgerRow(
                            entry: entry,
                            serverTimezone: summary?.serverTimezone
                        )
                    }

                    if let pagination, pagination.page < pagination.totalPages {
                        Button {
                            Task { await loadPage(pagination.page + 1, replace: false) }
                        } label: {
                            Text(isLoadingMore ? "Loading…" : "Load More")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.registryOutline)
                        .disabled(isLoadingMore)
                    }
                }
            }
        }
    }

    // MARK: - API

    private func loadPage(_ page: Int, replace: Bool) async {
        guard let token = session.activeToken else { return }
        loadGeneration += 1
        let gen = loadGeneration
        if replace { isLoading = true } else { isLoadingMore = true }
        defer {
            if gen == loadGeneration {
                isLoading = false
                isLoadingMore = false
            }
        }

        do {
            let response = try await session.apiClient.fetchUserCredits(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                userId: targetUser.id,
                page: page
            )
            guard gen == loadGeneration else { return }
            summary = response.summary
            onSummaryUpdated(response.summary)
            if replace {
                overrideInput = response.dailyAllowanceOverride.map(String.init) ?? ""
                entries = CreditUtils.mergeLedgerEntries(existing: [], incoming: response.entries)
            } else {
                entries = CreditUtils.mergeLedgerEntries(existing: entries, incoming: response.entries)
            }
            pagination = response.pagination
            loadError = nil
        } catch {
            guard gen == loadGeneration else { return }
            loadError = error.localizedDescription
        }
    }

    private func submitAdjust() async {
        adjustError = nil
        feedbackMessage = nil

        let trimmedNote = adjustNoteInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedNote.count > UserAdminUtils.maxAdjustNoteLength {
            adjustError = "Note must be at most \(UserAdminUtils.maxAdjustNoteLength) characters."
            return
        }

        switch UserAdminUtils.validateCreditAdjustment(adjustDeltaInput, currentBalance: currentBalance) {
        case .failure(let err):
            adjustError = err.localizedDescription
            return
        case .success(let valid):
            guard let token = session.activeToken else { return }
            isSavingAdjust = true
            defer { isSavingAdjust = false }

            do {
                let response = try await session.apiClient.adjustUserCredits(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    userId: targetUser.id,
                    payload: AdjustUserCreditsPayload(
                        delta: valid.delta,
                        note: trimmedNote.isEmpty ? nil : trimmedNote
                    )
                )
                summary = response.creditSummary
                onSummaryUpdated(response.creditSummary)
                adjustDeltaInput = ""
                adjustNoteInput = ""
                feedbackMessage = "Adjusted credits by \(CreditUtils.formatDelta(valid.delta))."
                AppHaptics.success()
                await loadPage(1, replace: true)
            } catch {
                adjustError = error.localizedDescription
            }
        }
    }

    private func submitOverride() async {
        overrideError = nil
        feedbackMessage = nil

        switch UserAdminUtils.validateDailyAllowanceOverride(overrideInput) {
        case .failure(let err):
            overrideError = err.localizedDescription
            return
        case .success(let overrideValue):
            guard let token = session.activeToken else { return }
            isSavingOverride = true
            defer { isSavingOverride = false }

            do {
                let response = try await session.apiClient.updateUserCredits(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    userId: targetUser.id,
                    payload: UpdateUserCreditsPayload(dailyAllowanceOverride: overrideValue)
                )
                summary = response.creditSummary
                overrideInput = response.creditSummary.dailyAllowanceOverride.map(String.init) ?? ""
                onSummaryUpdated(response.creditSummary)
                if let overrideValue {
                    feedbackMessage = "Daily allowance override set to \(overrideValue)."
                } else {
                    feedbackMessage = "Reset to global daily allowance."
                }
                AppHaptics.success()
            } catch {
                overrideError = error.localizedDescription
            }
        }
    }
}
