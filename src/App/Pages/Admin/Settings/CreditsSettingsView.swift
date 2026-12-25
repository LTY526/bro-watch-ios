import SwiftUI

struct CreditsSettingsView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore

    let server: ServerProfile
    let store: AdminSettingsStore

    @State private var creditsEnabled: Bool = true
    @State private var defaultDailyCredits: Int = 5
    @State private var defaultDailyCreditsInput: String = "5"
    @State private var serverTimezone: String = "UTC"
    @State private var hasHydrated: Bool = false

    @State private var isSaving: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?

    private var timezoneIsValid: Bool {
        SettingsPayloadBuilder.isValidIANATimeZone(serverTimezone)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                if let errorMessage {
                    InlineStatusBanner(
                        message: errorMessage,
                        style: .error,
                        onDismiss: { self.errorMessage = nil }
                    )
                }
                if let successMessage {
                    InlineStatusBanner(
                        message: successMessage,
                        style: .success,
                        onDismiss: { self.successMessage = nil }
                    )
                }

                EditorialCardContainer(
                    title: "Request Credit Policy",
                    footer: "Admins always have unlimited credits. Non-admin users refill up to their daily allowance at midnight in the server timezone."
                ) {
                    VStack(spacing: 12) {
                        Toggle("Enable Request Credits", isOn: $creditsEnabled)
                            .font(.subheadline.weight(.medium))
                            .tint(Color.watchAccent)
                            .padding(12)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.settings.credits.enabledToggle")

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Text("Default Daily Credits (\(SettingsPayloadBuilder.minDailyCredits)–\(SettingsPayloadBuilder.maxDailyCredits))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                TextField("5", text: $defaultDailyCreditsInput)
                                    .font(.subheadline)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .monospacedDigit()
                                    .frame(width: 76)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.watchCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                                    }
                                    .accessibilityIdentifier("admin.settings.credits.dailyField")
                                    .onChange(of: defaultDailyCreditsInput) { _, newValue in
                                        errorMessage = nil
                                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if let parsed = Int(trimmed),
                                           parsed >= SettingsPayloadBuilder.minDailyCredits,
                                           parsed <= SettingsPayloadBuilder.maxDailyCredits,
                                           parsed != defaultDailyCredits {
                                            defaultDailyCredits = parsed
                                        }
                                    }
                            }

                            Stepper(
                                "Adjust: \(defaultDailyCredits) / day",
                                value: $defaultDailyCredits,
                                in: SettingsPayloadBuilder.minDailyCredits...SettingsPayloadBuilder.maxDailyCredits
                            )
                            .accessibilityIdentifier("admin.settings.credits.dailyStepper")
                            .onChange(of: defaultDailyCredits) { _, newValue in
                                errorMessage = nil
                                if defaultDailyCreditsInput.trimmingCharacters(in: .whitespacesAndNewlines) != String(newValue) {
                                    defaultDailyCreditsInput = String(newValue)
                                }
                            }
                        }
                        .padding(12)
                        .editorialInsetSubCard()
                    }
                }

                EditorialCardContainer(
                    title: "Server Timezone",
                    trailing: timezoneIsValid ? "Valid IANA" : "Invalid",
                    trailingColor: timezoneIsValid ? Color.watchAccent : .red,
                    footer: "Used for daily credit refills and daily notification digests. Offset strings like GMT+8 are not allowed."
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Common Timezones")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Picker("Common Timezones", selection: Binding(
                                get: { CommonIANATimezones.all.contains(serverTimezone) ? serverTimezone : "" },
                                set: { selected in
                                    if !selected.isEmpty {
                                        serverTimezone = selected
                                    }
                                }
                            )) {
                                Text("Custom…").tag("")
                                ForEach(CommonIANATimezones.all, id: \.self) { tz in
                                    Text(tz).tag(tz)
                                }
                            }
                            .pickerStyle(.menu)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .editorialInsetSubCard()
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("IANA Timezone")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField("IANA Timezone (e.g. Asia/Singapore)", text: $serverTimezone)
                                .font(.subheadline)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .editorialInsetSubCard(borderColor: timezoneIsValid ? nil : .red)
                                .accessibilityIdentifier("admin.settings.credits.timezoneField")
                        }

                        Button {
                            AppHaptics.selection()
                            serverTimezone = SettingsPayloadBuilder.detectDeviceTimeZone()
                        } label: {
                            Label("Use Device Timezone (\(SettingsPayloadBuilder.detectDeviceTimeZone()))", systemImage: "globe")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.registryOutline)
                        .controlSize(.small)
                        .accessibilityIdentifier("admin.settings.credits.deviceTimezoneButton")
                    }
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            .id("credits.top")
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: errorMessage) { _, next in
            if next != nil {
                withAnimation { proxy.scrollTo("credits.top", anchor: .top) }
            }
        }
        .onChange(of: successMessage) { _, next in
            if next != nil {
                withAnimation { proxy.scrollTo("credits.top", anchor: .top) }
            }
        }
        }
        .keyboardDoneToolbar()
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Request Credits")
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
                            Label("Save Request Credit Settings", systemImage: "checkmark.circle.fill")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .controlSize(.large)
                .disabled(isSaving || !timezoneIsValid)
                .accessibilityIdentifier("admin.settings.credits.saveButton")
            }
        }
        .onAppear {
            hydrateIfNeeded()
        }
    }

    private func hydrateIfNeeded() {
        guard !hasHydrated, let settings = store.settings else { return }
        hasHydrated = true
        creditsEnabled = settings.creditsEnabled
        defaultDailyCredits = settings.defaultDailyCredits
        defaultDailyCreditsInput = String(settings.defaultDailyCredits)
        serverTimezone = settings.serverTimezone
    }

    private func save() async {
        errorMessage = nil
        successMessage = nil

        let trimmedDaily = defaultDailyCreditsInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedDaily.range(of: #"^\d+$"#, options: .regularExpression) != nil,
              let parsedDaily = Int(trimmedDaily),
              parsedDaily >= SettingsPayloadBuilder.minDailyCredits,
              parsedDaily <= SettingsPayloadBuilder.maxDailyCredits else {
            errorMessage = "Default daily credits must be a whole number between \(SettingsPayloadBuilder.minDailyCredits) and \(SettingsPayloadBuilder.maxDailyCredits)."
            return
        }
        defaultDailyCredits = parsedDaily

        let trimmedTz = serverTimezone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SettingsPayloadBuilder.isValidIANATimeZone(trimmedTz) else {
            errorMessage = "Enter a valid IANA timezone (e.g. UTC or Asia/Singapore)."
            return
        }
        guard let token = session.activeToken else { return }

        isSaving = true
        defer { isSaving = false }

        let payload = SettingsPayloadBuilder.buildCreditsSettingsUpdatePayload(
            CreditsSettingsDraft(
                creditsEnabled: creditsEnabled,
                defaultDailyCredits: parsedDaily,
                serverTimezone: trimmedTz
            )
        )

        do {
            let updated = try await store.save(
                apiClient: session.apiClient,
                server: server,
                token: token,
                payload: payload
            )
            creditsEnabled = updated.creditsEnabled
            defaultDailyCredits = updated.defaultDailyCredits
            defaultDailyCreditsInput = String(updated.defaultDailyCredits)
            serverTimezone = updated.serverTimezone
            await liveStore.refreshCredits()
            successMessage = "Request credit settings saved."
            AppHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
