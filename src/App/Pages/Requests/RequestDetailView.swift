import SwiftUI

struct RequestDetailView: View {
    @Environment(DownloadsStore.self) private var downloadsStore: DownloadsStore?

    let requestID: Int
    let initialRequest: RequestDTO?
    let user: AuthUser
    let server: ServerProfile?
    let store: RequestsStore
    let onFulfillWithDownload: ((RequestDTO) -> Void)?

    @State private var showingCancelConfirmation: Bool = false
    @State private var showingExternalSheet: Bool = false
    @State private var showingDeclineSheet: Bool = false
    @State private var fulfillSourcePickerContext: SourcePickerContext?

    private var request: RequestDTO? {
        if let active = store.activeDetail, active.id == requestID {
            return active
        }
        return initialRequest
    }

    private var isAdmin: Bool {
        user.role == .admin
    }

    init(
        requestID: Int,
        initialRequest: RequestDTO? = nil,
        user: AuthUser,
        server: ServerProfile? = nil,
        store: RequestsStore,
        onFulfillWithDownload: ((RequestDTO) -> Void)? = nil
    ) {
        self.requestID = requestID
        self.initialRequest = initialRequest
        self.user = user
        self.server = server
        self.store = store
        self.onFulfillWithDownload = onFulfillWithDownload
    }

