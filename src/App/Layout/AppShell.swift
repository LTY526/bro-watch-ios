import SwiftUI

enum AppShellTab: Hashable {
    case discover
    case requests
    case downloads
    case admin
    case account
}

struct AppShell: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore

    let user: AuthUser
    let server: ServerProfile

    @State private var selectedTab: AppShellTab = .discover
    @State private var showingNotifications: Bool = false
    @State private var showingCredits: Bool = false
    @State private var pendingDeepLinkRequestID: Int?
    @State private var requestsNavigationPath = NavigationPath()
    @State private var requestsStore: RequestsStore?
    @State private var downloadsStore: DownloadsStore?

    private var shellSessionKey: String {
        "\(server.id.uuidString)-\(user.id)-\(user.role.rawValue)-\(session.activeToken ?? "")"
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Discover", systemImage: "safari", value: AppShellTab.discover) {
                NavigationStack {
                    DiscoverView(
                        user: user,
                        server: server,
                        apiClient: session.apiClient,
                        token: session.activeToken ?? ""
                    )
                    .globalShellToolbar(
                        onOpenNotifications: { showingNotifications = true },
                        onOpenCredits: { showingCredits = true }
                    )
                }
            }

            Tab("Requests", systemImage: "tray.full", value: AppShellTab.requests) {
                NavigationStack(path: $requestsNavigationPath) {
                    RequestsView(
                        user: user,
                        server: server,
                        store: requestsStore,
                        navigationPath: $requestsNavigationPath,
                        deepLinkRequestID: $pendingDeepLinkRequestID
                    )
                    .globalShellToolbar(
                        onOpenNotifications: { showingNotifications = true },
                        onOpenCredits: { showingCredits = true }
                    )
                }
            }
            .badge(liveStore.pendingRequestCount)

            if user.role == .admin {
                Tab("Downloads", systemImage: "arrow.down.circle", value: AppShellTab.downloads) {
                    NavigationStack {
                        if let downloadsStore {
                            DownloadsView(
                                user: user,
                                server: server,
                                store: downloadsStore
                            )
                            .globalShellToolbar(
                                onOpenNotifications: { showingNotifications = true },
                                onOpenCredits: { showingCredits = true }
                            )
                        } else {
                            ProgressView()
                                .tint(BroColor.accent)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(BroColor.paper.ignoresSafeArea())
                        }
                    }
                }
                .badge(liveStore.activeDownloadCount)

                Tab("Admin", systemImage: "shield.lefthalf.filled", value: AppShellTab.admin) {
                    NavigationStack {
                        AdminHubView(
                            user: user,
                            server: server,
                            onOpenNotifications: { showingNotifications = true },
                            onOpenCredits: { showingCredits = true }
                        )
                        .globalShellToolbar(
                            onOpenNotifications: { showingNotifications = true },
                            onOpenCredits: { showingCredits = true }
                        )
                    }
                }
            } else {
                Tab("Account", systemImage: "person.crop.circle", value: AppShellTab.account) {
                    NavigationStack {
                        AccountView(user: user, server: server, isRootTab: true)
                            .globalShellToolbar(
                                onOpenNotifications: { showingNotifications = true },
                                onOpenCredits: { showingCredits = true }
                            )
                    }
                }
            }
        }
        .tint(BroColor.accent)
        .environment(downloadsStore)
        .accessibilityIdentifier("shell.tabView")
        .task(id: shellSessionKey) {
            guard let token = session.activeToken else {
                if let existingRequests = requestsStore {
                    existingRequests.detach(from: liveStore)
                }
                if let existingDownloads = downloadsStore {
                    existingDownloads.detach(from: liveStore)
                }
                liveStore.setActiveDownloadCount(0)
                return
            }

            let activeRequestsStore: RequestsStore
            if let existing = requestsStore {
                activeRequestsStore = existing
            } else {
                let created = RequestsStore(apiClient: session.apiClient)
                requestsStore = created
                activeRequestsStore = created
            }
            activeRequestsStore.attach(user: user, server: server, token: token, liveStore: liveStore)

            guard user.role == .admin else {
                if let existing = downloadsStore {
                    existing.detach(from: liveStore)
                }
                liveStore.setActiveDownloadCount(0)
                return
            }
            let activeStore: DownloadsStore
            if let existing = downloadsStore {
                activeStore = existing
            } else {
                let created = DownloadsStore(apiClient: session.apiClient)
                downloadsStore = created
                activeStore = created
            }
            activeStore.attach(user: user, server: server, token: token, liveStore: liveStore)
            await activeStore.loadInitialActiveIfNeeded()
        }
        .onChange(of: liveStore.creditsEnabled) { _, enabled in
            if !enabled && showingCredits {
                showingCredits = false
            }
        }
        .onDisappear {
            if let existingRequests = requestsStore {
                existingRequests.detach(from: liveStore)
            }
            if let existing = downloadsStore {
                existing.detach(from: liveStore)
            }
        }
        .sheet(isPresented: $showingNotifications) {
            NotificationInboxSheet(
                user: user,
                server: server,
                onSelectRequest: { requestId in
                    pendingDeepLinkRequestID = requestId
                    selectedTab = .requests
                },
                onSelectRequestsTab: {
                    pendingDeepLinkRequestID = nil
                    requestsNavigationPath = NavigationPath()
                    selectedTab = .requests
                },
                onSelectDownloads: user.role == .admin ? {
                    selectedTab = .downloads
                } : nil
            )
        }
        .sheet(isPresented: $showingCredits) {
            CreditHistorySheet(server: server)
        }
    }
}

