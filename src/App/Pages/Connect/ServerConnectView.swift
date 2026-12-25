import SwiftUI

struct ServerConnectView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(\.registryTheme) private var theme

    @State private var urlInput: String = ""
    @State private var displayNameInput: String = ""
    @State private var removingServer: ServerProfile?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    heroBanner
                    connectCard
                    if !session.registry.servers.isEmpty {
                        savedServersCard
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("bro-watch")
            .navigationBarTitleDisplayMode(.large)
            .alert(
                "Remove Saved Server?",
                isPresented: Binding(
                    get: { removingServer != nil },
                    set: { if !$0 { removingServer = nil } }
                ),
                presenting: removingServer
            ) { server in
                Button("Remove", role: .destructive) {
                    removingServer = nil
                    AppHaptics.warning()
                    session.removeServer(server)
                }
                Button("Cancel", role: .cancel) {
                    removingServer = nil
                }
            } message: { server in
                Text("Remove \(server.name) (\(server.baseURL)) and its saved session from this device?")
            }
        }
    }

    private var heroBanner: some View {
        EditorialHeroBanner(
            systemImage: "play.tv.fill",
            title: "Connect to Server",
            subtitle: "Enter your self-hosted bro-watch URL over HTTPS, LAN, or Tailscale."
        )
        .accessibilityIdentifier("connect.hero")
    }

    private var connectCard: some View {
        EditorialCardContainer(
            title: "Server Address",
            trailing: "API v1",
            footer: "Root origin only (e.g. https://watch.example.com or http://192.168.1.50:8080)."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Server URL")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("https://watch.example.com", text: $urlInput)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit(connect)
                        .onChange(of: urlInput) { _, _ in
                            session.clearError()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("connect.urlField")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Display Name (Optional)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("Home Server", text: $displayNameInput)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.go)
                        .onSubmit(connect)
                        .onChange(of: displayNameInput) { _, _ in
                            session.clearError()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("connect.nameField")
                }

                if let error = session.inlineError {
                    InlineStatusBanner(message: error, style: .error)
                        .accessibilityIdentifier("connect.errorBanner")
                }

                Button(action: connect) {
                    HStack(spacing: 8) {
                        if session.isWorking {
                            ProgressView()
                                .controlSize(.small)
                                .tint(theme.onAccent)
                        }
                        Text(session.isWorking ? "Checking Server…" : "Connect")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .controlSize(.large)
                .disabled(session.isWorking)
                .accessibilityIdentifier("connect.submitButton")
            }
        }
    }

    private var savedServersCard: some View {
        EditorialCardContainer(
            title: "Saved Servers",
            trailing: "\(session.registry.servers.count)",
            footer: "Each server keeps its own URL and Keychain session token."
        ) {
            VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                ForEach(session.registry.servers) { server in
                    HStack(spacing: 12) {
                        Button {
                            AppHaptics.selection()
                            Task {
                                await session.switchServer(to: server)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(server.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if session.registry.activeServerID == server.id {
                                        Text("Active")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Color.watchAccent)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.watchAccent.opacity(0.14), in: Capsule())
                                    }
                                }
                                Text(server.baseURL)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if let lastConnectedAt = server.lastConnectedAt {
                                    Text("Connected \(WatchFormatting.relativeTimestamp(lastConnectedAt))")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(session.isWorking)
                        .accessibilityIdentifier("connect.savedServer.\(server.baseURL)")

                        Button(role: .destructive) {
                            AppHaptics.warning()
                            removingServer = server
                        } label: {
                            Image(systemName: "trash")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.negative)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(session.isWorking)
                        .accessibilityLabel("Remove \(server.name)")
                        .accessibilityIdentifier("connect.removeServer.\(server.baseURL)")
                    }
                    .padding(12)
                    .editorialInsetSubCard(highlighted: session.registry.activeServerID == server.id)
                }
            }
        }
    }

    private func connect() {
        AppHaptics.selection()
        Task {
            await session.connectServer(rawURL: urlInput, displayName: displayNameInput)
        }
    }
}
