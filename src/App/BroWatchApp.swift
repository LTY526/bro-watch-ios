import SwiftUI

@main
struct BroWatchApp: App {
    @State private var appearance: AppearanceStore
    @State private var session: AuthSessionStore

    init() {
        let env = ProcessInfo.processInfo.environment
        let appearanceStore = AppearanceStore(environment: env)
        let registry = ServerRegistryStore(environment: env)
        let tokenStore = TokenStoreFactory.makeDefault(environment: env)

        var protocolClasses: [AnyClass]? = nil
        #if DEBUG
        if env["BRO_WATCH_TEST_STORE"] != nil,
           let rawMode = env["BRO_WATCH_APPEARANCE"],
           let overrideMode = AppearanceMode(rawValue: rawMode) {
            appearanceStore.mode = overrideMode
        }
        if let mockScenario = env["BRO_WATCH_UI_MOCK_SCENARIO"], !mockScenario.isEmpty {
            DebugMockURLProtocol.configure(scenario: mockScenario)
            protocolClasses = [DebugMockURLProtocol.self]
        }
        #endif

        let apiClient = BroWatchAPIClient(protocolClasses: protocolClasses)
        let authSession = AuthSessionStore(
            apiClient: apiClient,
            registry: registry,
            tokenStore: tokenStore
        )

        _appearance = State(initialValue: appearanceStore)
        _session = State(initialValue: authSession)
    }

    var body: some Scene {
        WindowGroup {
            RootRouterView()
                .environment(appearance)
                .environment(session)
                .preferredColorScheme(appearance.mode.colorScheme)
                .registryTheme(.watch)
                .tint(Color.watchAccent)
                .task {
                    await session.bootstrap()
                }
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
                    .tint(Color.watchAccent)
                Text("Connecting to bro-watch…")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.watchPaper.ignoresSafeArea())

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
