import SwiftUI

struct SubtitlesSettingsView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let store: AdminSettingsStore

    @State private var apiKeyInput: String = ""
    @State private var clearApiKey: Bool = false
    @State private var usernameInput: String = ""
    @State private var passwordInput: String = ""
    @State private var clearPassword: Bool = false
    @State private var preferredLanguages: [String] = SettingsPayloadBuilder.defaultSubtitlePreferredLanguages
    @State private var customLanguageInput: String = ""
    @State private var languageInputError: String?

    @State private var showingClearApiKeyConfirm: Bool = false
    @State private var showingClearPasswordConfirm: Bool = false
    @State private var hasHydrated: Bool = false
    @State private var isSaving: Bool = false
    @State private var isTesting: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var testResult: OpenSubtitlesTestResult?

    private var hasConfiguredApiKey: Bool {
        store.settings?.hasOpensubtitlesApiKey ?? false
    }

    private var hasConfiguredPassword: Bool {
        store.settings?.hasOpensubtitlesPassword ?? false
    }

    private var canTestConnection: Bool {
        let trimmedKey = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmedKey.isEmpty || (hasConfiguredApiKey && !clearApiKey)
    }

    private var availableLanguageChoices: [String] {
        SubtitlePickerUtils.resolveAvailableLanguageChoices(
            preferredLanguages: preferredLanguages,
            selectedLanguages: preferredLanguages
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: BroLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        BroInlineStatusBanner(
                            message: errorMessage,
                            style: .error,
                            onDismiss: { self.errorMessage = nil }
                        )
                        .accessibilityIdentifier("admin.settings.subtitles.errorBanner")
                    }
                    if let successMessage {
                        BroInlineStatusBanner(
                            message: successMessage,
                            style: .success,
                            onDismiss: { self.successMessage = nil }
                        )
                        .accessibilityIdentifier("admin.settings.subtitles.successBanner")
                    }

                    credentialsCard
                    preferredLanguagesCard

                    if let testResult {
                        testResultCard(testResult)
                    }
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, BroLayoutMetrics.sectionSpacing)
                .id("subtitles.top")
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: errorMessage) { _, next in
                if next != nil {
                    withAnimation { proxy.scrollTo("subtitles.top", anchor: .top) }
                }
            }
            .onChange(of: successMessage) { _, next in
                if next != nil {
                    withAnimation { proxy.scrollTo("subtitles.top", anchor: .top) }
                }
            }
        }
        .background(BroColor.paper.ignoresSafeArea())
        .navigationTitle("Subtitles (OpenSubtitles)")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            BroStickyFooterBar {
                Button {
                    Task { await save() }
                } label: {
                    HStack(spacing: 8) {
                        if isSaving {
                            ProgressView()
                                .controlSize(.small)
                            Text("Saving…")
                        } else {
                            Label("Save Subtitle Settings", systemImage: "checkmark.circle.fill")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bro)
                .controlSize(.large)
                .disabled(isSaving || isTesting)
                .accessibilityIdentifier("admin.settings.subtitles.saveButton")
            }
        }
        .onAppear {
            hydrateIfNeeded()
        }
        .alert("Clear OpenSubtitles API Key?", isPresented: $showingClearApiKeyConfirm) {
            Button("Clear on Save", role: .destructive) {
                apiKeyInput = ""
                clearApiKey = true
                testResult = nil
            }
            Button("Cancel", role: .cancel) {
                clearApiKey = false
            }
        } message: {
            Text("Saving will remove the stored OpenSubtitles API key and disable subtitle search until you enter a new one.")
        }
        .alert("Clear OpenSubtitles Password?", isPresented: $showingClearPasswordConfirm) {
            Button("Clear on Save", role: .destructive) {
                passwordInput = ""
                clearPassword = true
                testResult = nil
            }
            Button("Cancel", role: .cancel) {
                clearPassword = false
            }
        } message: {
            Text("Saving will remove the stored OpenSubtitles account password and fall back to anonymous daily quota.")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.settings.subtitles.root")
    }

    // MARK: - Cards

    private var credentialsCard: some View {
        BroCardContainer(
            title: "OpenSubtitles API",
            trailing: hasConfiguredApiKey ? "Configured" : "Not Set",
            footer: "Saved subtitles strictly use <videoStem>.<lang>.<ext> naming. Existing collisions automatically suffix as <videoStem>.2.<lang>.<ext> for Jellyfin compatibility."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if hasConfiguredApiKey {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(BroColor.accent)
                        Text("API key saved on server")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        BroStatusPill("WRITE-ONLY", tint: BroColor.accent)
                    }
                    .padding(10)
                    .broInsetSubCard()
                    .accessibilityIdentifier("admin.settings.subtitles.apiKeySavedBadge")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("API Key")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    SecureField(
                        hasConfiguredApiKey
                            ? "Replace API key (leave blank to keep)"
                            : "Enter OpenSubtitles REST v1 API key",
                        text: $apiKeyInput
                    )
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(clearApiKey)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .broInsetSubCard()
                    .accessibilityIdentifier("admin.settings.subtitles.apiKeyField")
                    .onChange(of: apiKeyInput) { _, newValue in
                        if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            clearApiKey = false
                        }
                        testResult = nil
                        errorMessage = nil
                    }
                }

                if hasConfiguredApiKey {
                    Toggle(isOn: Binding(
                        get: { clearApiKey },
                        set: { nextValue in
                            if nextValue {
                                showingClearApiKeyConfirm = true
                            } else {
                                clearApiKey = false
                                testResult = nil
                            }
                        }
                    )) {
                        Text("Clear stored API key on save")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(clearApiKey ? BroColor.statusNegative : .secondary)
                    }
                    .tint(BroColor.statusNegative)
                    .accessibilityIdentifier("admin.settings.subtitles.clearApiKeyToggle")
                }

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Text("Account Login (Optional)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                    Text("Sign in with an OpenSubtitles account to unlock higher daily download quotas (free ~10–20/day or VIP 1,000/day).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Username")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("Optional OpenSubtitles username", text: $usernameInput)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .broInsetSubCard()
                        .accessibilityIdentifier("admin.settings.subtitles.usernameField")
                        .onChange(of: usernameInput) { _, _ in
                            testResult = nil
                            errorMessage = nil
                        }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Password")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if hasConfiguredPassword {
                            BroStatusPill("SAVED", tint: BroColor.accent)
                        }
                    }
                    SecureField(
                        hasConfiguredPassword
                            ? "Replace password (leave blank to keep)"
                            : "Optional OpenSubtitles password",
                        text: $passwordInput
                    )
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(clearPassword)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .broInsetSubCard()
                    .accessibilityIdentifier("admin.settings.subtitles.passwordField")
                    .onChange(of: passwordInput) { _, newValue in
                        if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            clearPassword = false
                        }
                        testResult = nil
                        errorMessage = nil
                    }
                }

                if hasConfiguredPassword {
                    Toggle(isOn: Binding(
                        get: { clearPassword },
                        set: { nextValue in
                            if nextValue {
                                showingClearPasswordConfirm = true
                            } else {
                                clearPassword = false
                                testResult = nil
                            }
                        }
                    )) {
                        Text("Clear stored password on save")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(clearPassword ? BroColor.statusNegative : .secondary)
                    }
                    .tint(BroColor.statusNegative)
                    .accessibilityIdentifier("admin.settings.subtitles.clearPasswordToggle")
                }

                Button {
                    Task { await runConnectionTest() }
                } label: {
                    HStack(spacing: 8) {
                        if isTesting {
                            ProgressView()
                                .controlSize(.small)
                            Text("Testing…")
                        } else {
                            Label("Test Connection", systemImage: "checkmark.shield")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broOutline)
                .disabled(isTesting || isSaving || !canTestConnection)
                .accessibilityIdentifier("admin.settings.subtitles.testButton")
            }
        }
    }

    private var preferredLanguagesCard: some View {
        BroCardContainer(
            title: "Preferred Languages",
            trailing: "\(preferredLanguages.count) selected",
            footer: "Default languages pre-selected in Source Picker and Find Subtitles (up to \(SettingsPayloadBuilder.maxSubtitlePreferredLanguages) ISO codes, e.g. en, zh-cn, zh-tw)."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                FlowChipsLayout(spacing: 8) {
                    ForEach(availableLanguageChoices, id: \.self) { code in
                        let isSelected = preferredLanguages.contains(code)
                        BroFilterChip(
                            title: "\(SubtitlePickerUtils.formatLanguageCode(code)) · \(SubtitlePickerUtils.languageName(code))",
                            isSelected: isSelected
                        ) {
                            AppHaptics.selection()
                            togglePreferredLanguage(code)
                        }
                        .accessibilityIdentifier("admin.settings.subtitles.lang.\(code)")
                    }
                }

                HStack(spacing: 8) {
                    TextField("Add ISO codes (e.g. it, pt, ar)", text: $customLanguageInput)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { addCustomLanguages() }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .broInsetSubCard()
                        .accessibilityIdentifier("admin.settings.subtitles.customLangField")

                    Button("Add") {
                        AppHaptics.selection()
                        addCustomLanguages()
                    }
                    .buttonStyle(.broOutline)
                    .controlSize(.regular)
                    .disabled(customLanguageInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("admin.settings.subtitles.addLangButton")
                }

                if let languageInputError {
                    Text(languageInputError)
                        .font(.caption)
                        .foregroundStyle(BroColor.statusNegative)
                }
            }
        }
    }

    private func testResultCard(_ result: OpenSubtitlesTestResult) -> some View {
        BroCardContainer(title: result.ok ? "OpenSubtitles Verified" : "Connection Test Failed") {
            VStack(alignment: .leading, spacing: 6) {
                if result.ok {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(BroColor.statusPositive)
                        Text(result.authenticated == true ? "Authenticated Account" : "API Key Valid (Anonymous)")
                            .font(.subheadline.weight(.semibold))
                        if let level = result.userLevel, !level.isEmpty {
                            BroStatusPill(level.uppercased(), tint: BroColor.accent)
                        }
                    }

                    if let remaining = result.remaining {
                        let allowedPart = result.allowedDownloads.map { " / \($0)" } ?? ""
                        Text("Daily Quota: \(remaining)\(allowedPart) downloads remaining")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "xmark.octagon.fill")
                            .foregroundStyle(BroColor.statusNegative)
                        Text(result.error ?? "Unable to verify OpenSubtitles credentials.")
                            .font(.caption)
                            .foregroundStyle(BroColor.statusNegative)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .broInsetSubCard(highlighted: result.ok)
        }
        .accessibilityIdentifier("admin.settings.subtitles.testResult")
    }

    // MARK: - Actions

    private func hydrateIfNeeded() {
        guard !hasHydrated, let settings = store.settings else { return }
        hasHydrated = true
        apiKeyInput = ""
        clearApiKey = false
        usernameInput = settings.opensubtitlesUsername ?? ""
        passwordInput = ""
        clearPassword = false
        preferredLanguages = SubtitlePickerUtils.resolveInitialSubtitleLanguages(settings.subtitlePreferredLanguages)
    }

    private func togglePreferredLanguage(_ code: String) {
        languageInputError = nil
        if preferredLanguages.contains(code) {
            preferredLanguages.removeAll { $0 == code }
        } else {
            if preferredLanguages.count >= SettingsPayloadBuilder.maxSubtitlePreferredLanguages {
                languageInputError = "At most \(SettingsPayloadBuilder.maxSubtitlePreferredLanguages) preferred languages are allowed."
                return
            }
            preferredLanguages = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(preferredLanguages + [code])
        }
    }

    private func addCustomLanguages() {
        languageInputError = nil
        let parsed = SettingsPayloadBuilder.parseSubtitleLanguagesInput(customLanguageInput)
        if !parsed.invalid.isEmpty {
            languageInputError = "Invalid language code(s): \(parsed.invalid.joined(separator: ", "))."
            return
        }
        guard !parsed.valid.isEmpty else { return }
        let merged = SettingsPayloadBuilder.normalizeSubtitlePreferredLanguages(preferredLanguages + parsed.valid)
        if merged.count > SettingsPayloadBuilder.maxSubtitlePreferredLanguages {
            languageInputError = "At most \(SettingsPayloadBuilder.maxSubtitlePreferredLanguages) preferred languages are allowed."
            return
        }
        preferredLanguages = merged
        customLanguageInput = ""
    }

    private func runConnectionTest() async {
        errorMessage = nil
        successMessage = nil
        guard let token = session.activeToken else { return }

        let draft = OpenSubtitlesDraft(
            apiKeyInput: apiKeyInput,
            clearApiKey: clearApiKey,
            username: usernameInput,
            passwordInput: passwordInput,
            clearPassword: clearPassword,
            preferredLanguages: preferredLanguages
        )
        if let validationError = SettingsPayloadBuilder.validateOpenSubtitlesDraft(draft) {
            errorMessage = validationError
            return
        }

        isTesting = true
        defer { isTesting = false }

        do {
            let payload = SettingsPayloadBuilder.buildTestOpenSubtitlesPayload(
                TestOpenSubtitlesDraft(
                    apiKeyInput: apiKeyInput,
                    clearApiKey: clearApiKey,
                    username: usernameInput,
                    passwordInput: passwordInput,
                    clearPassword: clearPassword
                )
            )
            testResult = try await session.apiClient.testOpenSubtitles(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: payload
            )
            if testResult?.ok == true {
                AppHaptics.success()
            } else {
                AppHaptics.warning()
            }
        } catch {
            AppHaptics.error()
            errorMessage = error.localizedDescription
        }
    }

    private func save() async {
        errorMessage = nil
        successMessage = nil
        guard let token = session.activeToken else { return }

        let draft = OpenSubtitlesDraft(
            apiKeyInput: apiKeyInput,
            clearApiKey: clearApiKey,
            username: usernameInput,
            passwordInput: passwordInput,
            clearPassword: clearPassword,
            preferredLanguages: preferredLanguages
        )
        if let validationError = SettingsPayloadBuilder.validateOpenSubtitlesDraft(draft) {
            errorMessage = validationError
            return
        }

        isSaving = true
        defer { isSaving = false }

        let payload = SettingsPayloadBuilder.buildOpenSubtitlesUpdatePayload(draft)
        do {
            let updated = try await store.save(
                apiClient: session.apiClient,
                server: server,
                token: token,
                payload: payload
            )
            apiKeyInput = ""
            clearApiKey = false
            usernameInput = updated.opensubtitlesUsername ?? ""
            passwordInput = ""
            clearPassword = false
            preferredLanguages = SubtitlePickerUtils.resolveInitialSubtitleLanguages(updated.subtitlePreferredLanguages)
            successMessage = "OpenSubtitles settings saved."
            AppHaptics.success()
        } catch {
            AppHaptics.error()
            errorMessage = error.localizedDescription
        }
    }
}
