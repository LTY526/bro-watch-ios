import SwiftUI

struct NotificationInboxSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.broListDensity) private var density
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore

    let user: AuthUser
    let server: ServerProfile
    let onSelectRequest: (Int) -> Void
    let onSelectRequestsTab: (() -> Void)?
    let onSelectDownloads: (() -> Void)?

    @State private var items: [NotificationDTO] = []
    @State private var currentPage: Int = 1
    @State private var totalPages: Int = 1
    @State private var isLoading: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var loadGeneration: Int = 0
    @State private var isMarkingAll: Bool = false
    @State private var markingIDs: Set<Int> = []
    @State private var errorMessage: String?
    @State private var lastAppliedReadEventSequence: Int = 0

    init(
        user: AuthUser,
        server: ServerProfile,
        onSelectRequest: @escaping (Int) -> Void,
        onSelectRequestsTab: (() -> Void)? = nil,
        onSelectDownloads: (() -> Void)? = nil
    ) {
        self.user = user
        self.server = server
        self.onSelectRequest = onSelectRequest
        self.onSelectRequestsTab = onSelectRequestsTab
        self.onSelectDownloads = onSelectDownloads
    }

    private var hasUnread: Bool {
        liveStore.unreadNotificationCount > 0 || items.contains { !$0.isRead }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: BroLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        BroInlineStatusBanner(
                            message: errorMessage,
                            style: .warning,
                            actionTitle: "Retry"
                        ) {
                            Task { await loadPage(1, replace: true) }
                        }
                    }

                    if isLoading && items.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView()
                                .tint(BroColor.accent)
                            Text("Loading notifications…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    } else if items.isEmpty {
                        emptyStateCard
                    } else {
                        notificationsListCard
                    }
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, BroLayoutMetrics.sectionSpacing)
            }
            .background(BroColor.paper.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                inboxFooterBar
            }
            .refreshable {
                await loadPage(1, replace: true)
            }
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if hasUnread {
                        Button {
                            Task { await markAllRead() }
                        } label: {
                            if isMarkingAll {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Label("Mark All Read", systemImage: "checkmark.circle")
                            }
                        }
                        .disabled(isMarkingAll)
                        .accessibilityLabel("Mark All Read")
                        .accessibilityIdentifier("notifications.markAllReadButton")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("notifications.doneButton")
                }
            }
        }
        .tint(BroColor.accent)
        .accessibilityIdentifier("notifications.sheet")
        .task {
            items = liveStore.notifications
            lastAppliedReadEventSequence = liveStore.recentReadEvents.last?.sequence ?? 0
            await loadPage(1, replace: true)
        }
        .onChange(of: liveStore.notificationsRevision) { _, _ in
            syncFromLiveStore()
        }
    }

    private var inboxFooterBar: some View {
        let dotColor: Color = switch liveStore.connectionState {
        case .connected: BroColor.statusPositive
        case .connecting, .reconnecting: BroColor.statusWarning
        case .paused: BroColor.statusWarning
        case .disconnected: .secondary
        }
        let statusText = liveStore.connectionState == .connected
            ? "Live updates active"
            : liveStore.connectionState.statusLabel

        return BroStickyFooterBar {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                    Text(statusText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("notifications.footerStatus")

                Spacer()

                if let onSelectRequestsTab {
                    Button {
                        AppHaptics.selection()
                        dismiss()
                        onSelectRequestsTab()
                    } label: {
                        Text("View Requests")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BroColor.accent)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("notifications.viewRequestsButton")
                }
            }
        }
    }

    private var emptyStateCard: some View {
        ContentUnavailableView(
            "You're all caught up",
            systemImage: "bell.slash.fill",
            description: Text("Request updates and alerts will appear here in real time.")
        )
        .padding(.vertical, BroSpacing.xxl)
        .accessibilityIdentifier("notifications.emptyState")
    }

    private var notificationsListCard: some View {
        VStack(spacing: BroSpacing.md) {
            BroTableSection("Recent Activity") {
                Text(
                    liveStore.unreadNotificationCount > 0
                        ? "\(liveStore.unreadNotificationCount) unread"
                        : "All read"
                )
                .font(BroTypography.chipLabel)
                .foregroundStyle(BroColor.accent)
            } content: {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, notification in
                    notificationRow(notification)
                    if index < items.count - 1 {
                        BroTableRowDivider()
                    }
                }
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
                .buttonStyle(.broOutline)
                .disabled(isLoadingMore)
                .accessibilityIdentifier("notifications.loadMoreButton")
            }
        }
    }

    private func notificationRow(_ notification: NotificationDTO) -> some View {
        let isUnread = !notification.isRead
        let isBusy = markingIDs.contains(notification.id)
        let date = Date(timeIntervalSince1970: TimeInterval(notification.createdAt) / 1000.0)
        let fullTimestamp = NotificationUtils.formatFullTimestamp(epochMs: notification.createdAt)

        return VStack(alignment: .leading, spacing: BroSpacing.sm) {
            Button {
                handleTap(notification)
            } label: {
                HStack(alignment: .top, spacing: density.iconToTextGap) {
                    Image(systemName: notification.category.systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(iconColor(for: notification.category))
                        .frame(width: density.iconSize, height: density.iconSize)
                        .background(
                            iconColor(for: notification.category).opacity(0.14),
                            in: Circle()
                        )

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if isUnread {
                                Circle()
                                    .fill(BroColor.accent)
                                    .frame(width: 7, height: 7)
                                    .accessibilityLabel("Unread")
                            }
                            Text(notification.title)
                                .font(.subheadline.weight(isUnread ? .bold : .semibold))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Text(WatchFormatting.relativeTimestamp(date))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(fullTimestamp.isEmpty ? WatchFormatting.relativeTimestamp(date) : fullTimestamp)
                                .contextMenu {
                                    if !fullTimestamp.isEmpty {
                                        Label(fullTimestamp, systemImage: "clock")
                                    }
                                }
                        }

                        Text(notification.body)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("notifications.row.\(notification.id)")

            if isUnread {
                HStack {
                    Spacer()
                    Button {
                        Task { await markSingleRead(notification.id) }
                    } label: {
                        Text(isBusy ? "Marking…" : "Mark Read")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(BroColor.accent)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .accessibilityIdentifier("notifications.markRead.\(notification.id)")
                }
            }
        }
        .padding(.vertical, density.verticalPadding)
        .padding(.horizontal, density.horizontalPadding)
    }

    private func iconColor(for category: NotificationCategory) -> Color {
        switch category {
        case .requestCreated: BroColor.accent
        case .requestResolved: BroColor.statusPositive
        case .downloadFailed: BroColor.statusNegative
        case .unknown: BroColor.accent
        }
    }

    private func loadPage(_ page: Int, replace: Bool) async {
        guard let token = session.activeToken else { return }
        loadGeneration += 1
        let gen = loadGeneration
        errorMessage = nil
        if replace {
            isLoading = true
        } else {
            isLoadingMore = true
        }
        defer {
            if gen == loadGeneration {
                isLoading = false
                isLoadingMore = false
            }
        }

        do {
            let response: NotificationsListResponse
            if page == 1 {
                response = try await liveStore.fetchNotificationsPageOne(
                    pageSize: NotificationUtils.defaultInboxPageSize
                )
            } else {
                response = try await session.apiClient.fetchNotifications(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    page: page,
                    pageSize: NotificationUtils.defaultInboxPageSize
                )
            }
            guard gen == loadGeneration else { return }
            currentPage = response.pagination.page
            totalPages = max(1, response.pagination.totalPages)
            if replace {
                items = NotificationUtils.mergePaginated(existing: [], incoming: response.notifications)
            } else {
                items = NotificationUtils.mergePaginated(existing: items, incoming: response.notifications)
            }
        } catch {
            guard gen == loadGeneration else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func syncFromLiveStore() {
        var nextItems = items

        let pendingReadEvents = liveStore.recentReadEvents.filter {
            $0.sequence > lastAppliedReadEventSequence
        }
        for readEvent in pendingReadEvents {
            nextItems = NotificationUtils.applyRead(
                to: nextItems,
                notificationId: readEvent.notificationId,
                all: readEvent.all,
                readAt: readEvent.readAt
            )
            lastAppliedReadEventSequence = readEvent.sequence
        }

        let liveByID = Dictionary(uniqueKeysWithValues: liveStore.notifications.map { ($0.id, $0) })
        let updatedExisting = nextItems.map { item -> NotificationDTO in
            if let liveMatch = liveByID[item.id] {
                return liveMatch
            }
            if liveStore.unreadNotificationCount == 0 && !item.isRead {
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                return item.markingRead(at: nowMs)
            }
            return item
        }
        items = NotificationUtils.mergePaginated(
            existing: updatedExisting,
            incoming: liveStore.notifications
        )
    }

    private func markSingleRead(_ id: Int) async {
        guard !markingIDs.contains(id) else { return }
        markingIDs.insert(id)
        defer { markingIDs.remove(id) }

        do {
            let response = try await liveStore.markNotificationRead(id: id)
            AppHaptics.selection()
            items = items.map { $0.id == response.notification.id ? response.notification : $0 }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func markAllRead() async {
        isMarkingAll = true
        defer { isMarkingAll = false }

        do {
            let response = try await liveStore.markAllNotificationsRead()
            AppHaptics.success()
            items = NotificationUtils.applyRead(
                to: items,
                notificationId: nil,
                all: true,
                readAt: response.readAt
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleTap(_ notification: NotificationDTO) {
        AppHaptics.selection()
        let destination = NotificationUtils.resolveNavigation(
            category: notification.category,
            requestId: notification.requestId,
            isAdmin: user.role == .admin
        )
        let shouldMarkRead = !notification.isRead
        let notificationID = notification.id
        let store = liveStore

        dismiss()

        if shouldMarkRead {
            Task {
                _ = try? await store.markNotificationRead(id: notificationID)
            }
        }

        switch destination {
        case .requestDetail(let requestId):
            onSelectRequest(requestId)
        case .downloads:
            if let onSelectDownloads {
                onSelectDownloads()
            } else {
                onSelectRequestsTab?()
            }
        case .requestsList:
            onSelectRequestsTab?()
        }
    }
}
