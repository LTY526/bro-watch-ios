import SwiftUI

@main
struct BroWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase

    @State private var appearance: AppearanceStore
    @State private var session: AuthSessionStore
    @State private var liveStore: LiveSessionStore

    init() {
        let env = ProcessInfo.processInfo.environment
        let appearanceStore = AppearanceStore(environment: env, syncsActivePalette: true)
        let registry = ServerRegistryStore(environment: env)
        let tokenStore = TokenStoreFactory.makeDefault(environment: env)

        var protocolClasses: [AnyClass]? = nil
        #if DEBUG
        if env["BRO_WATCH_TEST_STORE"] != nil,
           let rawMode = env["BRO_WATCH_APPEARANCE"],
           let overrideMode = BroAppearanceMode(rawValue: rawMode) {
            appearanceStore.mode = overrideMode
        }
        if env["BRO_WATCH_TEST_STORE"] != nil,
           let rawPreset = env["BRO_WATCH_PRESET"],
           let overridePreset = BroPreset(rawValue: rawPreset) {
            appearanceStore.preset = overridePreset
        }
        if let mockScenario = env["BRO_WATCH_UI_MOCK_SCENARIO"], !mockScenario.isEmpty {
            DebugMockURLProtocol.configure(scenario: mockScenario)
            protocolClasses = [DebugMockURLProtocol.self]
        }
        #endif

        let apiClient = BroWatchAPIClient(protocolClasses: protocolClasses)
        let sseClient = SSEClient(protocolClasses: protocolClasses)
        let authSession = AuthSessionStore(
            apiClient: apiClient,
            registry: registry,
            tokenStore: tokenStore
        )
        let liveSession = LiveSessionStore(
            apiClient: apiClient,
            sseClient: sseClient,
            onSessionExpired: { [weak authSession] serverID in
                authSession?.handleSessionExpired(for: serverID)
            }
        )
        authSession.onWillSignOut = { [weak liveSession] in
            liveSession?.disconnect(clearData: true)
        }

        _appearance = State(initialValue: appearanceStore)
        _session = State(initialValue: authSession)
        _liveStore = State(initialValue: liveSession)
    }

    var body: some Scene {
        WindowGroup {
            RootRouterView()
                .environment(appearance)
                .environment(session)
                .environment(liveStore)
                .preferredColorScheme(appearance.mode.colorScheme)
                .broTheme(BroTheme.from(palette: appearance.preset.palette))
                .task {
                    await session.bootstrap()
                }
                .onChange(of: session.route) { _, newRoute in
                    syncLiveStore(for: newRoute)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    liveStore.handleScenePhase(newPhase)
                }
        }
    }

    private func syncLiveStore(for route: AuthRoute) {
        if case .authenticated(let user, let server) = route,
           let token = session.activeToken {
            liveStore.sync(
                user: user,
                server: server,
                token: token,
                emailEnabled: session.emailEnabled
            )
        } else {
            liveStore.disconnect(clearData: true)
        }
    }
}

private struct RootRouterView: View {
    @Environment(AuthSessionStore.self) private var session

    var body: some View {
        switch session.route {
        case .bootstrapping:
            VStack(spacing: 14) {
                ProgressView()
                    .tint(BroColor.accent)
                Text("Connecting to bro-watch…")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(BroColor.paper.ignoresSafeArea())

        case .selectServer:
            ServerConnectView()

        case .setup(let server):
            SetupView(server: server)

        case .login(let server, let notice):
            LoginView(server: server, notice: notice)

        case .offlineRetry(let server, let message):
            OfflineRetryView(server: server, message: message)

        case .authenticated(let user, let server):
            AppShell(user: user, server: server)
        }
    }
}
