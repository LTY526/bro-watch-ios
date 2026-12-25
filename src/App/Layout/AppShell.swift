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

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                ShellStubTabView(
                    title: "Discover",
                    subtitle: "Browse trending catalogs, search titles, and inspect media details.",
                    milestone: "Arriving in T05",
                    systemImage: "safari.fill",
                    identifier: "shell.stub.discover"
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

            NavigationStack {
                ShellStubTabView(
                    title: "Requests",
                    subtitle: pendingDeepLinkRequestID.map {
                        "Queued deep link for Request #\($0) (full detail view arrives in T06)."
                    } ?? "Track your media requests, status updates, and fulfillment history.",
                    milestone: "Arriving in T06",
                    systemImage: "tray.full.fill",
                    identifier: "shell.stub.requests"
                )
                .globalShellToolbar(
                    onOpenNotifications: { showingNotifications = true },
                    onOpenCredits: { showingCredits = true }
                )
            }
            .tag(AppShellTab.requests)
            .tabItem {
                Label("Requests", systemImage: "tray.full")
            }

            if user.role == .admin {
                NavigationStack {
                    ShellStubTabView(
                        title: "Downloads",
                        subtitle: "Monitor active aria2 transfers, speed, ETA, and download history.",
                        milestone: "Arriving in T07",
                        systemImage: "arrow.down.circle.fill",
                        identifier: "shell.stub.downloads"
                    )
                    .globalShellToolbar(
                        onOpenNotifications: { showingNotifications = true },
                        onOpenCredits: { showingCredits = true }
                    )
                }
                .tag(AppShellTab.downloads)
                .badge(liveStore.activeDownloadCount)
                .tabItem {
                    Label("Downloads", systemImage: "arrow.down.circle")
                }

                NavigationStack {
                    AdminTabStubView(user: user, server: server)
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
        .accessibilityIdentifier("shell.tabView")
        .sheet(isPresented: $showingNotifications) {
            NotificationInboxSheet(
                user: user,
                server: server,
                onSelectRequest: { requestId in
                    pendingDeepLinkRequestID = requestId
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

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: summary.unlimited ? "infinity" : "sparkles")
                    .font(.caption.weight(.bold))
                Text(CreditUtils.formatBalancePill(summary))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
            }
            .foregroundStyle(Color.watchAccent)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.watchAccent.opacity(0.14), in: Capsule())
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

private extension View {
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

private struct AdminTabStubView: View {
    @Environment(\.registryTheme) private var theme

    let user: AuthUser
    let server: ServerProfile

    var body: some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                adminToolsPreviewCard
                accountEntryCard
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Admin")
        .navigationBarTitleDisplayMode(.large)
    }

    private var adminToolsPreviewCard: some View {
        EditorialCardContainer(
            title: "Server Administration",
            trailing: "Arriving in T08",
            footer: "Users, credit overrides, server settings, and notification outbox."
        ) {
            VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                adminRow(title: "Users & Credits", icon: "person.2.fill")
                adminRow(title: "Server Settings", icon: "slider.horizontal.3")
                adminRow(title: "Notification Outbox", icon: "paperplane.fill")
            }
        }
        .accessibilityIdentifier("shell.adminToolsPreview")
    }

    private var accountEntryCard: some View {
        EditorialCardContainer(
            title: "Account & Preferences",
            footer: "Email notification targets, appearance, server switching, and sign out."
        ) {
            NavigationLink {
                AccountView(user: user, server: server)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.watchAccent)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.username)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("\(server.name) · Email targets & appearance")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .editorialInsetSubCard()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("shell.admin.accountLink")
        }
    }

    private func adminRow(title: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.watchAccent)
                .frame(width: 24)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
            Text("Soon")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .editorialInsetSubCard()
    }
}
