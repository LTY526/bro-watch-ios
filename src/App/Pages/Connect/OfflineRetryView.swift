import SwiftUI

struct OfflineRetryView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(\.registryTheme) private var theme

    let server: ServerProfile
    let message: String

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    heroBanner
                    retryCard
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Connection Issue")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var heroBanner: some View {
        EditorialHeroBanner(
            systemImage: "wifi.exclamationmark",
            title: server.name,
            subtitle: server.baseURL,
            subtitleLineLimit: 1
        )
        .accessibilityIdentifier("offline.hero")
    }

    private var retryCard: some View {
        EditorialCardContainer(
            title: "Server Unreachable",
            footer: "Your session token is still saved in Keychain so you won't need to sign in again once your server is back."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                InlineStatusBanner(message: message, style: .error)
                    .accessibilityIdentifier("offline.errorBanner")

                Button {
                    AppHaptics.selection()
                    Task {
                        await session.retryOfflineSession()
                    }
                } label: {
                    HStack(spacing: 8) {
                        if session.isWorking {
                            ProgressView()
                                .controlSize(.small)
                                .tint(theme.onAccent)
                        }
                        Text(session.isWorking ? "Retrying…" : "Retry Connection")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .controlSize(.large)
                .disabled(session.isWorking)
                .accessibilityIdentifier("offline.retryButton")

                Button {
                    AppHaptics.selection()
                    session.changeServer()
                } label: {
                    Text("Switch Server")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .controlSize(.large)
                .disabled(session.isWorking)
                .accessibilityIdentifier("offline.switchServerButton")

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
                .controlSize(.large)
                .disabled(session.isWorking)
                .accessibilityIdentifier("offline.signOutButton")
            }
        }
    }
}
