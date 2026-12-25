import SwiftUI

struct ServerConnectView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(\.registryTheme) private var theme

    @State private var urlInput: String = ""
    @State private var displayNameInput: String = ""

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
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("bro-watch")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var heroBanner: some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        return HStack(spacing: 14) {
            Image(systemName: "play.tv.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.watchHeroHighlight)
                .frame(width: 48, height: 48)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text("Connect to Server")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                Text("Enter your self-hosted bro-watch URL over HTTPS, LAN, or Tailscale.")
                    .font(.subheadline)
                    .foregroundStyle(Color.watchHeroHighlight.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.watchHeroSurface, in: shape)
        .overlay {
            shape.stroke(Color.watchHeroHighlight.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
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
                                .tint(theme.onAccent)
                        }
                        Text(session.isWorking ? "Checking Server…" : "Connect")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.registry)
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
                            session.removeServer(server)
                        } label: {
                            Image(systemName: "trash")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.negative)
                                .frame(width: 36, height: 36)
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

struct InlineStatusBanner: View {
    enum Style {
        case error
        case warning
        case notice
    }

    @Environment(\.registryTheme) private var theme

    let title: String?
    let message: String
    let style: Style

    init(title: String? = nil, message: String, style: Style) {
        self.title = title
        self.message = message
        self.style = style
    }

    var body: some View {
        let tintColor: Color = switch style {
        case .error: theme.negative
        case .warning: .orange
        case .notice: Color.watchAccent
        }
        let iconName = switch style {
        case .error: "exclamationmark.triangle.fill"
        case .warning: "clock.fill"
        case .notice: "info.circle.fill"
        }

        HStack(alignment: .top, spacing: 10) {
            Image(systemName: iconName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tintColor)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                if let title, !title.isEmpty {
                    Text(title)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.primary)
                }
                Text(message)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(tintColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tintColor.opacity(0.28), lineWidth: 1)
        }
    }
}
