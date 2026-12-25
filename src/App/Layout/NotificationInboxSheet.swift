import SwiftUI

struct NotificationInboxSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore

    let user: AuthUser
    let server: ServerProfile
    let onSelectRequest: (Int) -> Void
    let onSelectDownloads: (() -> Void)?

    @State private var items: [NotificationDTO] = []
    @State private var currentPage: Int = 1
    @State private var totalPages: Int = 1
    @State private var isLoading: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var isMarkingAll: Bool = false
    @State private var markingIDs: Set<Int> = []
    @State private var errorMessage: String?

    init(
        user: AuthUser,
        server: ServerProfile,
        onSelectRequest: @escaping (Int) -> Void,
        onSelectDownloads: (() -> Void)? = nil
    ) {
        self.user = user
        self.server = server
        self.onSelectRequest = onSelectRequest
        self.onSelectDownloads = onSelectDownloads
    }

    private var hasUnread: Bool {
        liveStore.unreadNotificationCount > 0 || items.contains { !$0.isRead }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        errorBanner(errorMessage)
                    }

                    if isLoading && items.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView()
                                .tint(Color.watchAccent)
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
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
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
                            Text(isMarkingAll ? "Marking…" : "Mark All Read")
                                .font(.subheadline.weight(.semibold))
                        }
                        .disabled(isMarkingAll)
                        .accessibilityIdentifier("notifications.markAllReadButton")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("notifications.doneButton")
                }
            }
        }
        .accessibilityIdentifier("notifications.sheet")
        .task {
            items = liveStore.notifications
            await loadPage(1, replace: true)
        }
        .onChange(of: liveStore.notificationsRevision) { _, _ in
            syncFromLiveStore()
        }
    }

    private var emptyStateCard: some View {
        EditorialCardContainer(title: "Inbox") {
            VStack(spacing: 10) {
                Image(systemName: "bell.slash.fill")
                    .font(.title2)
                    .foregroundStyle(Color.watchAccent)
                Text("You're all caught up")
                    .font(.headline.weight(.semibold))
                Text("Request updates and alerts will appear here in real time.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
        .accessibilityIdentifier("notifications.emptyState")
    }

    private var notificationsListCard: some View {
        EditorialCardContainer(
            title: "Recent Activity",
            trailing: liveStore.unreadNotificationCount > 0
                ? "\(liveStore.unreadNotificationCount) unread"
                : "All read"
        ) {
            VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                ForEach(items) { notification in
                    notificationRow(notification)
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
                    .disabled(isLoadingMore)
                    .padding(.top, 4)
                    .accessibilityIdentifier("notifications.loadMoreButton")
                }
            }
        }
    }

    private func notificationRow(_ notification: NotificationDTO) -> some View {
        let isUnread = !notification.isRead
        let isBusy = markingIDs.contains(notification.id)
        let date = Date(timeIntervalSince1970: TimeInterval(notification.createdAt) / 1000.0)

        return VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await handleTap(notification) }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: notification.category.systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(iconColor(for: notification.category))
                        .frame(width: 34, height: 34)
                        .background(
                            iconColor(for: notification.category).opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if isUnread {
                                Circle()
                                    .fill(Color.watchAccent)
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
                            .foregroundStyle(Color.watchAccent)
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .accessibilityIdentifier("notifications.markRead.\(notification.id)")
                }
            }
        }
        .padding(12)
        .editorialInsetSubCard(highlighted: isUnread)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry") {
                Task { await loadPage(1, replace: true) }
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(Color.watchAccent)
        }
        .padding(12)
        .editorialInsetSubCard()
    }

    private func iconColor(for category: NotificationCategory) -> Color {
        switch category {
        case .requestCreated: Color.watchAccent
        case .requestResolved: .green
        case .downloadFailed: .red
        case .unknown: Color.watchAccent
        }
    }

    private func loadPage(_ page: Int, replace: Bool) async {
        guard let token = session.activeToken else { return }
        errorMessage = nil
        if replace {
            isLoading = true
        } else {
            isLoadingMore = true
        }
        defer {
            isLoading = false
            isLoadingMore = false
        }

        do {
            let response = try await session.apiClient.fetchNotifications(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                page: page,
                pageSize: NotificationUtils.defaultInboxPageSize
            )
            currentPage = response.pagination.page
            totalPages = max(1, response.pagination.totalPages)
            if replace {
                items = NotificationUtils.mergePaginated(existing: [], incoming: response.notifications)
            } else {
                items = NotificationUtils.mergePaginated(existing: items, incoming: response.notifications)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func syncFromLiveStore() {
        let liveByID = Dictionary(uniqueKeysWithValues: liveStore.notifications.map { ($0.id, $0) })
        let updatedExisting = items.map { item -> NotificationDTO in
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

    private func handleTap(_ notification: NotificationDTO) async {
        if !notification.isRead {
            await markSingleRead(notification.id)
        }
        if let requestId = notification.requestId, requestId > 0 {
            AppHaptics.selection()
            dismiss()
            onSelectRequest(requestId)
        } else if notification.category == .downloadFailed, user.role == .admin, let onSelectDownloads {
            AppHaptics.selection()
            dismiss()
            onSelectDownloads()
        }
    }
}
