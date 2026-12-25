import SwiftUI

struct LoginView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(\.registryTheme) private var theme

    let server: ServerProfile
    let notice: String?

    @State private var username: String = ""
    @State private var password: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    serverHero
                    loginCard
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Sign In")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var serverHero: some View {
        EditorialHeroBanner(
            systemImage: "lock.shield.fill",
            title: server.name,
            subtitle: server.baseURL,
            subtitleLineLimit: 1
        )
        .accessibilityIdentifier("login.hero")
    }

    private var loginCard: some View {
        EditorialCardContainer(
            title: "Account Credentials",
            footer: "Your mobile session token is stored securely in iOS Keychain on this device only."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let notice, !notice.isEmpty {
                    InlineStatusBanner(message: notice, style: .info)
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
                        .editorialInsetSubCard()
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
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("login.passwordField")
                }

                if let error = session.inlineError {
                    if session.retryAfterSeconds != nil || session.isRateLimited {
                        InlineStatusBanner(
                            title: "Too many sign-in attempts",
                            message: error,
                            style: .warning
                        )
                        .accessibilityIdentifier("login.rateLimitBanner")
                    } else {
                        InlineStatusBanner(message: error, style: .error)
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
                .buttonStyle(.registry)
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
                .buttonStyle(.registryOutline)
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
