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
            .tag(AppShellTab.discover)
            .tabItem {
                Label("Discover", systemImage: "safari")
            }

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
            .tag(AppShellTab.requests)
            .badge(liveStore.pendingRequestCount)
            .tabItem {
                Label("Requests", systemImage: "tray.full")
            }

            if user.role == .admin {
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
                            .tint(Color.watchAccent)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.watchPaper.ignoresSafeArea())
                    }
                }
                .tag(AppShellTab.downloads)
                .badge(liveStore.activeDownloadCount)
                .tabItem {
                    Label("Downloads", systemImage: "arrow.down.circle")
                }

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
                .tag(AppShellTab.admin)
                .tabItem {
                    Label("Admin", systemImage: "shield.lefthalf.filled")
                }
            } else {
                NavigationStack {
                    AccountView(user: user, server: server)
                        .globalShellToolbar(
                            onOpenNotifications: { showingNotifications = true },
                            onOpenCredits: { showingCredits = true }
                        )
                }
                .tag(AppShellTab.account)
                .tabItem {
                    Label("Account", systemImage: "person.crop.circle")
                }
            }
        }
        .tint(Color.watchAccent)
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
        let tintColor: Color = isDepleted ? .red : Color.watchAccent

        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: summary.unlimited ? "infinity" : "sparkles")
                    .font(.caption.weight(.bold))
                Text(CreditUtils.formatBalancePill(summary))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
            }
            .foregroundStyle(tintColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tintColor.opacity(0.14), in: Capsule())
            .overlay {
                if isDepleted {
                    Capsule()
                        .strokeBorder(Color.red.opacity(0.35), lineWidth: 1)
                }
            }
        }
        .buttonStyle(.plain)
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
            ZStack(alignment: .topTrailing) {
                Image(systemName: unreadCount > 0 ? "bell.badge.fill" : "bell")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(unreadCount > 0 ? Color.watchAccent : Color.primary)
                    .padding(4)

                if !badgeText.isEmpty {
                    Text(badgeText)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.watchOnAccent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.watchAccent, in: Capsule())
                        .offset(x: 6, y: -4)
                        .accessibilityIdentifier("toolbar.notificationsBadge")
                }
            }
        }
        .buttonStyle(.plain)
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

// MARK: - Tab Stub Views

private struct ShellStubTabView: View {
    let title: String
    let subtitle: String
    let milestone: String
    let systemImage: String
    let identifier: String

    var body: some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                EditorialCardContainer(title: title, trailing: milestone) {
                    HStack(spacing: 14) {
                        Image(systemName: systemImage)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Color.watchAccent)
                            .frame(width: 44, height: 44)
                            .background(Color.watchAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .editorialInsetSubCard()
                }
                .accessibilityIdentifier(identifier)
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }
}
