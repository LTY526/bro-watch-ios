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
                        .tint(Color.watchAccent)
                    Text("Loading requests…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.watchPaper.ignoresSafeArea())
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
            LazyVStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                headerStatusRow

                if store.visibility == .active {
                    filterChipsRow(store: store)
                } else {
                    hiddenModeBanner(store: store)
                }

                if let feedback = store.feedbackBanner {
                    InlineStatusBanner(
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

                if let missingID = store.missingDeepLinkRequestID {
                    missingRequestBanner(missingID: missingID, store: store)
                }

                if let loadError = store.loadError {
                    errorBanner(loadError, store: store)
                }

                if store.isLoading && store.requests.isEmpty {
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(Color.watchAccent)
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
                        .buttonStyle(.registryOutline)
                        .disabled(store.isLoadingMore)
                        .accessibilityIdentifier("requests.loadMoreButton")
                    }
                }

                if store.visibility == .hidden || store.hiddenCount > 0 {
                    hiddenToggleButton(store: store)
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.top, 8)
            .padding(.bottom, EditorialLayoutMetrics.tabBarScrollClearance)
        }
        .background(Color.watchPaper.ignoresSafeArea())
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
            .background(Color.watchCard, in: Capsule())
            .overlay {
                Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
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

    private func filterChipsRow(store: RequestsStore) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RequestFilterTab.allCases) { tab in
                    EditorialFilterChip(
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
        InlineStatusBanner(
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
        InlineStatusBanner(
            message: message,
            style: .error,
            actionTitle: "Retry"
        ) {
            Task { await store.refreshPageOne(replace: store.requests.isEmpty, silent: false) }
        }
        .accessibilityIdentifier("requests.errorBanner")
    }

    private func hiddenModeBanner(store: RequestsStore) -> some View {
        InlineStatusBanner(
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
        .buttonStyle(.registryOutline)
        .controlSize(.large)
        .disabled(store.isLoading)
        .accessibilityIdentifier("requests.toggleHiddenButton")
    }

    private func emptyStateCard(store: RequestsStore) -> some View {
        if store.visibility == .hidden {
            return EditorialEmptyStateCard(
                systemImage: "eye.slash",
                title: "No Hidden Requests",
                subtitle: "Finished requests you hide will appear here and can be restored anytime."
            )
            .accessibilityIdentifier("requests.emptyState")
        }
        return EditorialEmptyStateCard(
            systemImage: "tray.fill",
            title: "No requests in \(store.activeFilter.title)",
            subtitle: user.role == .admin
                ? "User media requests will appear here automatically via live updates."
                : "Media requests you submit will appear here with live episode progress."
        )
        .accessibilityIdentifier("requests.emptyState")
    }

    private var liveIndicatorColor: Color {
        switch liveStore.connectionState {
        case .connected: .green
        case .connecting, .reconnecting: .orange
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
