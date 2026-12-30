import SwiftUI

struct RequestDetailRoute: Hashable {
    let requestID: Int
}

struct RequestsView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore

    let user: AuthUser
    let server: ServerProfile
    let externalStore: RequestsStore?
    @Binding var navigationPath: NavigationPath
    @Binding var deepLinkRequestID: Int?
    let onFulfillWithDownload: ((RequestDTO) -> Void)?

    @State private var ownedStore: RequestsStore?

    private var activeStore: RequestsStore? {
        externalStore ?? ownedStore
    }

    private var sessionKey: String {
        "\(server.id.uuidString)-\(user.id)-\(user.role.rawValue)-\(session.activeToken ?? "")"
    }

    init(
        user: AuthUser,
        server: ServerProfile,
        store: RequestsStore? = nil,
        navigationPath: Binding<NavigationPath>,
        deepLinkRequestID: Binding<Int?>,
        onFulfillWithDownload: ((RequestDTO) -> Void)? = nil
    ) {
        self.user = user
        self.server = server
        self.externalStore = store
        _navigationPath = navigationPath
        _deepLinkRequestID = deepLinkRequestID
        self.onFulfillWithDownload = onFulfillWithDownload
    }

    var body: some View {
        Group {
            if let store = activeStore {
                requestsScrollContent(store: store)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(BroColor.accent)
                    Text("Loading requests…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(BroColor.paper.ignoresSafeArea())
            }
        }
        .navigationTitle(user.role == .admin ? "All Requests" : "My Requests")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: RequestDetailRoute.self) { route in
            if let store = activeStore {
                RequestDetailView(
                    requestID: route.requestID,
                    initialRequest: store.requests.first(where: { $0.id == route.requestID }) ?? store.activeDetail,
                    user: user,
                    server: server,
                    store: store,
                    onFulfillWithDownload: onFulfillWithDownload
                )
            }
        }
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("requests.root")
        .task(id: sessionKey) {
            let store = ensureStore()
            if let token = session.activeToken {
                store.attach(user: user, server: server, token: token, liveStore: liveStore)
                async let listLoad: Void = store.loadInitialIfNeeded()
                await consumePendingDeepLinkIfNeeded(using: store)
                await listLoad
            }
        }
        .onChange(of: deepLinkRequestID) { _, newValue in
            guard newValue != nil, let store = activeStore else { return }
            Task {
                await consumePendingDeepLinkIfNeeded(using: store)
            }
        }
        .onChange(of: liveStore.requestsRevision) { _, newRevision in
            activeStore?.handleObservedRequestsRevision(newRevision)
        }
        .onChange(of: navigationPath.count) { _, newCount in
            if newCount == 0 {
                activeStore?.closeDetail()
            }
        }
        .onDisappear {
            if externalStore == nil, let ownedStore {
                ownedStore.detach(from: liveStore)
            }
        }
    }

    private func requestsScrollContent(store: RequestsStore) -> some View {
        ScrollView {
            LazyVStack(spacing: BroLayoutMetrics.sectionSpacing) {
                headerStatusRow

                controlsBar(store: store)

                if store.visibility == .active {
                    filterChipsRow(store: store)
                } else {
                    hiddenModeBanner(store: store)
                }

                if store.isSelecting {
                    bulkSelectionToolbar(store: store)
                }

                if let feedback = store.feedbackBanner {
                    BroInlineStatusBanner(
                        message: feedback,
                        style: .success,
                        actionTitle: store.undoAction != nil ? "Undo" : nil,
                        actionAccessibilityIdentifier: "requests.undoButton",
                        actionDisabled: store.isMutating,
                        onAction: store.undoAction != nil ? {
                            AppHaptics.selection()
                            Task {
                                let ok = await store.performUndo()
                                if ok {
                                    AppHaptics.success()
                                } else {
                                    AppHaptics.error()
                                }
                            }
                        } : nil,
                        onDismiss: {
                            store.clearBanners()
                        }
                    )
                    .accessibilityIdentifier("requests.feedbackBanner")
                }

                if let warning = store.warningBanner {
                    BroInlineStatusBanner(
                        message: warning,
                        style: .warning,
                        onDismiss: {
                            store.clearBanners()
                        }
                    )
                    .accessibilityIdentifier("requests.warningBanner")
                }

                if let missingID = store.missingDeepLinkRequestID {
                    missingRequestBanner(missingID: missingID, store: store)
                }

                if let loadError = store.loadError {
                    errorBanner(loadError, store: store)
                }

                if store.isLoading && store.requests.isEmpty {
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(BroColor.accent)
                        Text("Loading requests…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                } else if store.requests.isEmpty {
                    emptyStateCard(store: store)
                } else {
                    ForEach(store.requests) { req in
                        Group {
                            if store.isSelecting {
                                let selectable = store.isSelectable(req)
                                Button {
                                    AppHaptics.selection()
                                    store.toggleSelection(for: req)
                                } label: {
                                    RequestCardView(
                                        request: req,
                                        isAdmin: user.role == .admin,
                                        isSelecting: true,
                                        isSelected: store.selectedRequestIDs.contains(req.id),
                                        isSelectable: selectable
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(!selectable)
                                .accessibilityIdentifier("requests.card.\(req.id)")
                            } else {
                                NavigationLink(value: RequestDetailRoute(requestID: req.id)) {
                                    RequestCardView(request: req, isAdmin: user.role == .admin)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("requests.card.\(req.id)")
                                .contextMenu {
                                    if req.hidden {
                                        Button {
                                            AppHaptics.selection()
                                            Task {
                                                let ok = await store.unhideRequest(req)
                                                if ok { AppHaptics.success() } else { AppHaptics.error() }
                                            }
                                        } label: {
                                            Label("Restore Request", systemImage: "eye")
                                        }
                                    } else if RequestUtils.canHide(req) {
                                        Button {
                                            AppHaptics.selection()
                                            Task {
                                                let ok = await store.hideRequest(req)
                                                if ok { AppHaptics.success() } else { AppHaptics.error() }
                                            }
                                        } label: {
                                            Label("Hide Request", systemImage: "eye.slash")
                                        }
                                    }
                                }
                            }
                        }
                        .onAppear {
                            if req.id == store.requests.last?.id, store.hasMorePages {
                                Task { await store.loadNextPage() }
                            }
                        }
                    }

                    if store.hasMorePages {
                        Button {
                            Task { await store.loadNextPage() }
                        } label: {
                            HStack(spacing: 8) {
                                if store.isLoadingMore {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Text(store.isLoadingMore ? "Loading…" : "Load More")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.broOutline)
                        .disabled(store.isLoadingMore)
                        .accessibilityIdentifier("requests.loadMoreButton")
                    }
                }

                if store.visibility == .hidden || store.hiddenCount > 0 {
                    hiddenToggleButton(store: store)
                }
            }
            .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
            .padding(.top, 8)
            .padding(.bottom, BroLayoutMetrics.tabBarScrollClearance)
        }
        .background(BroColor.paper.ignoresSafeArea())
        .refreshable {
            await store.refreshPageOne(replace: true, silent: false)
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
            .accessibilityIdentifier("requests.liveStatusPill")

            Spacer()

            if let total = activeStore?.total, total > 0 {
                Text("\(total) total")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    private func controlsBar(store: RequestsStore) -> some View {
        let sortOptions = RequestSortBy.availableOptions(
            isAdmin: user.role == .admin,
            visibility: store.visibility
        )
        return HStack(spacing: 8) {
            Menu {
                Section("Sort By") {
                    ForEach(sortOptions) { option in
                        Button {
                            AppHaptics.selection()
                            Task { await store.setSort(by: option) }
                        } label: {
                            if store.sortBy == option {
                                Label(option.displayLabel, systemImage: "checkmark")
                            } else {
                                Text(option.displayLabel)
                            }
                        }
                    }
                }
                Section("Direction") {
                    ForEach(RequestSortDir.allCases) { dir in
                        Button {
                            AppHaptics.selection()
                            Task { await store.setSort(by: store.sortBy, dir: dir) }
                        } label: {
                            if store.sortDir == dir {
                                Label(dir.displayLabel, systemImage: "checkmark")
                            } else {
                                Text(dir.displayLabel)
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.caption2.weight(.semibold))
                    Text(store.sortBy.displayLabel)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(BroColor.card, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(BroColor.border, lineWidth: BroBorder.standard)
                }
            }
            .accessibilityIdentifier("requests.sortMenu")

            Button {
                AppHaptics.selection()
                Task { await store.toggleSortDirection() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: store.sortDir.systemImage)
                        .font(.caption2.weight(.semibold))
                    Text(store.sortDir.shortLabel)
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(BroColor.card, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(BroColor.border, lineWidth: BroBorder.standard)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sort Direction: \(store.sortDir.displayLabel)")
            .accessibilityIdentifier("requests.sortDirectionButton")

            Spacer(minLength: 4)

            if !store.requests.isEmpty || store.isSelecting {
                Button {
                    AppHaptics.selection()
                    store.setSelecting(!store.isSelecting)
                } label: {
                    Text(store.isSelecting ? "Done" : "Select")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(store.isSelecting ? BroColor.accent : .primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            store.isSelecting ? BroColor.accent.opacity(0.12) : BroColor.card,
                            in: Capsule()
                        )
                        .overlay {
                            Capsule().strokeBorder(
                                store.isSelecting ? BroColor.accent.opacity(0.4) : BroColor.border,
                                lineWidth: BroBorder.standard
                            )
                        }
                }
                .buttonStyle(.plain)
                .disabled(store.isMutating)
                .accessibilityIdentifier("requests.selectModeButton")
            }
        }
    }

    private func bulkSelectionToolbar(store: RequestsStore) -> some View {
        let selectedCount = store.selectedRequestIDs.count
        let allSelected = store.allSelectableLoadedAreSelected
        let hasSelectable = !store.selectableLoadedRequestIDs.isEmpty

        return HStack(spacing: 10) {
            Button {
                AppHaptics.selection()
                if allSelected {
                    store.clearSelection(exitSelectionMode: false)
                } else {
                    store.selectAllLoaded()
                }
            } label: {
                Text(allSelected ? "Deselect All" : "Select All")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.broOutline)
            .controlSize(.regular)
            .disabled(!hasSelectable || store.isMutating)
            .accessibilityIdentifier("requests.bulk.selectAllButton")

            Text("\(selectedCount) selected")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()

            Spacer(minLength: 4)

            if store.visibility == .hidden {
                Button {
                    AppHaptics.selection()
                    Task {
                        let ok = await store.bulkUnhideSelected()
                        if ok { AppHaptics.success() } else { AppHaptics.error() }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if store.isMutating {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "eye")
                        }
                        Text("Restore (\(selectedCount))")
                    }
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bro)
                .controlSize(.regular)
                .disabled(selectedCount == 0 || store.isMutating)
                .accessibilityIdentifier("requests.bulk.restoreButton")
            } else {
                Button {
                    AppHaptics.selection()
                    Task {
                        let ok = await store.bulkHideSelected()
                        if ok { AppHaptics.success() } else { AppHaptics.error() }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if store.isMutating {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "eye.slash")
                        }
                        Text("Hide (\(selectedCount))")
                    }
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bro)
                .controlSize(.regular)
                .disabled(selectedCount == 0 || store.isMutating)
                .accessibilityIdentifier("requests.bulk.hideButton")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .broInsetSubCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("requests.bulkToolbar")
    }

    private func filterChipsRow(store: RequestsStore) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RequestFilterTab.allCases) { tab in
                    BroFilterChip(
                        title: tab.title,
                        count: tab.count(in: store.statusCounts),
                        isSelected: store.activeFilter == tab
                    ) {
                        AppHaptics.selection()
                        Task { await store.selectFilter(tab) }
                    }
                    .accessibilityIdentifier("requests.filter.\(tab.rawValue)")
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func missingRequestBanner(missingID: Int, store: RequestsStore) -> some View {
        BroInlineStatusBanner(
            message: "Request #\(missingID) is no longer available.",
            style: .warning,
            actionTitle: "Dismiss",
            actionAccessibilityIdentifier: "requests.missingBanner.dismissButton"
        ) {
            AppHaptics.selection()
            store.dismissMissingDeepLinkBanner()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("requests.missingBanner")
    }

    private func errorBanner(_ message: String, store: RequestsStore) -> some View {
        BroInlineStatusBanner(
            message: message,
            style: .error,
            actionTitle: "Retry"
        ) {
            Task { await store.refreshPageOne(replace: store.requests.isEmpty, silent: false) }
        }
        .accessibilityIdentifier("requests.errorBanner")
    }

    private func hiddenModeBanner(store: RequestsStore) -> some View {
        BroInlineStatusBanner(
            title: "Hidden Requests",
            message: "Showing finished requests you hid from your active list.",
            style: .info,
            actionTitle: "Active",
            actionAccessibilityIdentifier: "requests.hiddenBanner.backButton"
        ) {
            AppHaptics.selection()
            Task { await store.setVisibility(.active) }
        }
        .accessibilityIdentifier("requests.hiddenModeBanner")
    }

    private func hiddenToggleButton(store: RequestsStore) -> some View {
        Button {
            AppHaptics.selection()
            Task { await store.toggleVisibility() }
        } label: {
            if store.visibility == .hidden {
                Label("Back to Active", systemImage: "arrow.uturn.backward")
                    .frame(maxWidth: .infinity)
            } else {
                Label("Hidden (\(store.hiddenCount))", systemImage: "eye.slash")
                    .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.broOutline)
        .controlSize(.large)
        .disabled(store.isLoading)
        .accessibilityIdentifier("requests.toggleHiddenButton")
    }

    @ViewBuilder
    private func emptyStateCard(store: RequestsStore) -> some View {
        if store.visibility == .hidden {
            ContentUnavailableView(
                "No Hidden Requests",
                systemImage: "eye.slash",
                description: Text("Finished requests you hide will appear here and can be restored anytime.")
            )
            .padding(.vertical, BroSpacing.xxl)
            .accessibilityIdentifier("requests.emptyState")
        } else {
            ContentUnavailableView(
                "No requests in \(store.activeFilter.title)",
                systemImage: "tray.fill",
                description: Text(
                    user.role == .admin
                        ? "User media requests will appear here automatically via live updates."
                        : "Media requests you submit will appear here with live episode progress."
                )
            )
            .padding(.vertical, BroSpacing.xxl)
            .accessibilityIdentifier("requests.emptyState")
        }
    }

    private var liveIndicatorColor: Color {
        switch liveStore.connectionState {
        case .connected: BroColor.statusPositive
        case .connecting, .reconnecting: BroColor.statusWarning
        case .paused, .disconnected: .secondary
        }
    }

    private func ensureStore() -> RequestsStore {
        if let externalStore {
            return externalStore
        }
        if let existing = ownedStore {
            return existing
        }
        let created = RequestsStore(apiClient: session.apiClient)
        ownedStore = created
        return created
    }

    private func consumePendingDeepLinkIfNeeded(using activeStore: RequestsStore) async {
        guard let targetID = deepLinkRequestID else { return }
        // Clear immediately so tab switches or view reappearances never re-trigger this deep link.
        deepLinkRequestID = nil
        if let resolved = await activeStore.resolveDeepLink(requestID: targetID) {
            navigationPath = NavigationPath()
            navigationPath.append(RequestDetailRoute(requestID: resolved.id))
        } else {
            navigationPath = NavigationPath()
        }
    }
}
