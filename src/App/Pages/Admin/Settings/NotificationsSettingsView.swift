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
    @State private var showCloudflareGuide: Bool = false

    // Editable public SMTP fields + write-only SMTP password
    @State private var smtpHost: String = ""
    @State private var smtpPortInput: String = "587"
    @State private var smtpSecure: Bool = false
    @State private var smtpUser: String = ""
    @State private var smtpPassInput: String = ""
    @State private var clearSmtpPassword: Bool = false
    @State private var showingClearSmtpConfirm: Bool = false

    // Admin's personal saved email targets
    @State private var personalEmailTargets: [NotificationTargetDTO] = []
    @State private var isLoadingPersonalTargets: Bool = false
    @State private var personalTargetsError: String?
    @State private var updatingTargetIDs: Set<Int> = []

    @State private var adminEmailRecipients: [String] = []
    @State private var newRecipientInput: String = ""
    @State private var recipientInputError: String?

    @State private var adminDigest: DigestScheduleConfig = SettingsPayloadBuilder.defaultAdminDigest
    @State private var userDigest: DigestScheduleConfig = SettingsPayloadBuilder.defaultUserDigest
    @State private var suppressEmailIfReadInApp: Bool = true
    @State private var notifyAdminOnDownloadFailed: Bool = false

    @State private var testEmailRecipient: String = ""
    @State private var isTestingEmail: Bool = false
    @State private var testEmailError: String?
    @State private var emailTestResult: EmailTestResult?

    @State private var hasHydrated: Bool = false
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?

    private var hasResendKey: Bool { store.settings?.hasResendApiKey ?? false }
    private var hasSmtpPassword: Bool { store.settings?.hasSmtpPassword ?? false }
    private var serverTimezone: String { store.settings?.serverTimezone ?? "UTC" }
    private var optedInPersonalTargetsCount: Int {
        personalEmailTargets.filter(\.receiveAdminAlerts).count
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    Color.clear
                        .frame(height: 0)
                        .id("notifications.top")

                    if let errorMessage {
                        InlineStatusBanner(
                            message: errorMessage,
                            style: .error,
                            onDismiss: { self.errorMessage = nil }
                        )
                        .accessibilityIdentifier("admin.settings.notifications.saveErrorBanner")
                    }
                    if let successMessage {
                        InlineStatusBanner(
                            message: successMessage,
                            style: .success,
                            onDismiss: { self.successMessage = nil }
                        )
                    }

                    senderCard
                    providerCredentialsCard
                    personalAdminTargetsCard
                    adminRecipientsCard
                    digestEditorCard(title: "Admin Digest Schedule", config: $adminDigest, idPrefix: "adminDigest")
                    digestEditorCard(title: "User Digest Schedule", config: $userDigest, idPrefix: "userDigest")
                    deliveryPoliciesCard
                    testEmailCard
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await loadPersonalEmailTargets()
            }
            .onChange(of: errorMessage) { _, next in
                if next != nil {
                    withAnimation { proxy.scrollTo("notifications.top", anchor: .top) }
                }
            }
            .onChange(of: successMessage) { _, next in
                if next != nil {
                    withAnimation { proxy.scrollTo("notifications.top", anchor: .top) }
                }
            }
        }
        .keyboardDoneToolbar()
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Notifications & Email")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            EditorialStickyFooterBar {
                Button {
                    Task { await save() }
                } label: {
                    HStack(spacing: 8) {
                        if isSaving {
                            ProgressView()
                                .controlSize(.small)
                            Text("Saving…")
                        } else {
                            Label("Save Notifications & Email", systemImage: "checkmark.circle.fill")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .controlSize(.large)
                .disabled(isSaving)
                .accessibilityIdentifier("admin.settings.notifications.saveButton")
            }
        }
        .onAppear {
            hydrateIfNeeded()
        }
        .task {
            await loadPersonalEmailTargets()
        }
        .alert("Clear Stored Resend API Key?", isPresented: $showingClearResendConfirm) {
            Button("Clear on Save", role: .destructive) {
                resendApiKeyInput = ""
                clearResendApiKey = true
                clearStaleTestState()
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
                clearStaleTestState()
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
                    .font(.subheadline.weight(.medium))
                    .tint(Color.watchAccent)
                    .accessibilityIdentifier("admin.settings.notifications.enabledToggle")

                VStack(alignment: .leading, spacing: 6) {
                    Text("Provider")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Provider", selection: $emailProvider) {
                        ForEach(EmailProviderId.allCases) { provider in
                            Text(provider.displayName).tag(provider)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("admin.settings.notifications.providerPicker")
                    .onChange(of: emailProvider) { _, _ in
                        clearStaleTestState()
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("From Address")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("From Address (e.g. noreply@yourdomain.com)", text: $emailFromAddress)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.fromAddressField")
                        .onChange(of: emailFromAddress) { _, _ in
                            clearStaleTestState()
                        }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("From Name")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("From Name (default: bro-watch)", text: $emailFromName)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.fromNameField")
                        .onChange(of: emailFromName) { _, _ in
                            clearStaleTestState()
                        }
                }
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
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Resend API Key")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        SecureField(
                            hasResendKey
                                ? "Replace Resend API key (leave blank to keep)"
                                : "re_...",
                            text: $resendApiKeyInput
                        )
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(clearResendApiKey)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.resendKeyField")
                        .onChange(of: resendApiKeyInput) { _, newValue in
                            if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                clearResendApiKey = false
                            }
                            clearStaleTestState()
                        }
                    }

                    if hasResendKey {
                        Toggle(isOn: Binding(
                            get: { clearResendApiKey },
                            set: { next in
                                if next {
                                    showingClearResendConfirm = true
                                } else {
                                    clearResendApiKey = false
                                    clearStaleTestState()
                                }
                            }
                        )) {
                            Text("Clear stored Resend API key on save")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(clearResendApiKey ? .red : .secondary)
                        }
                        .tint(.red)
                        .accessibilityIdentifier("admin.settings.notifications.clearResendToggle")
                    }

                    DisclosureGroup(isExpanded: $showCloudflareGuide) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Cloudflare Email Routing only forwards inbound mail. Pair Cloudflare DNS with Resend's HTTPS API to avoid ISP port 25/587 blocks:")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("1. Add your domain (or subdomain like mail.yourdomain.com) in Resend → Domains.")
                            Text("2. Approve Cloudflare DNS records (SPF, DKIM, DMARC) until Verified.")
                            Text("3. Create a Sending API key in Resend → API Keys and paste the re_… token above.")
                            Text("4. Set From Address on that verified domain, send a test email, and save.")
                        }
                        .font(.caption2)
                        .foregroundStyle(.primary)
                        .padding(.top, 6)
                    } label: {
                        Label("Cloudflare + Resend Setup Guide", systemImage: "book.closed")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.watchAccent)
                    }
                    .padding(10)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.notifications.cloudflareGuide")
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("SMTP Host")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("SMTP Host (e.g. smtp.example.com)", text: $smtpHost)
                            .font(.subheadline)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.settings.notifications.smtpHostField")
                            .onChange(of: smtpHost) { _, _ in
                                clearStaleTestState()
                            }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("SMTP Port (1–65535)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("587", text: $smtpPortInput)
                            .font(.subheadline)
                            .keyboardType(.numberPad)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.settings.notifications.smtpPortField")
                            .onChange(of: smtpPortInput) { _, _ in
                                clearStaleTestState()
                            }
                    }

                    Toggle("Implicit TLS", isOn: $smtpSecure)
                        .font(.subheadline.weight(.medium))
                        .tint(Color.watchAccent)
                        .padding(12)
                        .editorialInsetSubCard()
                        .onChange(of: smtpSecure) { _, _ in
                            clearStaleTestState()
                        }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("SMTP Username (Optional)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("SMTP Username (optional)", text: $smtpUser)
                            .font(.subheadline)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.settings.notifications.smtpUserField")
                            .onChange(of: smtpUser) { _, _ in
                                clearStaleTestState()
                            }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("SMTP Password")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        SecureField(
                            hasSmtpPassword
                                ? "Replace SMTP password (leave blank to keep)"
                                : "SMTP Password (optional)",
                            text: $smtpPassInput
                        )
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(clearSmtpPassword)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.smtpPassField")
                        .onChange(of: smtpPassInput) { _, newValue in
                            if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                clearSmtpPassword = false
                            }
                            clearStaleTestState()
                        }
                    }

                    if hasSmtpPassword {
                        Toggle(isOn: Binding(
                            get: { clearSmtpPassword },
                            set: { next in
                                if next {
                                    showingClearSmtpConfirm = true
                                } else {
                                    clearSmtpPassword = false
                                    clearStaleTestState()
                                }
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

    private var personalAdminTargetsCard: some View {
        EditorialCardContainer(
            title: "Your Saved Email Targets",
            trailing: "\(optedInPersonalTargetsCount)/\(personalEmailTargets.count) opted in",
            footer: "Manage saved email addresses under Account. Pull to refresh; toggling Admin alerts saves immediately."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if let personalTargetsError {
                    InlineStatusBanner(message: personalTargetsError, style: .error)
                }

                if personalEmailTargets.isEmpty {
                    Text("No saved email targets yet. Add email addresses in Account to opt them into admin alerts.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .editorialInsetSubCard()
                } else {
                    VStack(spacing: 8) {
                        ForEach(personalEmailTargets) { target in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(target.target)
                                        .font(.caption.weight(.semibold))
                                        .monospaced()
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        if let label = target.label, !label.isEmpty {
                                            Text(label)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        if target.isDefault {
                                            StatusPillBadge("DEFAULT", tint: Color.watchAccent)
                                        }
                                    }
                                }
                                Spacer(minLength: 8)
                                Toggle(
                                    "Admin alerts",
                                    isOn: Binding(
                                        get: { target.receiveAdminAlerts },
                                        set: { next in
                                            Task { await togglePersonalTargetAlert(target, receiveAdminAlerts: next) }
                                        }
                                    )
                                )
                                .labelsHidden()
                                .tint(Color.watchAccent)
                                .disabled(updatingTargetIDs.contains(target.id))
                                .accessibilityLabel("Admin alerts for \(target.target)")
                                .accessibilityIdentifier("admin.settings.notifications.personalTarget.\(target.id)")
                            }
                            .padding(10)
                            .editorialInsetSubCard()
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.settings.notifications.personalTargetsCard")
    }

    private var adminRecipientsCard: some View {
        EditorialCardContainer(
            title: "Static Admin Recipients",
            trailing: "\(adminEmailRecipients.count) / \(SettingsPayloadBuilder.maxAdminEmailRecipients)",
            footer: "Additional email addresses notified for admin digests alongside admins with personal alerts enabled."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if let recipientInputError {
                    InlineStatusBanner(message: recipientInputError, style: .error)
                        .accessibilityIdentifier("admin.settings.notifications.recipientError")
                }

                HStack(spacing: 8) {
                    TextField("ops@example.com", text: $newRecipientInput)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.recipientField")
                        .onSubmit {
                            _ = addRecipients()
                        }

                    Button("Add") {
                        _ = addRecipients()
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
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(email)")
                            }
                            .padding(.leading, 12)
                            .padding(.trailing, 2)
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
                    digestNumericRow(
                        label: "Quiet window (min, 0–1440)",
                        value: config.debounceMinutes,
                        range: 0...1440,
                        fieldIdentifier: "admin.settings.notifications.\(idPrefix).debounceField"
                    )

                    digestNumericRow(
                        label: "Max wait cap (min, 0–1440)",
                        value: config.maxWaitMinutes,
                        range: 0...1440,
                        fieldIdentifier: "admin.settings.notifications.\(idPrefix).maxWaitField"
                    )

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
                            .foregroundStyle(.secondary)
                        Spacer()
                        StatusPillBadge(serverTimezone, tint: Color.watchAccent)
                    }
                    TextField("09:00", text: config.dailyTime)
                        .font(.subheadline)
                        .keyboardType(.numbersAndPunctuation)
                        .monospaced()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.\(idPrefix).dailyTime")
                }
            }
        }
    }

    private func digestNumericRow(
        label: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        fieldIdentifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                TextField(
                    "0",
                    text: Binding(
                        get: { String(value.wrappedValue) },
                        set: { raw in
                            errorMessage = nil
                            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.isEmpty {
                                value.wrappedValue = range.lowerBound
                            } else if let parsed = Int(trimmed) {
                                value.wrappedValue = max(range.lowerBound, min(range.upperBound, parsed))
                            }
                        }
                    )
                )
                .font(.subheadline)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 72)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.watchCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                }
                .accessibilityIdentifier(fieldIdentifier)
            }

            Stepper(
                "\(value.wrappedValue) min",
                value: value,
                in: range
            )
            .font(.caption)
        }
        .padding(10)
        .editorialInsetSubCard()
    }

    private var deliveryPoliciesCard: some View {
        EditorialCardContainer(title: "Delivery Policies") {
            VStack(spacing: 10) {
                Toggle("Suppress email if read in-app", isOn: $suppressEmailIfReadInApp)
                    .font(.subheadline.weight(.medium))
                    .tint(Color.watchAccent)
                    .padding(10)
                    .editorialInsetSubCard()

                Toggle("Notify admin on download failure", isOn: $notifyAdminOnDownloadFailed)
                    .font(.subheadline.weight(.medium))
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
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recipient Email")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("Recipient email (e.g. you@example.com)", text: $testEmailRecipient)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.notifications.testRecipientField")
                        .onChange(of: testEmailRecipient) { _, _ in
                            clearStaleTestState()
                        }
                        .onSubmit {
                            Task { await sendTestEmail() }
                        }
                }

                if !personalEmailTargets.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Text("Quick fill:")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(personalEmailTargets) { target in
                                Button(target.target) {
                                    AppHaptics.selection()
                                    testEmailRecipient = target.target
                                    clearStaleTestState()
                                }
                                .font(.caption2.weight(.medium))
                                .monospaced()
                                .foregroundStyle(Color.watchAccent)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.watchAccent.opacity(0.12), in: Capsule())
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("admin.settings.notifications.quickFill.\(target.id)")
                            }
                        }
                    }
                }

                if let testEmailError {
                    InlineStatusBanner(message: testEmailError, style: .error)
                        .accessibilityIdentifier("admin.settings.notifications.testEmailError")
                }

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
                    InlineStatusBanner(
                        message: result.ok
                            ? "Test email sent via \(result.provider?.displayName ?? emailProvider.displayName)."
                            : (result.error ?? "Failed to send test email."),
                        style: result.ok ? .success : .error
                    )
                    .accessibilityIdentifier("admin.settings.notifications.testEmailResult")
                }
            }
        }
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

    private func clearStaleTestState() {
        testEmailError = nil
        emailTestResult = nil
        errorMessage = nil
    }

    private func loadPersonalEmailTargets() async {
        guard let token = session.activeToken else { return }
        isLoadingPersonalTargets = true
        defer { isLoadingPersonalTargets = false }
        do {
            let response = try await session.apiClient.fetchNotificationTargets(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                channel: "email"
            )
            personalEmailTargets = response.targets
            personalTargetsError = nil
        } catch {
            personalTargetsError = error.localizedDescription
        }
    }

    private func togglePersonalTargetAlert(_ target: NotificationTargetDTO, receiveAdminAlerts: Bool) async {
        guard let token = session.activeToken, !updatingTargetIDs.contains(target.id) else { return }
        updatingTargetIDs.insert(target.id)
        personalTargetsError = nil
        defer { updatingTargetIDs.remove(target.id) }
        do {
            let response = try await session.apiClient.updateNotificationTarget(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                id: target.id,
                payload: UpdateNotificationTargetPayload.make(
                    receiveAdminAlerts: receiveAdminAlerts,
                    isAdmin: true
                )
            )
            personalEmailTargets = personalEmailTargets.map {
                $0.id == response.target.id ? response.target : $0
            }
            AppHaptics.success()
        } catch {
            personalTargetsError = error.localizedDescription
            AppHaptics.error()
        }
    }

    @discardableResult
    private func addRecipients() -> Bool {
        recipientInputError = nil
        let raw = newRecipientInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return true }

        let parsed = SettingsPayloadBuilder.parseAdminEmailRecipientsInput(raw)
        if !parsed.valid.isEmpty {
            let merged = SettingsPayloadBuilder.normalizeAdminEmailRecipients(adminEmailRecipients + parsed.valid)
            if merged.count > SettingsPayloadBuilder.maxAdminEmailRecipients {
                recipientInputError = "At most \(SettingsPayloadBuilder.maxAdminEmailRecipients) recipients are allowed."
                return false
            }
            adminEmailRecipients = merged
        }
        if !parsed.invalid.isEmpty {
            recipientInputError = "Invalid email(s): \(parsed.invalid.joined(separator: ", "))"
            newRecipientInput = parsed.invalid.joined(separator: ", ")
            return false
        }
        newRecipientInput = ""
        return true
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
        testEmailError = nil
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
            testEmailError = validationError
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
            testEmailError = error.localizedDescription
        }
    }

    private func save() async {
        errorMessage = nil
        successMessage = nil
        if !newRecipientInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard addRecipients() else {
                errorMessage = recipientInputError ?? "Fix invalid static admin email recipients before saving."
                return
            }
        }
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
