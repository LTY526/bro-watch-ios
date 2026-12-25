import SwiftUI

struct AppShell: View {
    @Environment(AuthSessionStore.self) private var session

    let user: AuthUser
    let server: ServerProfile

    var body: some View {
        TabView {
            ShellStubTabView(
                title: "Discover",
                subtitle: "Browse trending catalogs, search titles, and inspect media details.",
                milestone: "Arriving in T05",
                systemImage: "safari.fill",
                identifier: "shell.stub.discover"
            )
            .tabItem {
                Label("Discover", systemImage: "safari")
            }

            ShellStubTabView(
                title: "Requests",
                subtitle: "Track your media requests, status updates, and fulfillment history.",
                milestone: "Arriving in T06",
                systemImage: "tray.full.fill",
                identifier: "shell.stub.requests"
            )
            .tabItem {
                Label("Requests", systemImage: "tray.full")
            }

            if user.role == .admin {
                ShellStubTabView(
                    title: "Downloads",
                    subtitle: "Monitor active aria2 transfers, speed, ETA, and download history.",
                    milestone: "Arriving in T07",
                    systemImage: "arrow.down.circle.fill",
                    identifier: "shell.stub.downloads"
                )
                .tabItem {
                    Label("Downloads", systemImage: "arrow.down.circle")
                }

                ShellAccountAndAdminView(user: user, server: server, isAdminHub: true)
                    .tabItem {
                        Label("Admin", systemImage: "shield.lefthalf.filled")
                    }
            } else {
                ShellAccountAndAdminView(user: user, server: server, isAdminHub: false)
                    .tabItem {
                        Label("Account", systemImage: "person.crop.circle")
                    }
            }
        }
        .tint(Color.watchAccent)
        .accessibilityIdentifier("shell.tabView")
    }
}

private struct ShellStubTabView: View {
    @Environment(\.registryTheme) private var theme

    let title: String
    let subtitle: String
    let milestone: String
    let systemImage: String
    let identifier: String

    var body: some View {
        NavigationStack {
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
}

private struct ShellAccountAndAdminView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(AppearanceStore.self) private var appearance
    @Environment(\.registryTheme) private var theme

    let user: AuthUser
    let server: ServerProfile
    let isAdminHub: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    sessionCard
                    if isAdminHub {
                        adminToolsPreviewCard
                    }
                    appearanceCard
                    actionsCard
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle(isAdminHub ? "Admin" : "Account")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var sessionCard: some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        return HStack(spacing: 14) {
            Image(systemName: user.role == .admin ? "shield.lefthalf.filled" : "person.crop.circle.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.watchHeroHighlight)
                .frame(width: 48, height: 48)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(user.username)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    Text(user.role.displayName)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.watchHeroSurface)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.watchHeroHighlight, in: Capsule())
                }
                Text("\(server.name) · \(server.baseURL)")
                    .font(.caption)
                    .foregroundStyle(Color.watchHeroHighlight.opacity(0.92))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.watchHeroSurface, in: shape)
        .overlay {
            shape.stroke(Color.watchHeroHighlight.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("shell.sessionHero")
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

    private var appearanceCard: some View {
        EditorialCardContainer(
            title: "Appearance",
            trailing: appearance.mode.displayName,
            footer: "Switches between System, Light, and Dark palettes."
        ) {
            HStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                ForEach(AppearanceMode.allCases) { mode in
                    let isSelected = appearance.mode == mode
                    Button {
                        AppHaptics.selection()
                        appearance.mode = mode
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: mode.systemImage)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(isSelected ? Color.watchAccent : Color.secondary)
                            Text(mode.displayName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .editorialInsetSubCard(highlighted: isSelected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("shell.appearance.\(mode.rawValue)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private var actionsCard: some View {
        EditorialCardContainer(title: "Server & Session") {
            VStack(spacing: 10) {
                Button {
                    AppHaptics.selection()
                    session.changeServer()
                } label: {
                    Text("Switch Server")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .disabled(session.isWorking)
                .accessibilityIdentifier("shell.switchServerButton")

                Button(role: .destructive) {
                    AppHaptics.warning()
                    Task {
                        await session.signOut()
                    }
                } label: {
                    Text(session.isWorking ? "Signing Out…" : "Sign Out")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryDestructive)
                .disabled(session.isWorking)
                .accessibilityIdentifier("shell.signOutButton")
            }
        }
    }
}
