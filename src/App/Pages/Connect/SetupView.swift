import SwiftUI

struct SetupView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(\.broTheme) private var theme

    let server: ServerProfile

    @State private var username: String = ""
    @State private var password: String = ""
    @State private var confirmPassword: String = ""
    @State private var localValidationError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: BroLayoutMetrics.sectionSpacing) {
                    serverHero
                    setupCard
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, BroLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(BroColor.paper.ignoresSafeArea())
            .navigationTitle("Initial Setup")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var serverHero: some View {
        BroHeroBanner(
            systemImage: "person.badge.shield.checkmark.fill",
            title: server.name,
            subtitle: server.baseURL,
            subtitleLineLimit: 1
        )
        .accessibilityIdentifier("setup.hero")
    }

    private var setupCard: some View {
        BroCardContainer(
            title: "Create Admin Account",
            footer: "Username: 2–64 characters (letters, numbers, ., _, -). Password: at least 8 characters."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Admin Username")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("admin", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: username) { _, _ in
                            localValidationError = nil
                            session.clearError()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .broInsetSubCard()
                        .accessibilityIdentifier("setup.usernameField")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Password")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    SecureField("At least 8 characters", text: $password)
                        .textContentType(.newPassword)
                        .onChange(of: password) { _, _ in
                            localValidationError = nil
                            session.clearError()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .broInsetSubCard()
                        .accessibilityIdentifier("setup.passwordField")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Confirm Password")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    SecureField("Re-enter password", text: $confirmPassword)
                        .textContentType(.newPassword)
                        .submitLabel(.go)
                        .onSubmit(submit)
                        .onChange(of: confirmPassword) { _, _ in
                            localValidationError = nil
                            session.clearError()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .broInsetSubCard()
                        .accessibilityIdentifier("setup.confirmPasswordField")
                }

                if let error = localValidationError ?? session.inlineError {
                    BroInlineStatusBanner(message: error, style: .error)
                        .accessibilityIdentifier("setup.errorBanner")
                }

                Button(action: submit) {
                    HStack(spacing: 8) {
                        if session.isWorking {
                            ProgressView()
                                .controlSize(.small)
                                .tint(theme.onAccent)
                        }
                        Text(session.isWorking ? "Creating Account…" : "Create Admin Account")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bro)
                .controlSize(.large)
                .disabled(session.isWorking)
                .accessibilityIdentifier("setup.submitButton")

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
                .accessibilityIdentifier("setup.changeServerButton")
            }
        }
    }

    private func submit() {
        localValidationError = nil
        if let validationError = AuthFormValidator.validateSetup(
            username: username,
            password: password,
            confirmPassword: confirmPassword
        ) {
            localValidationError = validationError
            AppHaptics.error()
            return
        }

        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        AppHaptics.selection()
        Task {
            await session.submitSetup(username: trimmed, password: password)
        }
    }
}
