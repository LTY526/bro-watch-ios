import SwiftUI

struct CreditsSettingsView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore

    let server: ServerProfile
    let store: AdminSettingsStore

    @State private var creditsEnabled: Bool = true
    @State private var defaultDailyCredits: Int = 5
    @State private var serverTimezone: String = "UTC"
    @State private var hasHydrated: Bool = false

    @State private var isSaving: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?

    private var timezoneIsValid: Bool {
        SettingsPayloadBuilder.isValidIANATimeZone(serverTimezone)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                if let errorMessage {
                    statusBanner(message: errorMessage, isError: true)
                }
                if let successMessage {
                    statusBanner(message: successMessage, isError: false)
                }

                EditorialCardContainer(
                    title: "Request Credit Policy",
                    footer: "Admins always have unlimited credits. Non-admin users refill up to their daily allowance at midnight in the server timezone."
                ) {
                    VStack(spacing: 12) {
                        Toggle("Enable Request Credits", isOn: $creditsEnabled)
                            .tint(Color.watchAccent)
                            .padding(12)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.settings.credits.enabledToggle")

                        Stepper(
                            "Default Daily Credits: \(defaultDailyCredits)",
                            value: $defaultDailyCredits,
                            in: SettingsPayloadBuilder.minDailyCredits...SettingsPayloadBuilder.maxDailyCredits
                        )
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.credits.dailyStepper")
                    }
                }

                EditorialCardContainer(
                    title: "Server Timezone",
                    trailing: timezoneIsValid ? "Valid IANA" : "Invalid",
                    footer: "Used for daily credit refills and daily notification digests. Offset strings like GMT+8 are not allowed."
                ) {
                    VStack(alignment: .leading, spacing: 10) {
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

                        TextField("IANA Timezone (e.g. Asia/Singapore)", text: $serverTimezone)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12)
                            .editorialInsetSubCard(highlighted: !timezoneIsValid)
                            .accessibilityIdentifier("admin.settings.credits.timezoneField")

                        Button {
                            AppHaptics.selection()
                            serverTimezone = SettingsPayloadBuilder.detectDeviceTimeZone()
                        } label: {
                            Label("Use Device Timezone (\(SettingsPayloadBuilder.detectDeviceTimeZone()))", systemImage: "globe")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.registryOutline)
                        .accessibilityIdentifier("admin.settings.credits.deviceTimezoneButton")
                    }
                }

                Button {
                    Task { await save() }
                } label: {
                    Text(isSaving ? "Saving…" : "Save Request Credit Settings")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .disabled(isSaving || !timezoneIsValid)
                .accessibilityIdentifier("admin.settings.credits.saveButton")
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Request Credits")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            hydrateIfNeeded()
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
        creditsEnabled = settings.creditsEnabled
        defaultDailyCredits = settings.defaultDailyCredits
        serverTimezone = settings.serverTimezone
    }

    private func save() async {
        errorMessage = nil
        successMessage = nil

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
                defaultDailyCredits: defaultDailyCredits,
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
            serverTimezone = updated.serverTimezone
            await liveStore.refreshCredits()
            successMessage = "Request credit settings saved."
            AppHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
