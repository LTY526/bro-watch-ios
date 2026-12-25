import SwiftUI

struct SetupView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(\.registryTheme) private var theme

    let server: ServerProfile

    @State private var username: String = ""
    @State private var password: String = ""
    @State private var confirmPassword: String = ""
    @State private var localValidationError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    serverHero
                    setupCard
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Initial Setup")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var serverHero: some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        return HStack(spacing: 14) {
            Image(systemName: "person.badge.shield.checkmark.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.watchHeroHighlight)
                .frame(width: 48, height: 48)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(server.name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(server.baseURL)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.watchHeroHighlight.opacity(0.92))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.watchHeroSurface, in: shape)
        .overlay {
            shape.stroke(Color.watchHeroHighlight.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("setup.hero")
    }

    private var setupCard: some View {
        EditorialCardContainer(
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
                        .editorialInsetSubCard()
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
                        .editorialInsetSubCard()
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
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("setup.confirmPasswordField")
                }

                if let error = localValidationError ?? session.inlineError {
                    InlineStatusBanner(message: error, style: .error)
                        .accessibilityIdentifier("setup.errorBanner")
                }

                Button(action: submit) {
                    HStack(spacing: 8) {
                        if session.isWorking {
                            ProgressView()
                                .tint(theme.onAccent)
                        }
                        Text(session.isWorking ? "Creating Account…" : "Create Admin Account")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.registry)
                .disabled(session.isWorking)
                .accessibilityIdentifier("setup.submitButton")

                Button {
                    AppHaptics.selection()
                    session.changeServer()
                } label: {
                    Text("Change Server")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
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