    var body: some View {
        ScrollView {
            VStack(spacing: BroLayoutMetrics.sectionSpacing) {
                if let conflictBanner = store.conflictBanner {
                    BroInlineStatusBanner(
                        message: conflictBanner,
                        style: .warning,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("requests.detail.conflictBanner")
                }

                if let feedbackBanner = store.feedbackBanner {
                    BroInlineStatusBanner(
                        message: feedbackBanner,
                        style: .success,
                        actionTitle: store.undoAction != nil ? "Undo" : nil,
                        actionAccessibilityIdentifier: "requests.detail.undoButton",
                        actionDisabled: store.isMutating,
                        onAction: store.undoAction != nil ? {
                            AppHaptics.selection()
                            Task {
                                let ok = await store.performUndo()
                                if ok { AppHaptics.success() } else { AppHaptics.error() }
                            }
                        } : nil,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("requests.detail.feedbackBanner")
                }

                if let warningBanner = store.warningBanner {
                    BroInlineStatusBanner(
                        message: warningBanner,
                        style: .warning,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("requests.detail.warningBanner")
                }

                if let detailError = store.detailError {
                    BroInlineStatusBanner(
                        message: detailError,
                        style: .error,
                        onDismiss: { store.clearBanners() }
                    )
                    .accessibilityIdentifier("requests.detail.errorBanner")
                }

                if let request {
                    headerCard(request)

                    if isAdmin,
                       request.hasOverlap == true,
                       let overlaps = request.overlappingRequests,
                       !overlaps.isEmpty {
                        overlapsCard(overlaps)
                    }

                    actionsCard(request)

                    itemsTimelineCard(request)
                } else if store.isLoadingDetail {
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(BroColor.accent)
                        Text("Loading request…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                } else {
                    BroCardContainer(title: "Request Unavailable") {
                        Text("Request #\(requestID) could not be loaded.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .broInsetSubCard()
                    }
                }
            }
            .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, BroLayoutMetrics.sectionSpacing)
        }
        .background(BroColor.paper.ignoresSafeArea())
        .refreshable {
            await store.openDetail(id: requestID, initial: request, forceRefresh: true)
        }
        .navigationTitle(request?.title ?? "Request #\(requestID)")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("requests.detailView")
        .task(id: requestID) {
            await store.openDetail(id: requestID, initial: initialRequest)
        }
        .confirmationDialog(
            "Cancel this request?",
            isPresented: $showingCancelConfirmation,
            titleVisibility: .visible
        ) {
            Button("Cancel Request", role: .destructive) {
                Task {
                    let ok = await store.cancelRequest(id: requestID)
                    if ok {
                        if isAdmin {
                            await downloadsStore?.refreshActive(silent: true)
                        }
                        AppHaptics.success()
                    } else {
                        AppHaptics.error()
                    }
                }
            }
            Button("Keep Request", role: .cancel) {}
        } message: {
            Text(
                isAdmin
                    ? "Active linked downloads will be stopped and pending items cancelled."
                    : "Your pending request will be cancelled and spent credits refunded."
            )
        }
        .sheet(item: $fulfillSourcePickerContext) { pickerContext in
            if let server {
                SourcePickerSheet(
                    server: server,
                    userID: user.id,
                    context: pickerContext,
                    downloadsStore: downloadsStore,
                    onCompleted: { result in
                        switch result {
                        case .fulfilledRequest(let response):
                            store.applyFulfillResponse(response)
                        case .externalFulfillment(let summary):
                            store.applyExternalFulfillment(summary)
                        case .directSingle, .directBatch:
                            break
                        }
                    },
                    onVersionConflict: { message in
                        Task {
                            await store.handleExternalVersionConflict(requestID: requestID, message: message)
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showingExternalSheet) {
            if let request {
                FulfillExternalSheet(request: request, store: store)
            }
        }
        .sheet(isPresented: $showingDeclineSheet) {
            if let request {
                DeclineRequestSheet(request: request, store: store)
            }
        }
    }

    // MARK: - Sections

    private func headerCard(_ req: RequestDTO) -> some View {
        let timeline = RequestUtils.buildTimeline(for: req)
        let inlineNotes = RequestUtils.inlineNotes(for: req)

        return BroCardContainer(
            title: "Request #\(req.id)",
            trailing: "v\(req.version)"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 14) {
                    RequestPosterThumbnail(
                        posterURL: req.posterUrl,
                        mediaType: req.mediaType,
                        width: 68,
                        height: 100
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        Text(req.title)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.primary)

                        if let catalogType = catalogMediaType(for: req.mediaType) {
                            NavigationLink(
                                value: TitleRouteTarget(
                                    mediaType: catalogType,
                                    imdbId: req.imdbId,
                                    title: req.title,
                                    posterUrl: req.posterUrl
                                )
                            ) {
                                Label("View Title Details", systemImage: "film")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(BroColor.accent)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("requests.detail.viewTitleLink")
                        }

                        FlowChipsLayout(spacing: 6) {
                            if let year = req.year, !year.isEmpty {
                                BroStatusPill(year, tint: .secondary)
                            }

                            BroStatusPill(
                                req.mediaType.displayBadge,
                                tint: req.mediaType == .series ? BroColor.accent : .secondary
                            )

                            RequestStatusPill(
                                status: req.status,
                                fulfillmentMode: req.fulfillmentMode,
                                isAdmin: isAdmin,
                                isQueuingOnly: RequestUtils.isQueuingOnly(req)
                            )

                            if req.origin == .direct {
                                BroStatusPill(
                                    "DIRECT",
                                    systemImage: "arrow.down.circle.fill",
                                    tint: BroPreset.indigo.palette.accent
                                )
                                .accessibilityIdentifier("requests.detail.directBadge")
                            }

                            if req.hidden {
                                BroStatusPill(
                                    "HIDDEN",
                                    systemImage: "eye.slash.fill",
                                    tint: .secondary
                                )
                                .accessibilityIdentifier("requests.detail.hiddenBadge")
                            }
                        }

                        if isAdmin, let username = req.username, !username.isEmpty {
                            Label("Requested by \(username)", systemImage: "person.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }

                        Text(
                            RequestUtils.formatSummaryCounts(
                                req.counts,
                                progress: req.progress,
                                items: req.items
                            )
                        )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if req.status == .downloading {
                    let queuingOnly = RequestUtils.isQueuingOnly(req)
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: min(max(req.progress, 0), 100), total: 100)
                            .tint(queuingOnly ? .secondary : BroColor.accent)
                        Text(queuingOnly ? "Queuing…" : "Overall download progress: \(Int(req.progress.rounded()))%")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(queuingOnly ? .secondary : BroColor.accent)
                            .monospacedDigit()
                    }
                    .padding(10)
                    .broInsetSubCard()
                }

                if !timeline.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(timeline) { event in
                            HStack(spacing: 8) {
                                Image(systemName: "clock.fill")
                                    .font(.caption2)
                                    .foregroundStyle(timelineColor(event.tone))
                                Text(event.label)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(timelineColor(event.tone))
                                Spacer()
                                Text(RequestUtils.formatShortTimestamp(event.epochMs))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(10)
                    .broInsetSubCard()
                }

                if let note = req.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Requester Note")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        Text(note)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .broInsetSubCard()
                }

                if let decline = inlineNotes.declineReason {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Decline Reason")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(BroColor.statusNegative)
                            .textCase(.uppercase)
                        Text(decline)
                            .font(.subheadline)
                            .foregroundStyle(BroColor.statusNegative)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .broInsetSubCard()
                }

                if let fulfillNote = inlineNotes.fulfillmentNote {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Fulfillment Note")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(BroColor.statusPositive)
                            .textCase(.uppercase)
                        Text(fulfillNote)
                            .font(.subheadline)
                            .foregroundStyle(BroColor.statusPositive)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .broInsetSubCard()
                }
            }
        }
        .accessibilityIdentifier("requests.detail.headerCard")
    }

    private func overlapsCard(_ overlaps: [RequestOverlapInfo]) -> some View {
        BroCardContainer(
            title: "Overlapping Requests",
            trailing: "\(overlaps.count)"
        ) {
            VStack(spacing: BroLayoutMetrics.insetRowSpacing) {
                ForEach(overlaps) { overlap in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(BroColor.statusWarning)
                        Text(RequestUtils.formatOverlapSummary(overlap))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(10)
                    .broInsetSubCard()
                }
            }
        }
        .accessibilityIdentifier("requests.detail.overlapsCard")
    }

    @ViewBuilder
    private func actionsCard(_ req: RequestDTO) -> some View {
        let canDownload = isAdmin && !RequestUtils.downloadEligibleItems(in: req).isEmpty
        let canExternal = isAdmin && !RequestUtils.externalEligibleItems(in: req).isEmpty
        let canDecline = isAdmin && !RequestUtils.declineEligibleItems(in: req).isEmpty
        let canReopen = isAdmin && !RequestUtils.reopenEligibleItems(in: req).isEmpty
        let canCancel = isAdmin ? RequestUtils.canAdminCancel(req) : RequestUtils.canUserCancel(req, currentUser: user)
        let canHide = !req.hidden && RequestUtils.canHide(req)
        let canRestore = req.hidden

        if canDownload || canExternal || canDecline || canReopen || canCancel || canHide || canRestore {
            BroCardContainer(title: isAdmin ? "Admin Actions" : "Actions") {
                VStack(spacing: 10) {
                    if canDownload {
                        Button {
                            AppHaptics.selection()
                            if let onFulfillWithDownload {
                                onFulfillWithDownload(req)
                            } else if let context = makeFulfillSourcePickerContext(for: req) {
                                fulfillSourcePickerContext = context
                            }
                        } label: {
                            Label("Fulfill with Download", systemImage: "arrow.down.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bro)
                        .controlSize(.large)
                        .disabled(store.isMutating)
                        .accessibilityIdentifier("requests.detail.fulfillDownloadButton")
                    }

                    if canExternal || canDecline {
                        HStack(spacing: 10) {
                            if canExternal {
                                Button {
                                    AppHaptics.selection()
                                    showingExternalSheet = true
                                } label: {
                                    Label("Fulfill Externally", systemImage: "checkmark.seal.fill")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.broOutline)
                                .controlSize(.large)
                                .disabled(store.isMutating)
                                .accessibilityIdentifier("requests.detail.fulfillExternalButton")
                            }

                            if canDecline {
                                Button(role: .destructive) {
                                    AppHaptics.selection()
                                    showingDeclineSheet = true
                                } label: {
                                    Label("Decline", systemImage: "xmark.circle.fill")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.broOutline)
                                .controlSize(.large)
                                .disabled(store.isMutating)
                                .accessibilityIdentifier("requests.detail.declineButton")
                            }
                        }
                    }

                    if canReopen {
                        Button {
                            AppHaptics.selection()
                            Task {
                                let result = await store.reopenRequest(request: req)
                                if case .success = result {
                                    AppHaptics.success()
                                } else {
                                    AppHaptics.error()
                                }
                            }
                        } label: {
                            Label("Reopen Declined Items", systemImage: "arrow.uturn.backward.circle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.broOutline)
                        .controlSize(.large)
                        .disabled(store.isMutating)
                        .accessibilityIdentifier("requests.detail.reopenButton")
                    }

                    if canRestore {
                        Button {
                            AppHaptics.selection()
                            Task {
                                let ok = await store.unhideRequest(req)
                                if ok {
                                    AppHaptics.success()
                                } else {
                                    AppHaptics.error()
                                }
                            }
                        } label: {
                            Label("Restore Request", systemImage: "eye")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.broOutline)
                        .controlSize(.large)
                        .disabled(store.isMutating)
                        .accessibilityIdentifier("requests.detail.restoreButton")
                    } else if canHide {
                        Button {
                            AppHaptics.selection()
                            Task {
                                let ok = await store.hideRequest(req)
                                if ok {
                                    AppHaptics.success()
                                } else {
                                    AppHaptics.error()
                                }
                            }
                        } label: {
                            Label("Hide Request", systemImage: "eye.slash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.broOutline)
                        .controlSize(.large)
                        .disabled(store.isMutating)
                        .accessibilityIdentifier("requests.detail.hideButton")
                    }

                    if canCancel {
                        Button(role: .destructive) {
                            AppHaptics.selection()
                            showingCancelConfirmation = true
                        } label: {
                            Label("Cancel Request", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.broDestructive)
                        .controlSize(.large)
                        .disabled(store.isMutating)
                        .accessibilityIdentifier("requests.detail.cancelButton")
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("requests.detail.actionsCard")
        }
    }

    private func itemsTimelineCard(_ req: RequestDTO) -> some View {
        BroCardContainer(
            title: req.mediaType == .series ? "Episode Timeline" : "Item Timeline",
            trailing: "\(req.items.count) item(s)"
        ) {
            VStack(spacing: BroLayoutMetrics.insetRowSpacing) {
                ForEach(req.items) { item in
                    itemRow(item, parent: req)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("requests.detail.timelineCard")
    }

    private func itemRow(_ item: RequestItemDTO, parent: RequestDTO) -> some View {
        let itemEvent = RequestUtils.buildItemTimestamp(for: item)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(WatchFormatting.episodeCode(season: item.season, episode: item.episode))
                    .font(.caption.weight(.bold).monospaced())
                    .foregroundStyle(.primary)

                if let title = item.episodeTitle, !title.isEmpty {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 6)

                RequestItemStatusPill(
                    status: item.status,
                    progress: item.progress,
                    fulfillmentMethod: item.fulfillmentMethod,
                    isAdmin: isAdmin
                )
            }

            if item.status == .downloading || item.status == .queued {
                ProgressView(value: min(max(item.progress, 0), 100), total: 100)
                    .tint(item.status == .queued ? .secondary : BroColor.accent)
            }

            if isAdmin, let method = item.fulfillmentMethod {
                Text("Method: \(method.displayLabel)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("requests.detail.itemMethod.\(item.id)")
            }

            if let note = item.fulfillmentNote, !note.isEmpty {
                Text("Note: \(note)")
                    .font(.caption)
                    .foregroundStyle(BroColor.statusPositive)
            }

            if let reason = item.declineReason, !reason.isEmpty {
                Text("Reason: \(reason)")
                    .font(.caption)
                    .foregroundStyle(BroColor.statusNegative)
            }

            HStack {
                if let itemEvent {
                    Text("\(itemEvent.label) \(RequestUtils.formatShortTimestamp(itemEvent.epochMs))")
                        .font(.caption2)
                        .foregroundStyle(timelineColor(itemEvent.tone))
                }
                Spacer()
                if isAdmin, item.status == .declined {
                    Button {
                        AppHaptics.selection()
                        Task {
                            let result = await store.reopenRequest(request: parent, itemIds: [item.id])
                            if case .success = result {
                                AppHaptics.success()
                            } else {
                                AppHaptics.error()
                            }
                        }
                    } label: {
                        Label("Reopen", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.regular)
                    .disabled(store.isMutating)
                    .accessibilityIdentifier("requests.detail.reopenItem.\(item.id)")
                }
            }
        }
        .padding(12)
        .broInsetSubCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("requests.detail.item.\(item.id)")
    }

    private func timelineColor(_ tone: RequestTimelineEventTone) -> Color {
        switch tone {
        case .neutral: .secondary
        case .success: BroColor.statusPositive
        case .destructive: BroColor.statusNegative
        case .muted: .secondary
        }
    }

    private func catalogMediaType(for mediaType: RequestMediaType) -> CatalogMediaType? {
        switch mediaType {
        case .movie: .movie
        case .series: .series
        case .unknown: nil
        }
    }

    private func makeFulfillSourcePickerContext(for req: RequestDTO) -> SourcePickerContext? {
        guard let mediaType = catalogMediaType(for: req.mediaType) else { return nil }
        let eligible = RequestUtils.downloadEligibleItems(in: req)
        guard !eligible.isEmpty else { return nil }
        let episodes = eligible.map { item in
            BatchEpisodeSelection(
                season: item.season,
                episode: item.episode,
                episodeTitle: item.episodeTitle,
                requestItemId: item.id
            )
        }
        return SourcePickerContext(
            mediaType: mediaType,
            imdbId: req.imdbId,
            title: req.title,
            year: req.year,
            posterUrl: req.posterUrl,
            episodes: episodes,
            requestId: req.id,
            expectedVersion: req.version
        )
    }
}
