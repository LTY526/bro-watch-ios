import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AdminSettingsStore {
    private(set) var settings: PublicSettings?
    private(set) var providers: [FulfillmentProviderDTO] = []
    private(set) var globalLimits: ProviderGlobalLimitsDTO?
    private(set) var isLegacyFallbackMode: Bool = false
    private(set) var isLoading: Bool = false
    private(set) var isLoadingProviders: Bool = false
    private(set) var loadError: String?
    private(set) var providersLoadError: String?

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
            globalLimits = ProviderGlobalLimitsDTO(from: response.settings)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        await loadProviders(apiClient: apiClient, server: server, token: token)
    }

    func loadProviders(apiClient: BroWatchAPIClient, server: ServerProfile, token: String) async {
        isLoadingProviders = true
        defer { isLoadingProviders = false }
        do {
            let response = try await apiClient.fetchProviders(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id
            )
            providers = Self.sortedProviders(response.providers)
            if let limits = response.globalLimits {
                globalLimits = limits
            } else if let settings {
                globalLimits = ProviderGlobalLimitsDTO(from: settings)
            }
            isLegacyFallbackMode = false
            providersLoadError = nil
        } catch let apiError as APIError where apiError.httpStatusCode == 404 {
            isLegacyFallbackMode = true
            providersLoadError = nil
            if settings == nil,
               let refreshed = try? await apiClient.fetchSettings(
                   baseURL: server.baseURL,
                   token: token,
                   serverID: server.id
               ) {
                settings = refreshed.settings
            }
            if let settings {
                providers = FulfillmentProviderFallback.synthesize(from: settings)
                globalLimits = ProviderGlobalLimitsDTO(from: settings)
            } else {
                providers = []
            }
        } catch {
            isLegacyFallbackMode = false
            providersLoadError = error.localizedDescription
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
        globalLimits = ProviderGlobalLimitsDTO(from: response.settings)
        loadError = nil
        if isLegacyFallbackMode {
            providers = FulfillmentProviderFallback.synthesize(from: response.settings)
        }
        return response.settings
    }

    @discardableResult
    func saveProvider(
        apiClient: BroWatchAPIClient,
        server: ServerProfile,
        token: String,
        id: String,
        payload: UpdateProviderPayload
    ) async throws -> FulfillmentProviderDTO {
        let response = try await apiClient.updateProvider(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id,
            id: id,
            payload: payload
        )
        upsertProvider(response.provider)
        providersLoadError = nil
        // Keep legacy PublicSettings synchronized in memory when a built-in provider updates.
        if let refreshed = try? await apiClient.fetchSettings(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id
        ) {
            settings = refreshed.settings
            globalLimits = ProviderGlobalLimitsDTO(from: refreshed.settings)
        }
        return response.provider
    }

    @discardableResult
    func saveLegacyProviderFallback(
        apiClient: BroWatchAPIClient,
        server: ServerProfile,
        token: String,
        id: String,
        settingsPayload: UpdateSettingsPayload
    ) async throws -> FulfillmentProviderDTO {
        let updatedSettings = try await save(
            apiClient: apiClient,
            server: server,
            token: token,
            payload: settingsPayload
        )
        let synthesized = FulfillmentProviderFallback.synthesize(from: updatedSettings)
        providers = synthesized
        isLegacyFallbackMode = true
        if let match = synthesized.first(where: { $0.id == id }) {
            return match
        }
        throw APIError.decoding("Updated provider \(id) not found in fallback synthesis.")
    }

    func provider(withID id: String) -> FulfillmentProviderDTO? {
        providers.first(where: { $0.id == id })
    }

    private func upsertProvider(_ updated: FulfillmentProviderDTO) {
        if let idx = providers.firstIndex(where: { $0.id == updated.id }) {
            providers[idx] = updated
        } else {
            providers.append(updated)
        }
        providers = Self.sortedProviders(providers)
    }

    private static func sortedProviders(_ list: [FulfillmentProviderDTO]) -> [FulfillmentProviderDTO] {
        list.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.id.localizedCaseInsensitiveCompare(rhs.id) == .orderedAscending
        }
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
                                ProvidersSettingsView(server: server, store: store)
                            } label: {
                                let totalCount = store.providers.count
                                let enabledCount = store.providers.filter(\.enabled).count
                                let activeNames = store.providers
                                    .filter { $0.enabled && $0.configured }
                                    .map(\.shortLabel)
                                let subtitle: String = if !activeNames.isEmpty {
                                    activeNames.joined(separator: " · ")
                                } else if totalCount > 0 {
                                    "No active providers configured"
                                } else {
                                    "Manage stream, cloud drive, and direct sources"
                                }
                                let badge: String? = totalCount > 0 ? "\(enabledCount) of \(totalCount) enabled" : nil
                                settingsRow(
                                    title: "Fulfillment Providers",
                                    subtitle: subtitle,
                                    icon: "square.stack.3d.up.fill",
                                    badge: badge
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("admin.settings.providersLink")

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
