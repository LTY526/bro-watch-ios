import SwiftUI

struct AdminHubView: View {
    @Environment(AuthSessionStore.self) private var session

    let user: AuthUser
    let server: ServerProfile
    let onOpenNotifications: () -> Void
    let onOpenCredits: () -> Void

    @State private var settingsStore = AdminSettingsStore()
    @State private var outboxAlertCount: Int = 0

    init(
        user: AuthUser,
        server: ServerProfile,
        onOpenNotifications: @escaping () -> Void = {},
        onOpenCredits: @escaping () -> Void = {}
    ) {
        self.user = user
        self.server = server
        self.onOpenNotifications = onOpenNotifications
        self.onOpenCredits = onOpenCredits
    }

    var body: some View {
        ScrollView {
            VStack(spacing: BroLayoutMetrics.sectionSpacing) {
                administrationCard
                accountCard
            }
            .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
            .padding(.top, BroLayoutMetrics.sectionSpacing)
            .padding(.bottom, BroLayoutMetrics.tabBarScrollClearance)
        }
        .background(BroColor.paper.ignoresSafeArea())
        .navigationTitle("Admin")
        .navigationBarTitleDisplayMode(.large)
        .task {
            await loadOutboxAlertCount()
        }
        .onAppear {
            Task { await loadOutboxAlertCount() }
        }
    }

    private var administrationCard: some View {
        BroCardContainer(
            title: "Server Administration",
            footer: "Manage user accounts, per-user credits, server configuration, and durable background jobs."
        ) {
            VStack(spacing: BroLayoutMetrics.insetRowSpacing) {
                NavigationLink {
                    UsersView(user: user, server: server)
                } label: {
                    hubRow(
                        title: "Users & Credits",
                        subtitle: "Accounts, roles, password resets, credit ledger & overrides",
                        icon: "person.2.fill"
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("admin.hub.usersLink")

                NavigationLink {
                    ServerSettingsView(server: server, store: settingsStore)
                } label: {
                    hubRow(
                        title: "Server Settings",
                        subtitle: "Stream addon, Jellyfin, downloader, credits & email",
                        icon: "slider.horizontal.3"
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("admin.hub.settingsLink")

                NavigationLink {
                    OutboxView(server: server)
                } label: {
                    hubRow(
                        title: "Outbox Jobs",
                        subtitle: "Inspect durable delivery jobs and retry failed or dead tasks",
                        icon: "paperplane.fill",
                        alertBadgeCount: outboxAlertCount
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("admin.hub.outboxLink")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.hub.administrationCard")
    }

    private var accountCard: some View {
        BroCardContainer(
            title: "Account & Appearance",
            footer: "Email notification targets, theme appearance, server switching, and sign out."
        ) {
            NavigationLink {
                AccountView(user: user, server: server)
                    .globalShellToolbar(
                        onOpenNotifications: onOpenNotifications,
                        onOpenCredits: onOpenCredits
                    )
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BroColor.accent)
                        .frame(width: 36, height: 36)
                        .background(BroColor.accent.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.username)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("\(server.name) · Email targets & appearance")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(12)
                .broInsetSubCard()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("shell.admin.accountLink")
        }
    }

    private func hubRow(title: String, subtitle: String, icon: String, alertBadgeCount: Int = 0) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BroColor.accent)
                .frame(width: 36, height: 36)
                .background(BroColor.accent.opacity(0.12), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    if alertBadgeCount > 0 {
                        BroStatusPill("\(alertBadgeCount)", tint: BroColor.statusNegative)
                            .accessibilityIdentifier("admin.hub.outboxBadge")
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .broInsetSubCard()
    }

    private func loadOutboxAlertCount() async {
        guard let token = session.activeToken else { return }
        if let response = try? await session.apiClient.fetchOutboxJobs(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id,
            statusQuery: "failed,dead"
        ) {
            outboxAlertCount = response.jobs.filter { $0.status == .failed || $0.status == .dead }.count
        }
    }
}