// MARK: - Global Toolbar Controls

struct CreditPillButton: View {
    let summary: CreditSummaryDTO
    let action: () -> Void

    private var isDepleted: Bool {
        CreditUtils.isBalanceDepleted(summary)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                Text(CreditUtils.formatBalancePill(summary))
                    .monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isDepleted ? BroColor.statusNegative : BroColor.accent)
        }
        .accessibilityLabel(summary.unlimited ? "Unlimited request credits" : "Request credits \(CreditUtils.formatBalancePill(summary))")
        .accessibilityIdentifier("toolbar.creditsButton")
    }
}

struct NotificationBellButton: View {
    let unreadCount: Int
    let action: () -> Void

    private var badgeText: String {
        NotificationUtils.formatUnreadBadge(unreadCount)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: unreadCount > 0 ? "bell.fill" : "bell")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(unreadCount > 0 ? BroColor.accent : Color.primary)

                if !badgeText.isEmpty {
                    Text(badgeText)
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(BroColor.onAccent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(BroColor.accent, in: Capsule())
                        .accessibilityIdentifier("toolbar.notificationsBadge")
                }
            }
        }
        .accessibilityLabel(unreadCount > 0 ? "Notifications, \(unreadCount) unread" : "Notifications")
        .accessibilityIdentifier("toolbar.notificationsButton")
    }
}

private struct GlobalShellToolbarModifier: ViewModifier {
    @Environment(LiveSessionStore.self) private var liveStore

    let onOpenNotifications: () -> Void
    let onOpenCredits: () -> Void

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if liveStore.creditsEnabled, let summary = liveStore.creditSummary {
                    CreditPillButton(summary: summary) {
                        AppHaptics.selection()
                        onOpenCredits()
                    }
                }

                NotificationBellButton(unreadCount: liveStore.unreadNotificationCount) {
                    AppHaptics.selection()
                    onOpenNotifications()
                }
            }
        }
    }
}

extension View {
    func globalShellToolbar(
        onOpenNotifications: @escaping () -> Void,
        onOpenCredits: @escaping () -> Void
    ) -> some View {
        modifier(GlobalShellToolbarModifier(
            onOpenNotifications: onOpenNotifications,
            onOpenCredits: onOpenCredits
        ))
    }
}
