import SwiftUI

struct ProviderDetailSettingsView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let store: AdminSettingsStore
    let providerID: String

    @State private var draft = ProviderDraft(
        enabled: true,
        stringValues: [:],
        boolValues: [:],
        clearSecrets: [],
        limits: ProviderDownloadLimitsDraft()
    )
    @State private var hasHydrated: Bool = false
    @State private var pendingClearField: ProviderConfigFieldDTO?
    @State private var showingClearConfirmation: Bool = false

    @State private var isSaving: Bool = false
    @State private var isTesting: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var testResult: ProviderTestResultDTO?

    private var provider: FulfillmentProviderDTO? {
        store.provider(withID: providerID)
    }

    private var globalLimits: ProviderGlobalLimitsDTO {
        if let gl = store.globalLimits { return gl }
        if let s = store.settings { return ProviderGlobalLimitsDTO(from: s) }
        return ProviderGlobalLimitsDTO()
    }

    private var isLegacyMode: Bool {
        store.isLegacyFallbackMode
    }

    private var isToggleSupported: Bool {
        !isLegacyMode || providerID == "openlist"
    }

    private var isSaveSupported: Bool {
        !isLegacyMode || providerID == "aiostreams" || providerID == "openlist"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if isLegacyMode {
                        InlineStatusBanner(
                            title: "Legacy Server Mode (v0.4.0)",
                            message: legacyBannerMessage,
                            style: .info
                        )
                        .accessibilityIdentifier("admin.settings.provider.legacyBanner")
                    }

                    if let errorMessage {
                        InlineStatusBanner(
                            message: errorMessage,
                            style: .error,
                            onDismiss: { self.errorMessage = nil }
                        )
                        .accessibilityIdentifier("admin.settings.provider.errorBanner")
                    }

                    if let successMessage {
                        InlineStatusBanner(
                            message: successMessage,
                            style: .success,
                            onDismiss: { self.successMessage = nil }
                        )
                        .accessibilityIdentifier("admin.settings.provider.successBanner")
                    }

                    if let provider {
                        statusCard(for: provider)

                        if !provider.configSchema.isEmpty || provider.supportsTest {
                            configurationCard(for: provider)
                        }

                        if let testResult {
                            testResultCard(testResult, provider: provider)
                        }

                        downloadLimitsCard(for: provider)
                    } else {
                        EditorialCardContainer(title: "Provider Unavailable") {
                            Text("This provider is no longer registered on the server.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .editorialInsetSubCard()
                        }
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
                .id("provider.top")
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: errorMessage) { _, next in
                if next != nil {
                    withAnimation { proxy.scrollTo("provider.top", anchor: .top) }
                }
            }
            .onChange(of: successMessage) { _, next in
                if next != nil {
                    withAnimation { proxy.scrollTo("provider.top", anchor: .top) }
                }
            }
        }
        .keyboardDoneToolbar()
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle(provider?.displayName ?? "Provider Settings")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if provider != nil {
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
                                Label(
                                    isSaveSupported ? "Save Provider Settings" : "Upgrade Server to Edit",
                                    systemImage: "checkmark.circle.fill"
                                )
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .controlSize(.large)
                    .disabled(isSaving || isTesting || !isSaveSupported)
                    .accessibilityIdentifier("admin.settings.provider.saveButton")
                }
            }
        }
        .onAppear {
            hydrateIfNeeded()
        }
        .onChange(of: provider) { _, latest in
            if !hasHydrated, let latest {
                draft = ProviderDraft.hydrate(from: latest)
                hasHydrated = true
            }
        }
        .alert(
            "Clear \(pendingClearField?.label ?? "Stored Secret")?",
            isPresented: $showingClearConfirmation,
            presenting: pendingClearField
        ) { field in
            Button("Clear on Save", role: .destructive) {
                draft.stringValues[field.key] = ""
                draft.clearSecrets.insert(field.key)
                testResult = nil
                pendingClearField = nil
            }
            Button("Cancel", role: .cancel) {
                draft.clearSecrets.remove(field.key)
                pendingClearField = nil
            }
        } message: { field in
            Text("Saving will remove the stored \(field.label) until you enter a new value.")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.settings.provider.root")
    }

    private var legacyBannerMessage: String {
        switch providerID {
        case "aiostreams":
            "Saves and connection tests route to legacy /api/settings endpoints. Toggling AIOStreams and per-provider download limits require a newer server."
        case "openlist":
            "Saves and connection tests route to legacy /api/settings endpoints. Per-provider download limits require a newer server."
        default:
            "Per-provider toggles and download limits for this provider require bro-watch v0.5.0 or newer."
        }
    }

    // MARK: - Cards

    private func statusCard(for provider: FulfillmentProviderDTO) -> some View {
        EditorialCardContainer(
            title: "Provider Status",
            trailing: provider.statusLabel,
            footer: isToggleSupported
                ? "Disabled providers are hidden from Source Picker and reject new enqueues, browses, and retries."
                : "Enabling or disabling this provider requires bro-watch v0.5.0 or newer."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: provider.sfSymbolName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(provider.accentColor)
                        .frame(width: 40, height: 40)
                        .background(
                            provider.accentColor.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(provider.displayName)
                                .font(.headline)
                            StatusPillBadge(provider.statusLabel, tint: provider.statusTint)
                        }
                        if !provider.description.isEmpty {
                            Text(provider.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Toggle("Enable \(provider.displayName)", isOn: $draft.enabled)
                    .font(.subheadline.weight(.medium))
                    .tint(Color.watchAccent)
                    .disabled(!isToggleSupported)
                    .padding(12)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.provider.enabledToggle")
            }
        }
    }

    private func configurationCard(for provider: FulfillmentProviderDTO) -> some View {
        let hasSecrets = provider.configSchema.contains(where: \.isSensitive)
        let footer = hasSecrets
            ? "Stored secrets are write-only and never returned by the server. Leave a secret field blank to keep its existing value."
            : "Changes apply immediately after saving."
        let canTest = ProviderSettingsPayloadBuilder.canTest(provider: provider, draft: draft)

        return EditorialCardContainer(
            title: "Configuration",
            trailing: provider.configured ? "Configured" : "Setup Needed",
            footer: footer
        ) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(provider.configSchema) { field in
                    fieldView(field, provider: provider)
                }

                if provider.supportsTest {
                    Button {
                        Task { await runConnectionTest(provider: provider) }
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
                    .buttonStyle(.registryOutline)
                    .disabled(isTesting || isSaving || !canTest)
                    .accessibilityIdentifier("admin.settings.provider.testButton")
                }
            }
        }
    }

    @ViewBuilder
    private func fieldView(_ field: ProviderConfigFieldDTO, provider: FulfillmentProviderDTO) -> some View {
        if field.isSensitive {
            sensitiveFieldView(field, provider: provider)
        } else {
            switch field.type {
            case .boolean:
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(
                        field.label,
                        isOn: Binding(
                            get: { draft.boolValues[field.key] ?? field.defaultValue?.boolValue ?? false },
                            set: { draft.boolValues[field.key] = $0 }
                        )
                    )
                    .font(.subheadline.weight(.medium))
                    .tint(Color.watchAccent)
                    .padding(12)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.provider.field.\(field.key)")

                    if let help = field.helpText, !help.isEmpty {
                        Text(help)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

            case .select:
                selectFieldView(field)

            case .url:
                textInputFieldView(field, keyboard: .URL)

            case .number:
                textInputFieldView(field, keyboard: .decimalPad)

            case .text, .secret, .unknown:
                textInputFieldView(field, keyboard: .default)
            }
        }
    }

    private func sensitiveFieldView(
        _ field: ProviderConfigFieldDTO,
        provider: FulfillmentProviderDTO
    ) -> some View {
        let secretState = provider.secretFields[field.key]
        let hasStoredValue = secretState?.hasValue ?? false
        let isClearing = draft.clearSecrets.contains(field.key)

        return VStack(alignment: .leading, spacing: 8) {
            if hasStoredValue {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Color.watchAccent)
                    Text(secretState?.hint ?? "\(field.label) saved on server")
                        .font(.caption.weight(.semibold))
                        .monospaced(secretState?.hint != nil)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    StatusPillBadge("WRITE-ONLY", tint: Color.watchAccent)
                }
                .padding(10)
                .editorialInsetSubCard()
                .accessibilityIdentifier("admin.settings.provider.secretBadge.\(field.key)")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(fieldLabelText(field))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                SecureField(
                    hasStoredValue
                        ? "Replace \(field.label.lowercased()) (leave blank to keep)"
                        : (field.placeholder ?? "Enter \(field.label.lowercased())"),
                    text: stringBinding(for: field.key, clearingSecretOnEdit: true)
                )
                .font(.subheadline)
                .keyboardType(field.type == .url ? .URL : .default)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(isClearing)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .editorialInsetSubCard()
                .accessibilityIdentifier("admin.settings.provider.field.\(field.key)")

                if let help = field.helpText, !help.isEmpty {
                    Text(help)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if hasStoredValue {
                Toggle(
                    isOn: Binding(
                        get: { draft.clearSecrets.contains(field.key) },
                        set: { nextValue in
                            if nextValue {
                                pendingClearField = field
                                showingClearConfirmation = true
                            } else {
                                draft.clearSecrets.remove(field.key)
                                testResult = nil
                            }
                        }
                    )
                ) {
                    Text("Clear stored \(field.label.lowercased()) on save")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isClearing ? .red : .secondary)
                }
                .tint(.red)
                .accessibilityIdentifier("admin.settings.provider.clearToggle.\(field.key)")
            }
        }
    }

    private func textInputFieldView(
        _ field: ProviderConfigFieldDTO,
        keyboard: UIKeyboardType
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(fieldLabelText(field))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            TextField(
                field.placeholder ?? "Enter \(field.label.lowercased())",
                text: stringBinding(for: field.key, clearingSecretOnEdit: false)
            )
            .font(.subheadline)
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .editorialInsetSubCard()
            .accessibilityIdentifier("admin.settings.provider.field.\(field.key)")

            if let help = field.helpText, !help.isEmpty {
                Text(help)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func selectFieldView(_ field: ProviderConfigFieldDTO) -> some View {
        let options = field.options ?? []
        let selectedValue = draft.stringValues[field.key]
            ?? field.defaultValue?.stringValue
            ?? options.first?.value
            ?? ""
        let selectedOption = options.first(where: { $0.value == selectedValue })

        return VStack(alignment: .leading, spacing: 6) {
            Text(fieldLabelText(field))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if options.count <= 3 {
                Picker(field.label, selection: stringBinding(for: field.key, clearingSecretOnEdit: false)) {
                    ForEach(options) { option in
                        Text(option.label).tag(option.value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("admin.settings.provider.field.\(field.key)")
            } else {
                Picker(field.label, selection: stringBinding(for: field.key, clearingSecretOnEdit: false)) {
                    ForEach(options) { option in
                        Text(option.label).tag(option.value)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .editorialInsetSubCard()
                .accessibilityIdentifier("admin.settings.provider.field.\(field.key)")
            }

            if let description = selectedOption?.description, !description.isEmpty {
                Text(description)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if let help = field.helpText, !help.isEmpty {
                Text(help)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func testResultCard(_ result: ProviderTestResultDTO, provider: FulfillmentProviderDTO) -> some View {
        EditorialCardContainer(
            title: result.ok ? "\(provider.displayName) Verified" : "Connection Test Failed"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if result.ok {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(result.message ?? "Connected to \(provider.displayName)")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if let items = result.items {
                            StatusPillBadge("\(items.count) ITEMS", tint: Color.watchAccent)
                        }
                    }

                    if let details = result.details, !details.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("\(detail.label):")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Text(detail.value)
                                        .font(.caption)
                                        .monospaced()
                                        .foregroundStyle(.primary)
                                }
                            }
                        }
                    }

                    if let items = result.items {
                        if items.isEmpty {
                            Text("No items were returned.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                                    HStack(spacing: 8) {
                                        Image(systemName: "externaldrive.fill")
                                            .font(.caption)
                                            .foregroundStyle(Color.watchAccent)
                                        Text(item.name)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Text(item.path)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                        Text(result.error ?? "Unable to connect to \(provider.displayName).")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .editorialInsetSubCard(highlighted: result.ok)
        }
        .accessibilityIdentifier("admin.settings.provider.testResult")
    }

    private func downloadLimitsCard(for provider: FulfillmentProviderDTO) -> some View {
        let globalSpeedLabel = globalLimits.downloadSpeedLimit == "0" ? "Unlimited" : globalLimits.downloadSpeedLimit
        let globalPerFileLabel = globalLimits.downloadPerFileSpeedLimit == "0" ? "Unlimited" : globalLimits.downloadPerFileSpeedLimit
        let footer = isLegacyMode
            ? "Per-provider download limits require bro-watch v0.5.0 or newer."
            : "Global totals: max \(globalLimits.maxConcurrentDownloads) concurrent · \(globalSpeedLabel) overall · \(globalPerFileLabel) per-file · \(globalLimits.downloadSplit) connections. Provider limits always stay within the global ceiling."

        return EditorialCardContainer(
            title: "Download Limits",
            trailing: provider.downloadLimits.hasCustomOverrides ? "Custom" : "Global",
            footer: footer
        ) {
            VStack(alignment: .leading, spacing: 14) {
                // 1. Max Concurrent Downloads
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Custom Max Concurrent", isOn: $draft.limits.useCustomConcurrency)
                        .font(.subheadline.weight(.medium))
                        .tint(Color.watchAccent)
                        .accessibilityIdentifier("admin.settings.provider.limits.concurrentToggle")

                    if draft.limits.useCustomConcurrency {
                        let unit = draft.limits.maxConcurrentDownloads == 1 ? "active download" : "active downloads"
                        Stepper(
                            value: $draft.limits.maxConcurrentDownloads,
                            in: SettingsPayloadBuilder.minConcurrentDownloads...SettingsPayloadBuilder.maxConcurrentDownloads
                        ) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(draft.limits.maxConcurrentDownloads)")
                                    .font(.subheadline.weight(.semibold).monospaced())
                                Text(unit)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.provider.limits.concurrentStepper")
                    } else {
                        Text("Inherits global ceiling (\(globalLimits.maxConcurrentDownloads) active downloads).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()

                // 2. Provider Total Speed Limit
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Custom Provider Total Speed", isOn: $draft.limits.useCustomMaxSpeed)
                        .font(.subheadline.weight(.medium))
                        .tint(Color.watchAccent)
                        .accessibilityIdentifier("admin.settings.provider.limits.maxSpeedToggle")

                    if draft.limits.useCustomMaxSpeed {
                        HStack(spacing: 8) {
                            TextField("e.g. 20", text: $draft.limits.maxSpeedValue)
                                .font(.subheadline)
                                .keyboardType(.numberPad)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("admin.settings.provider.limits.maxSpeedField")

                            Picker("Unit", selection: $draft.limits.maxSpeedUnit) {
                                ForEach(SpeedLimitUnit.allCases) { unit in
                                    Text(unit.label).tag(unit)
                                }
                            }
                            .pickerStyle(.segmented)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        Text("Shared evenly across this provider's active downloads and bounded by the global total (\(globalSpeedLabel)).")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No per-provider aggregate cap (bounded by global \(globalSpeedLabel)).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()

                // 3. Per-File Speed Limit (Inherit Global vs Explicit Unlimited "0" vs Custom)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Per-File Speed Limit")
                        .font(.subheadline.weight(.medium))

                    Picker("Per-File Speed Mode", selection: $draft.limits.perFileSpeedMode) {
                        ForEach(PerFileSpeedLimitMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("admin.settings.provider.limits.perFileModePicker")

                    switch draft.limits.perFileSpeedMode {
                    case .inheritGlobal:
                        Text("Inherits global per-file cap (\(globalPerFileLabel)).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    case .unlimited:
                        Text("Explicitly unlimited (overrides any global per-file speed cap, still respects provider and global totals).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    case .custom:
                        HStack(spacing: 8) {
                            TextField("e.g. 10", text: $draft.limits.perFileSpeedValue)
                                .font(.subheadline)
                                .keyboardType(.numberPad)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("admin.settings.provider.limits.perFileSpeedField")

                            Picker("Unit", selection: $draft.limits.perFileSpeedUnit) {
                                ForEach(SpeedLimitUnit.allCases) { unit in
                                    Text(unit.label).tag(unit)
                                }
                            }
                            .pickerStyle(.segmented)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }

                Divider()

                // 4. Connection Split
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Custom Connections / Split", isOn: $draft.limits.useCustomSplit)
                        .font(.subheadline.weight(.medium))
                        .tint(Color.watchAccent)
                        .accessibilityIdentifier("admin.settings.provider.limits.splitToggle")

                    if draft.limits.useCustomSplit {
                        let unit = draft.limits.split == 1 ? "connection / file" : "connections / file"
                        Stepper(
                            value: $draft.limits.split,
                            in: SettingsPayloadBuilder.minDownloadSplit...SettingsPayloadBuilder.maxDownloadSplit
                        ) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(draft.limits.split)")
                                    .font(.subheadline.weight(.semibold).monospaced())
                                Text(unit)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.provider.limits.splitStepper")
                    } else {
                        Text("Inherits global split (\(globalLimits.downloadSplit) connections / file).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(isLegacyMode)
            .opacity(isLegacyMode ? 0.55 : 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.settings.provider.limitsCard")
    }

    // MARK: - Helpers & Actions

    private func fieldLabelText(_ field: ProviderConfigFieldDTO) -> String {
        if field.required || (field.requiredWhenEnabled && draft.enabled) {
            return "\(field.label) *"
        }
        return field.label
    }

    private func stringBinding(for key: String, clearingSecretOnEdit: Bool) -> Binding<String> {
        Binding(
            get: { draft.stringValues[key] ?? "" },
            set: { newValue in
                draft.stringValues[key] = newValue
                if clearingSecretOnEdit && !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draft.clearSecrets.remove(key)
                }
                testResult = nil
                errorMessage = nil
            }
        )
    }

    private func hydrateIfNeeded() {
        guard !hasHydrated, let provider else { return }
        hasHydrated = true
        draft = ProviderDraft.hydrate(from: provider)
    }

    private func runConnectionTest(provider: FulfillmentProviderDTO) async {
        errorMessage = nil
        successMessage = nil

        if let validationError = ProviderSettingsPayloadBuilder.validate(
            provider: provider,
            draft: draft,
            includeLimits: false
        ) {
            errorMessage = validationError
            return
        }
        guard let token = session.activeToken else { return }

        isTesting = true
        defer { isTesting = false }

        do {
            let result: ProviderTestResultDTO
            if isLegacyMode {
                result = try await runLegacyConnectionTest(provider: provider, token: token)
            } else {
                let testPayload = ProviderSettingsPayloadBuilder.buildTestPayload(
                    provider: provider,
                    draft: draft
                )
                result = try await session.apiClient.testProvider(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    id: provider.id,
                    config: testPayload.config,
                    clearSecrets: testPayload.clearSecrets
                )
            }
            testResult = result
            if result.ok {
                AppHaptics.success()
            } else {
                AppHaptics.warning()
            }
        } catch {
            AppHaptics.error()
            errorMessage = error.localizedDescription
        }
    }

    private func runLegacyConnectionTest(
        provider: FulfillmentProviderDTO,
        token: String
    ) async throws -> ProviderTestResultDTO {
        switch provider.id {
        case "aiostreams":
            let payload = ProviderSettingsPayloadBuilder.buildLegacyTestManifestPayload(draft: draft)
            let legacy = try await session.apiClient.testAIOStreamsManifest(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: payload
            )
            return ProviderTestResultDTO.fromLegacyManifestTest(legacy)

        case "openlist":
            let payload = ProviderSettingsPayloadBuilder.buildLegacyTestOpenListPayload(draft: draft)
            do {
                let legacy = try await session.apiClient.testOpenList(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    payload: payload
                )
                return ProviderTestResultDTO.fromLegacyOpenListTest(legacy)
            } catch let apiError as APIError {
                if apiError.isGenuineSessionExpired {
                    throw apiError
                }
                if case .http(_, let message, _, _, _) = apiError {
                    return ProviderTestResultDTO(ok: false, error: message)
                }
                throw apiError
            }

        default:
            return ProviderTestResultDTO(
                ok: false,
                error: "Connection testing for \(provider.displayName) requires a newer server."
            )
        }
    }

    private func save() async {
        guard let provider else { return }
        errorMessage = nil
        successMessage = nil

        if let validationError = ProviderSettingsPayloadBuilder.validate(
            provider: provider,
            draft: draft,
            includeLimits: !isLegacyMode
        ) {
            errorMessage = validationError
            return
        }
        guard let token = session.activeToken else { return }

        isSaving = true
        defer { isSaving = false }

        do {
            let updated: FulfillmentProviderDTO
            if isLegacyMode {
                guard let legacyPayload = ProviderSettingsPayloadBuilder.buildLegacySettingsPayload(
                    provider: provider,
                    draft: draft
                ) else {
                    errorMessage = "Saving settings for \(provider.displayName) requires bro-watch v0.5.0 or newer."
                    return
                }
                updated = try await store.saveLegacyProviderFallback(
                    apiClient: session.apiClient,
                    server: server,
                    token: token,
                    id: provider.id,
                    settingsPayload: legacyPayload
                )
            } else {
                let payload = ProviderSettingsPayloadBuilder.buildUpdatePayload(
                    provider: provider,
                    draft: draft,
                    includeLimits: true
                )
                updated = try await store.saveProvider(
                    apiClient: session.apiClient,
                    server: server,
                    token: token,
                    id: provider.id,
                    payload: payload
                )
            }
            draft = ProviderDraft.hydrate(from: updated)
            successMessage = "\(updated.displayName) settings saved."
            AppHaptics.success()
        } catch {
            AppHaptics.error()
            errorMessage = error.localizedDescription
        }
    }
}
