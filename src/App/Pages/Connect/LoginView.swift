import SwiftUI

struct LoginView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(\.broTheme) private var theme

    let server: ServerProfile
    let notice: String?

    @State private var username: String = ""
    @State private var password: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: BroLayoutMetrics.sectionSpacing) {
                    serverHero
                    loginCard
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, BroLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(BroColor.paper.ignoresSafeArea())
            .navigationTitle("Sign In")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var serverHero: some View {
        BroHeroBanner(
            systemImage: "lock.shield.fill",
            title: server.name,
            subtitle: server.baseURL,
            subtitleLineLimit: 1
        )
        .accessibilityIdentifier("login.hero")
    }

    private var loginCard: some View {
        BroCardContainer(
            title: "Account Credentials",
            footer: "Your mobile session token is stored securely in iOS Keychain on this device only."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let notice, !notice.isEmpty {
                    BroInlineStatusBanner(message: notice, style: .info)
                        .accessibilityIdentifier("login.noticeBanner")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Username")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: username) { _, _ in
                            session.clearError()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .broInsetSubCard()
                        .accessibilityIdentifier("login.usernameField")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Password")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .onSubmit(submit)
                        .onChange(of: password) { _, _ in
                            session.clearError()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .broInsetSubCard()
                        .accessibilityIdentifier("login.passwordField")
                }

                if let error = session.inlineError {
                    if session.retryAfterSeconds != nil || session.isRateLimited {
                        BroInlineStatusBanner(
                            title: "Too many sign-in attempts",
                            message: error,
                            style: .warning
                        )
                        .accessibilityIdentifier("login.rateLimitBanner")
                    } else {
                        BroInlineStatusBanner(message: error, style: .error)
                            .accessibilityIdentifier("login.errorBanner")
                    }
                }

                Button(action: submit) {
                    HStack(spacing: 8) {
                        if session.isWorking {
                            ProgressView()
                                .controlSize(.small)
                                .tint(theme.onAccent)
                        }
                        Text(session.isWorking ? "Signing In…" : "Sign In")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bro)
                .controlSize(.large)
                .disabled(session.isWorking)
                .accessibilityIdentifier("login.submitButton")

                Button {
                    AppHaptics.selection()
                    session.changeServer()
                } label: {
                    Text("Switch Server")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broOutline)
                .controlSize(.large)
                .disabled(session.isWorking)
                .accessibilityIdentifier("login.changeServerButton")
            }
        }
    }

    private func submit() {
        AppHaptics.selection()
        Task {
            await session.submitLogin(username: username, password: password)
        }
    }
}
