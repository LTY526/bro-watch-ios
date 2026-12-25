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
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        return HStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.watchHeroHighlight)
                .frame(width: 48, height: 48)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(server.name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(server.baseURL)
                    .font(.caption.weight(.medium))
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
                                .tint(theme.onAccent)
                        }
                        Text(session.isWorking ? "Retrying…" : "Retry Connection")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.registry)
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
                .disabled(session.isWorking)
                .accessibilityIdentifier("offline.switchServerButton")

                Button(role: .destructive) {
                    AppHaptics.warning()
                    Task {
                        await session.signOut()
                    }
                } label: {
                    Text("Sign Out")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryGhost)
                .disabled(session.isWorking)
                .accessibilityIdentifier("offline.signOutButton")
            }
        }
    }
}
