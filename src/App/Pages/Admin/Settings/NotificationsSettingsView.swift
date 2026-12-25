import SwiftUI

struct NotificationsSettingsView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let store: AdminSettingsStore

    @State private var emailEnabled: Bool = false
    @State private var emailProvider: EmailProviderId = .resend
    @State private var emailFromAddress: String = ""
    @State private var emailFromName: String = "bro-watch"

    // Write-only Resend secret
    @State private var resendApiKeyInput: String = ""
    @State private var clearResendApiKey: Bool = false
    @State private var showingClearResendConfirm: Bool = false

    // Editable public SMTP fields + write-only SMTP password
    @State private var smtpHost: String = ""
    @State private var smtpPortInput: String = "587"
    @State private var smtpSecure: Bool = false
    @State private var smtpUser: String = ""
    @State private var smtpPassInput: String = ""
    @State private var clearSmtpPassword: Bool = false
    @State private var showingClearSmtpConfirm: Bool = false

    @State private var adminEmailRecipients: [String] = []
    @State private var newRecipientInput: String = ""
    @State private var recipientInputError: String?

    @State private var adminDigest: DigestScheduleConfig = SettingsPayloadBuilder.defaultAdminDigest
    @State private var userDigest: DigestScheduleConfig = SettingsPayloadBuilder.defaultUserDigest
    @State private var suppressEmailIfReadInApp: Bool = true
    @State private var notifyAdminOnDownloadFailed: Bool = false

    @State private var testEmailRecipient: String = ""
    @State private var isTestingEmail: Bool = false
    @State private var emailTestResult: EmailTestResult?

    @State private var hasHydrated: Bool = false
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?

    private var hasResendKey: Bool { store.settings?.hasResendApiKey ?? false }
    private var hasSmtpPassword: Bool { store.settings?.hasSmtpPassword ?? false }
    private var serverTimezone: String { store.settings?.serverTimezone ?? "UTC" }

    var body: some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                if let errorMessage {
                    statusBanner(message: errorMessage, isError: true)
                }
                if let successMessage {
                    statusBanner(message: successMessage, isError: false)
                }

                senderCard
                providerCredentialsCard
                adminRecipientsCard
                digestEditorCard(title: "Admin Digest Schedule", config: $adminDigest, idPrefix: "adminDigest")
                digestEditorCard(title: "User Digest Schedule", config: $userDigest, idPrefix: "userDigest")
                deliveryPoliciesCard
                testEmailCard

                Button {
                    Task { await save() }
                } label: {
                    Text(isSaving ? "Saving…" : "Save Notifications & Email")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .disabled(isSaving)
                .accessibilityIdentifier("admin.settings.notifications.saveButton")
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Notifications & Email")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            hydrateIfNeeded()
        }
        .alert("Clear Stored Resend API Key?", isPresented: $showingClearResendConfirm) {
            Button("Clear on Save", role: .destructive) {
                resendApiKeyInput = ""
                clearResendApiKey = true
            }
            Button("Cancel", role: .cancel) {
                clearResendApiKey = false
            }
        } message: {
            Text("Saving will remove the stored Resend API key.")
        }
        .alert("Clear Stored SMTP Password?", isPresented: $showingClearSmtpConfirm) {
            Button("Clear on Save", role: .destructive) {
                smtpPassInput = ""
                clearSmtpPassword = true
            }
            Button("Cancel", role: .cancel) {
                clearSmtpPassword = false
            }
        } message: {
            Text("Saving will remove the stored SMTP password.")
        }
    }

    private var senderCard: some View {
        EditorialCardContainer(title: "Outbound Email") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Enable Outbound Email", isOn: $emailEnabled)
                    .tint(Color.watchAccent)
                    .accessibilityIdentifier("admin.settings.notifications.enabledToggle")

                Picker("Provider", selection: $emailProvider) {
                    ForEach(EmailProviderId.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("admin.settings.notifications.providerPicker")

                TextField("From Address (e.g. noreply@yourdomain.com)", text: $emailFromAddress)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                    .padding(12)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.notifications.fromAddressField")

                TextField("From Name (default: bro-watch)", text: $emailFromName)
                    .padding(12)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.notifications.fromNameField")
            }
        }
    }

    private var providerCredentialsCard: some View {
        EditorialCardContainer(
            title: emailProvider == .resend ? "Resend Credentials" : "SMTP Configuration",
            trailing: emailProvider == .resend
                ? (hasResendKey ? "Key Stored" : "No Key")
                : (hasSmtpPassword ? "Password Stored" : "No Password"),
            footer: emailProvider == .resend
                ? "Resend API keys are write-only and never returned by the server."
                : "SMTP host, port, TLS, and username are editable. SMTP password is write-only and preserved when left blank."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if emailProvider == .resend {
                    SecureField(
                        hasResendKey
                            ? "Replace Resend API key (leave blank to keep)"
                            : "re_...",
                        text: $resendApiKeyInput
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(clearResendApiKey)
                    .padding(12)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.notifications.resendKeyField")

                    if hasResendKey {
                        Toggle(isOn: Binding(
                            get: { clearResendApiKey },
                            set: { next in
                                if next { showingClearResendConfirm = true } else { clearResendApiKey = false }
                            }
                        )) {
                            Text("Clear stored Resend API key on save")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(clearResendApiKey ? .red : .secondary)
                        }
                        .tint(.red)
                        .accessibilityIdentifier("admin.settings.notifications.clearResendToggle")
                    }
                } else {
                    TextField("SMTP Host (e.g. smtp.example.com)", text: $smtpHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.smtpHostField")

                    HStack(spacing: 10) {
                        TextField("Port (1–65535)", text: $smtpPortInput)
                            .keyboardType(.numberPad)
                            .padding(12)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.settings.notifications.smtpPortField")

                        Toggle("Implicit TLS", isOn: $smtpSecure)
                            .tint(Color.watchAccent)
                            .padding(.horizontal, 8)
                    }

                    TextField("SMTP Username (optional)", text: $smtpUser)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.smtpUserField")

                    SecureField(
                        hasSmtpPassword
                            ? "Replace SMTP password (leave blank to keep)"
                            : "SMTP Password (optional)",
                        text: $smtpPassInput
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(clearSmtpPassword)
                    .padding(12)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.notifications.smtpPassField")

                    if hasSmtpPassword {
                        Toggle(isOn: Binding(
                            get: { clearSmtpPassword },
                            set: { next in
                                if next { showingClearSmtpConfirm = true } else { clearSmtpPassword = false }
                            }
                        )) {
                            Text("Clear stored SMTP password on save")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(clearSmtpPassword ? .red : .secondary)
                        }
                        .tint(.red)
                        .accessibilityIdentifier("admin.settings.notifications.clearSmtpToggle")
                    }
                }
            }
        }
    }

    private var adminRecipientsCard: some View {
        EditorialCardContainer(
            title: "Static Admin Recipients",
            trailing: "\(adminEmailRecipients.count) / \(SettingsPayloadBuilder.maxAdminEmailRecipients)",
            footer: "Additional email addresses notified for admin digests alongside admins with personal alerts enabled."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if let recipientInputError {
                    Text(recipientInputError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HStack(spacing: 8) {
                    TextField("ops@example.com", text: $newRecipientInput)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .padding(10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.recipientField")

                    Button("Add") {
                        addRecipients()
                    }
                    .buttonStyle(.registryOutline)
                    .disabled(newRecipientInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("admin.settings.notifications.addRecipientButton")
                }

                if !adminEmailRecipients.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(adminEmailRecipients, id: \.self) { email in
                            HStack {
                                Text(email)
                                    .font(.caption.weight(.medium))
                                Spacer()
                                Button(role: .destructive) {
                                    adminEmailRecipients.removeAll { $0 == email }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .editorialInsetSubCard()
                        }
                    }
                }
            }
        }
    }

    private func digestEditorCard(
        title: String,
        config: Binding<DigestScheduleConfig>,
        idPrefix: String
    ) -> some View {
        EditorialCardContainer(title: title, trailing: config.wrappedValue.mode.displayName) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Mode", selection: config.mode) {
                    ForEach(DigestMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("admin.settings.notifications.\(idPrefix).mode")

                switch config.wrappedValue.mode {
                case .debounce:
                    Stepper(
                        "Quiet window: \(config.wrappedValue.debounceMinutes) min",
                        value: config.debounceMinutes,
                        in: 0...1440
                    )
                    .padding(10)
                    .editorialInsetSubCard()

                    Stepper(
                        "Max wait cap: \(config.wrappedValue.maxWaitMinutes) min",
                        value: config.maxWaitMinutes,
                        in: 0...1440
                    )
                    .padding(10)
                    .editorialInsetSubCard()

                case .interval:
                    Stepper(
                        "Every \(config.wrappedValue.intervalHours) \(config.wrappedValue.intervalHours == 1 ? "hour" : "hours")",
                        value: config.intervalHours,
                        in: 1...24
                    )
                    .padding(10)
                    .editorialInsetSubCard()

                case .daily:
                    HStack {
                        Text("Daily Send Time (HH:MM)")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Text(serverTimezone)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.watchAccent)
                    }
                    TextField("09:00", text: config.dailyTime)
                        .keyboardType(.numbersAndPunctuation)
                        .monospaced()
                        .padding(10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.\(idPrefix).dailyTime")
                }
            }
        }
    }

    private var deliveryPoliciesCard: some View {
        EditorialCardContainer(title: "Delivery Policies") {
            VStack(spacing: 10) {
                Toggle("Suppress email if read in-app", isOn: $suppressEmailIfReadInApp)
                    .tint(Color.watchAccent)
                    .padding(10)
                    .editorialInsetSubCard()

                Toggle("Notify admin on download failure", isOn: $notifyAdminOnDownloadFailed)
                    .tint(Color.watchAccent)
                    .padding(10)
                    .editorialInsetSubCard()
            }
        }
    }

    private var testEmailCard: some View {
        EditorialCardContainer(
            title: "Send Test Email",
            footer: "Uses your current unsaved provider, sender, and credential fields without saving them first."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Recipient email (e.g. you@example.com)", text: $testEmailRecipient)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                    .padding(12)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.notifications.testRecipientField")

                Button {
                    Task { await sendTestEmail() }
                } label: {
                    Text(isTestingEmail ? "Sending Test Email…" : "Send Test Email")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .disabled(isTestingEmail || isSaving)
                .accessibilityIdentifier("admin.settings.notifications.testEmailButton")

                if let result = emailTestResult {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: result.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(result.ok ? .green : .red)
                        Text(
                            result.ok
                                ? "Test email sent via \(result.provider?.displayName ?? emailProvider.displayName)."
                                : (result.error ?? "Failed to send test email.")
                        )
                        .font(.caption)
                        .foregroundStyle(result.ok ? Color.primary : Color.red)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .editorialInsetSubCard(highlighted: result.ok)
                    .accessibilityIdentifier("admin.settings.notifications.testEmailResult")
                }
            }
        }
    }

    private func statusBanner(message: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .red : Color.watchAccent)
            Text(message)
                .font(.caption.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .editorialInsetSubCard(highlighted: !isError)
    }

    private func hydrateIfNeeded() {
        guard !hasHydrated, let settings = store.settings else { return }
        hasHydrated = true
        emailEnabled = settings.emailEnabled
        emailProvider = settings.emailProvider
        emailFromAddress = settings.emailFromAddress ?? ""
        emailFromName = settings.emailFromName
        resendApiKeyInput = ""
        clearResendApiKey = false
        smtpHost = settings.smtpHost ?? ""
        smtpPortInput = String(settings.smtpPort)
        smtpSecure = settings.smtpSecure
        smtpUser = settings.smtpUser ?? ""
        smtpPassInput = ""
        clearSmtpPassword = false
        adminEmailRecipients = settings.adminEmailRecipients
        adminDigest = settings.adminDigest
        userDigest = settings.userDigest
        suppressEmailIfReadInApp = settings.suppressEmailIfReadInApp
        notifyAdminOnDownloadFailed = settings.notifyAdminOnDownloadFailed
    }

    private func addRecipients() {
        recipientInputError = nil
        let parsed = SettingsPayloadBuilder.parseAdminEmailRecipientsInput(newRecipientInput)
        if !parsed.invalid.isEmpty {
            recipientInputError = "Invalid email(s): \(parsed.invalid.joined(separator: ", "))"
        }
        let merged = SettingsPayloadBuilder.normalizeAdminEmailRecipients(adminEmailRecipients + parsed.valid)
        if merged.count > SettingsPayloadBuilder.maxAdminEmailRecipients {
            recipientInputError = "At most \(SettingsPayloadBuilder.maxAdminEmailRecipients) recipients are allowed."
            return
        }
        adminEmailRecipients = merged
        if parsed.invalid.isEmpty {
            newRecipientInput = ""
        }
    }

    private func parsedSmtpPort() -> Int {
        Int(smtpPortInput.trimmingCharacters(in: .whitespacesAndNewlines)) ?? -1
    }

    private func currentNotificationsDraft() -> NotificationsSettingsDraft {
        NotificationsSettingsDraft(
            emailEnabled: emailEnabled,
            emailProvider: emailProvider,
            emailFromAddress: emailFromAddress,
            emailFromName: emailFromName,
            resendApiKeyInput: resendApiKeyInput,
            clearResendApiKey: clearResendApiKey,
            smtpHost: smtpHost,
            smtpPort: parsedSmtpPort(),
            smtpSecure: smtpSecure,
            smtpUser: smtpUser,
            smtpPassInput: smtpPassInput,
            clearSmtpPassword: clearSmtpPassword,
            adminEmailRecipients: adminEmailRecipients,
            adminDigest: adminDigest,
            userDigest: userDigest,
            suppressEmailIfReadInApp: suppressEmailIfReadInApp,
            notifyAdminOnDownloadFailed: notifyAdminOnDownloadFailed
        )
    }

    private func sendTestEmail() async {
        errorMessage = nil
        emailTestResult = nil
        let draft = TestEmailDraft(
            to: testEmailRecipient,
            emailProvider: emailProvider,
            emailFromAddress: emailFromAddress,
            emailFromName: emailFromName,
            resendApiKeyInput: resendApiKeyInput,
            clearResendApiKey: clearResendApiKey,
            smtpHost: smtpHost,
            smtpPort: parsedSmtpPort(),
            smtpSecure: smtpSecure,
            smtpUser: smtpUser,
            smtpPassInput: smtpPassInput,
            clearSmtpPassword: clearSmtpPassword
        )
        if let validationError = SettingsPayloadBuilder.validateTestEmailDraft(draft) {
            errorMessage = validationError
            return
        }
        guard let token = session.activeToken else { return }

        isTestingEmail = true
        defer { isTestingEmail = false }

        do {
            emailTestResult = try await session.apiClient.testEmail(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: SettingsPayloadBuilder.buildTestEmailPayload(draft)
            )
            if emailTestResult?.ok == true { AppHaptics.success() } else { AppHaptics.warning() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() async {
        errorMessage = nil
        successMessage = nil
        let draft = currentNotificationsDraft()
        if let validationError = SettingsPayloadBuilder.validateNotificationsSettingsDraft(draft) {
            errorMessage = validationError
            return
        }
        guard let token = session.activeToken else { return }

        isSaving = true
        defer { isSaving = false }

        let payload = SettingsPayloadBuilder.buildNotificationsSettingsUpdatePayload(draft)
        do {
            let updated = try await store.save(
                apiClient: session.apiClient,
                server: server,
                token: token,
                payload: payload
            )
            resendApiKeyInput = ""
            clearResendApiKey = false
            smtpPassInput = ""
            clearSmtpPassword = false
            emailEnabled = updated.emailEnabled
            emailProvider = updated.emailProvider
            emailFromAddress = updated.emailFromAddress ?? ""
            emailFromName = updated.emailFromName
            smtpHost = updated.smtpHost ?? ""
            smtpPortInput = String(updated.smtpPort)
            smtpSecure = updated.smtpSecure
            smtpUser = updated.smtpUser ?? ""
            adminEmailRecipients = updated.adminEmailRecipients
            adminDigest = updated.adminDigest
            userDigest = updated.userDigest
            suppressEmailIfReadInApp = updated.suppressEmailIfReadInApp
            notifyAdminOnDownloadFailed = updated.notifyAdminOnDownloadFailed
            successMessage = "Notifications and email settings saved."
            AppHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
