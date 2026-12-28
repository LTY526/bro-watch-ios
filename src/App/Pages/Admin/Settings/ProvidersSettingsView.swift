import SwiftUI

extension FulfillmentProviderDTO {
    static func color(forAccentToken accentToken: String) -> Color {
        switch accentToken.lowercased() {
        case "cyan": .cyan
        case "teal": Color.watchAccent
        case "amber", "orange": .orange
        case "indigo": .indigo
        case "green": .green
        default: Color.watchAccent
        }
    }

    var accentColor: Color {
        Self.color(forAccentToken: accentToken)
    }

    var statusTint: Color {
        if !enabled { return .secondary }
        return configured ? .green : .orange
    }
}

struct ProvidersSettingsView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let store: AdminSettingsStore

    @State private var togglingProviderIDs: Set<String> = []
    @State private var actionError: String?

    var body: some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                if store.isLegacyFallbackMode {
                    InlineStatusBanner(
                        title: "Legacy Server Compatibility",
                        message: "Connected to a v0.4.0 server. Per-provider download limits and AIOStreams/Direct URL toggles require bro-watch v0.5.0 or newer.",
                        style: .info
                    )
                    .accessibilityIdentifier("admin.settings.providers.legacyBanner")
                }

                if let error = actionError ?? store.providersLoadError {
                    InlineStatusBanner(
                        message: error,
                        style: .error,
                        onDismiss: { actionError = nil }
                    )
                    .accessibilityIdentifier("admin.settings.providers.errorBanner")
                }

                if store.isLoadingProviders && store.providers.isEmpty {
                    EditorialCardContainer(title: "Fulfillment Providers") {
                        ProgressView("Loading providers…")
                            .tint(Color.watchAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                } else {
                    let enabledCount = store.providers.filter(\.enabled).count
                    EditorialCardContainer(
                        title: "Fulfillment Providers",
                        trailing: "\(enabledCount) of \(store.providers.count) Enabled",
                        footer: "Source Picker automatically hides disabled or unconfigured providers. Tap a provider to edit credentials, test connectivity, or configure per-provider download limits."
                    ) {
                        if store.providers.isEmpty {
                            Text("No fulfillment providers were returned by the server.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .editorialInsetSubCard()
                        } else {
                            VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                                ForEach(store.providers) { provider in
                                    providerRow(provider)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Fulfillment Providers")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await reload()
        }
        .task {
            if store.providers.isEmpty {
                await reload()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.settings.providers.root")
    }

    private func providerRow(_ provider: FulfillmentProviderDTO) -> some View {
        let isBusy = togglingProviderIDs.contains(provider.id)
        let toggleDisabled = isBusy || (store.isLegacyFallbackMode && provider.id != "openlist")

        return HStack(spacing: 10) {
            NavigationLink {
                ProviderDetailSettingsView(
                    server: server,
                    store: store,
                    providerID: provider.id
                )
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: provider.sfSymbolName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(provider.accentColor)
                        .frame(width: 34, height: 34)
                        .background(
                            provider.accentColor.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(provider.displayName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            StatusPillBadge(provider.statusLabel, tint: provider.statusTint)
                        }

                        if !provider.description.isEmpty {
                            Text(provider.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }

                        if provider.downloadLimits.hasCustomOverrides {
                            HStack(spacing: 4) {
                                Image(systemName: "speedometer")
                                    .font(.caption2)
                                Text(provider.downloadLimits.summaryText)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(Color.watchAccent)
                            .padding(.top, 1)
                        }
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("admin.settings.providers.row.\(provider.id)")

            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 51, height: 31)
            } else {
                Toggle(
                    isOn: Binding(
                        get: { provider.enabled },
                        set: { nextValue in
                            Task { await toggleProvider(provider, enabled: nextValue) }
                        }
                    )
                ) {
                    EmptyView()
                }
                .labelsHidden()
                .tint(Color.watchAccent)
                .disabled(toggleDisabled)
                .accessibilityLabel("Enable \(provider.displayName)")
                .accessibilityIdentifier("admin.settings.providers.toggle.\(provider.id)")
            }
        }
        .padding(12)
        .editorialInsetSubCard()
    }

    private func reload() async {
        guard let token = session.activeToken else { return }
        if store.isLegacyFallbackMode {
            await store.load(apiClient: session.apiClient, server: server, token: token)
        } else {
            await store.loadProviders(apiClient: session.apiClient, server: server, token: token)
        }
    }

    private func toggleProvider(_ provider: FulfillmentProviderDTO, enabled: Bool) async {
        guard let token = session.activeToken else { return }
        guard !togglingProviderIDs.contains(provider.id) else { return }

        actionError = nil
        togglingProviderIDs.insert(provider.id)
        defer { togglingProviderIDs.remove(provider.id) }

        do {
            if store.isLegacyFallbackMode {
                guard provider.id == "openlist" else { return }
                var legacyPayload = UpdateSettingsPayload()
                legacyPayload.openlistEnabled = enabled
                _ = try await store.saveLegacyProviderFallback(
                    apiClient: session.apiClient,
                    server: server,
                    token: token,
                    id: provider.id,
                    settingsPayload: legacyPayload
                )
            } else {
                _ = try await store.saveProvider(
                    apiClient: session.apiClient,
                    server: server,
                    token: token,
                    id: provider.id,
                    payload: UpdateProviderPayload(enabled: enabled)
                )
            }
            AppHaptics.success()
        } catch {
            AppHaptics.error()
            actionError = error.localizedDescription
        }
    }
}
