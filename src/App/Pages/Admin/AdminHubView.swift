import SwiftUI

struct AdminHubView: View {
    @Environment(AuthSessionStore.self) private var session

    let user: AuthUser
    let server: ServerProfile
    let onOpenNotifications: () -> Void
    let onOpenCredits: () -> Void

    @State private var settingsStore = AdminSettingsStore()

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
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                administrationCard
                accountCard
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Admin")
        .navigationBarTitleDisplayMode(.large)
    }

    private var administrationCard: some View {
        EditorialCardContainer(
            title: "Server Administration",
            footer: "Manage user accounts, per-user credits, server configuration, and durable background jobs."
        ) {
            VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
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
                        icon: "paperplane.fill"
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
        EditorialCardContainer(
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
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.watchAccent)
                        .frame(width: 32, height: 32)
                        .background(Color.watchAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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

    private func hubRow(title: String, subtitle: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.watchAccent)
                .frame(width: 32, height: 32)
                .background(Color.watchAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .editorialInsetSubCard()
    }
}
