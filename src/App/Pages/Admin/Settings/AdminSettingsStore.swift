import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AdminSettingsStore {
    private(set) var settings: PublicSettings?
    private(set) var isLoading: Bool = false
    private(set) var loadError: String?

    func load(apiClient: BroWatchAPIClient, server: ServerProfile, token: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await apiClient.fetchSettings(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id
            )
            settings = response.settings
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    @discardableResult
    func save(
        apiClient: BroWatchAPIClient,
        server: ServerProfile,
        token: String,
        payload: UpdateSettingsPayload
    ) async throws -> PublicSettings {
        let response = try await apiClient.updateSettings(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id,
            payload: payload
        )
        settings = response.settings
        loadError = nil
        return response.settings
    }
}

struct ServerSettingsView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let store: AdminSettingsStore

    var body: some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                if let loadError = store.loadError {
                    InlineStatusBanner(message: loadError, style: .error)
                        .accessibilityIdentifier("admin.settings.errorBanner")
                }

                if store.isLoading && store.settings == nil {
                    EditorialCardContainer(title: "Configuration") {
                        ProgressView("Loading settings…")
                            .tint(Color.watchAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                } else if let settings = store.settings {
                    EditorialCardContainer(
                        title: "Server Configuration",
                        footer: "Each section saves independently and preserves untouched write-only secrets."
                    ) {
                        VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                            NavigationLink {
                                StreamAddonSettingsView(server: server, store: store)
                            } label: {
                                settingsRow(
                                    title: "Stream Addon",
                                    subtitle: settings.hasAIOStreamsUrl
                                        ? (settings.aiostreamsHostHint ?? "Configured (write-only)")
                                        : "Not configured",
                                    icon: "sparkles.tv",
                                    badge: settings.hasAIOStreamsUrl ? "Configured" : nil
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("admin.settings.streamAddonLink")

                            NavigationLink {
                                JellyfinSettingsView(server: server, store: store)
                            } label: {
                                settingsRow(
                                    title: "Jellyfin & Library Roots",
                                    subtitle: settings.jellyfinEnabled
                                        ? "\(settings.libraryRoots.count) library roots · Visibility filters"
                                        : "Disabled · \(settings.libraryRoots.count) library roots",
                                    icon: "play.tv",
                                    badge: settings.jellyfinEnabled ? "Enabled" : nil
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("admin.settings.jellyfinLink")

                            NavigationLink {
                                DownloaderSettingsView(server: server, store: store)
                            } label: {
                                settingsRow(
                                    title: "Downloader",
                                    subtitle: "\(settings.maxConcurrentDownloads) concurrent · \(settings.downloadSplit) connections",
                                    icon: "arrow.down.circle",
                                    badge: settings.downloadSpeedLimit == "0" ? "Unlimited" : settings.downloadSpeedLimit
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("admin.settings.downloaderLink")

                            NavigationLink {
                                CreditsSettingsView(server: server, store: store)
                            } label: {
                                settingsRow(
                                    title: "Request Credits",
                                    subtitle: settings.creditsEnabled
                                        ? "\(settings.defaultDailyCredits)/day · \(settings.serverTimezone)"
                                        : "Disabled · \(settings.serverTimezone)",
                                    icon: "sparkles",
                                    badge: settings.creditsEnabled ? "Enabled" : "Off"
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("admin.settings.creditsLink")

                            NavigationLink {
                                NotificationsSettingsView(server: server, store: store)
                            } label: {
                                settingsRow(
                                    title: "Notifications & Email",
                                    subtitle: settings.emailEnabled
                                        ? "\(settings.emailProvider.displayName) · \(settings.adminEmailRecipients.count) static recipients"
                                        : "Outbound email disabled",
                                    icon: "envelope.badge",
                                    badge: settings.emailEnabled ? settings.emailProvider.displayName : "Off"
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("admin.settings.notificationsLink")

                            NavigationLink {
                                SubtitlesSettingsView(server: server, store: store)
                            } label: {
                                let langs = settings.subtitlePreferredLanguages.isEmpty
                                    ? "Default languages"
                                    : settings.subtitlePreferredLanguages.map { $0.uppercased() }.joined(separator: ", ")
                                settingsRow(
                                    title: "Subtitles (OpenSubtitles)",
                                    subtitle: settings.hasOpensubtitlesApiKey
                                        ? "\(langs)\(settings.opensubtitlesUsername.map { " · \($0)" } ?? "")"
                                        : "Not configured · \(langs)",
                                    icon: "captions.bubble",
                                    badge: settings.hasOpensubtitlesApiKey ? "Configured" : nil
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("admin.settings.subtitlesLink")

                            NavigationLink {
                                OpenListSettingsView(server: server, store: store)
                            } label: {
                                let modeLabel = settings.openlistDownloadMode.displayName
                                settingsRow(
                                    title: "OpenList Cloud Drive",
                                    subtitle: settings.openlistEnabled
                                        ? "\(settings.openlistUrl ?? "URL not set") · \(modeLabel)"
                                        : "Disabled · \(modeLabel)",
                                    icon: "externaldrive.connected.to.line.below",
                                    badge: settings.openlistEnabled ? modeLabel : "Off"
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("admin.settings.openlistLink")
                        }
                    }
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Server Settings")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await reload()
        }
        .task {
            await reload()
        }
    }

    private func reload() async {
        guard let token = session.activeToken else { return }
        await store.load(apiClient: session.apiClient, server: server, token: token)
    }

    private func settingsRow(title: String, subtitle: String, icon: String, badge: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.watchAccent)
                .frame(width: 32, height: 32)
                .background(Color.watchAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let badge {
                        StatusPillBadge(badge, tint: Color.watchAccent)
                    }
                }
                Text(subtitle)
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
        .editorialInsetSubCard()
    }
}
