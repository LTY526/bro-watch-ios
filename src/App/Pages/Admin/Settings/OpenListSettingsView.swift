import SwiftUI

struct OpenListSettingsView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let store: AdminSettingsStore

    @State private var openlistEnabled: Bool = false
    @State private var openlistUrlInput: String = ""
    @State private var tokenInput: String = ""
    @State private var clearToken: Bool = false
    @State private var openlistDownloadMode: OpenListDownloadMode = .proxy

    @State private var showingClearTokenConfirm: Bool = false
    @State private var hasHydrated: Bool = false
    @State private var isSaving: Bool = false
    @State private var isTesting: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var testResult: OpenListTestResult?

    private var hasConfiguredToken: Bool {
        store.settings?.hasOpenlistToken ?? false
    }

    private var canTestConnection: Bool {
        !openlistUrlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
                        .accessibilityIdentifier("admin.settings.openlist.errorBanner")
                    }
                    if let successMessage {
                        InlineStatusBanner(
                            message: successMessage,
                            style: .success,
                            onDismiss: { self.successMessage = nil }
                        )
                        .accessibilityIdentifier("admin.settings.openlist.successBanner")
                    }

                    connectionCard
                    transportCard

                    if let testResult {
                        testResultCard(testResult)
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
                .id("openlist.top")
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: errorMessage) { _, next in
                if next != nil {
                    withAnimation { proxy.scrollTo("openlist.top", anchor: .top) }
                }
            }
            .onChange(of: successMessage) { _, next in
                if next != nil {
                    withAnimation { proxy.scrollTo("openlist.top", anchor: .top) }
                }
            }
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("OpenList Cloud Drive")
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
                            Label("Save OpenList Settings", systemImage: "checkmark.circle.fill")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .controlSize(.large)
                .disabled(isSaving || isTesting)
                .accessibilityIdentifier("admin.settings.openlist.saveButton")
            }
        }
        .onAppear {
            hydrateIfNeeded()
        }
        .alert("Clear OpenList Admin Token?", isPresented: $showingClearTokenConfirm) {
            Button("Clear on Save", role: .destructive) {
                tokenInput = ""
                clearToken = true
                testResult = nil
            }
            Button("Cancel", role: .cancel) {
                clearToken = false
            }
        } message: {
            Text("Saving will remove the stored OpenList Admin Token. Private drives requiring authentication will fail until you enter a new token.")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.settings.openlist.root")
    }

    // MARK: - Cards

    private var connectionCard: some View {
        EditorialCardContainer(
            title: "OpenList Connection",
            trailing: openlistEnabled ? "Enabled" : "Disabled",
            footer: "Stored OpenList Admin Tokens are write-only and never returned by the server. Leave the token blank to keep the existing secret."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Enable OpenList Cloud Drive", isOn: $openlistEnabled)
                    .font(.subheadline.weight(.medium))
                    .tint(Color.watchAccent)
                    .accessibilityIdentifier("admin.settings.openlist.enabledToggle")

                VStack(alignment: .leading, spacing: 6) {
                    Text("Base URL")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("http://192.168.1.50:5244", text: $openlistUrlInput)
                        .font(.subheadline)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.openlist.urlField")
                        .onChange(of: openlistUrlInput) { _, _ in
                            testResult = nil
                            errorMessage = nil
                        }
                }

                if hasConfiguredToken {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(Color.watchAccent)
                        Text("Admin token saved on server")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        StatusPillBadge("WRITE-ONLY", tint: Color.watchAccent)
                    }
                    .padding(10)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.openlist.tokenSavedBadge")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Admin Token (Optional for Public Drives)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    SecureField(
                        hasConfiguredToken
                            ? "Replace admin token (leave blank to keep)"
                            : "Enter OpenList static Admin Token",
                        text: $tokenInput
                    )
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(clearToken)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.openlist.tokenField")
                    .onChange(of: tokenInput) { _, newValue in
                        if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            clearToken = false
                        }
                        testResult = nil
                        errorMessage = nil
                    }
                }

                if hasConfiguredToken {
                    Toggle(isOn: Binding(
                        get: { clearToken },
                        set: { nextValue in
                            if nextValue {
                                showingClearTokenConfirm = true
                            } else {
                                clearToken = false
                                testResult = nil
                            }
                        }
                    )) {
                        Text("Clear stored admin token on save")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(clearToken ? .red : .secondary)
                    }
                    .tint(.red)
                    .accessibilityIdentifier("admin.settings.openlist.clearTokenToggle")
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
                .buttonStyle(.registryOutline)
                .disabled(isTesting || isSaving || !canTestConnection)
                .accessibilityIdentifier("admin.settings.openlist.testButton")
            }
        }
    }

    private var transportCard: some View {
        EditorialCardContainer(
            title: "Download Transport",
            trailing: openlistDownloadMode.displayName,
            footer: openlistDownloadMode.shortDescription
        ) {
            Picker("Download Transport", selection: $openlistDownloadMode) {
                ForEach(OpenListDownloadMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("admin.settings.openlist.downloadModePicker")
        }
    }

    private func testResultCard(_ result: OpenListTestResult) -> some View {
        EditorialCardContainer(title: result.ok ? "OpenList Verified" : "Connection Test Failed") {
            VStack(alignment: .leading, spacing: 8) {
                if result.ok {
                    let drives = result.drives ?? []
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("Connected to OpenList")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        StatusPillBadge("\(drives.count) DRIVES", tint: Color.watchAccent)
                    }

                    if drives.isEmpty {
                        Text("No mounted root drives were returned at /.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(drives) { drive in
                                HStack(spacing: 8) {
                                    Image(systemName: "externaldrive.fill")
                                        .font(.caption)
                                        .foregroundStyle(Color.watchAccent)
                                    Text(drive.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(drive.path)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                } else {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                        Text(result.error ?? "Unable to connect to OpenList.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .editorialInsetSubCard(highlighted: result.ok)
        }
        .accessibilityIdentifier("admin.settings.openlist.testResult")
    }

    // MARK: - Actions

    private func hydrateIfNeeded() {
        guard !hasHydrated, let settings = store.settings else { return }
        hasHydrated = true
        openlistEnabled = settings.openlistEnabled
        openlistUrlInput = settings.openlistUrl ?? ""
        tokenInput = ""
        clearToken = false
        openlistDownloadMode = settings.openlistDownloadMode
    }

    private func runConnectionTest() async {
        errorMessage = nil
        successMessage = nil
        guard let token = session.activeToken else { return }

        let draft = TestOpenListDraft(
            openlistUrl: openlistUrlInput,
            tokenInput: tokenInput,
            clearToken: clearToken
        )
        if let validationError = SettingsPayloadBuilder.validateTestOpenListDraft(draft) {
            errorMessage = validationError
            return
        }

        isTesting = true
        defer { isTesting = false }

        do {
            let payload = SettingsPayloadBuilder.buildTestOpenListPayload(draft)
            testResult = try await session.apiClient.testOpenList(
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

        let draft = OpenListDraft(
            openlistEnabled: openlistEnabled,
            openlistUrl: openlistUrlInput,
            tokenInput: tokenInput,
            clearToken: clearToken,
            openlistDownloadMode: openlistDownloadMode
        )
        if let validationError = SettingsPayloadBuilder.validateOpenListDraft(draft) {
            errorMessage = validationError
            return
        }

        isSaving = true
        defer { isSaving = false }

        let payload = SettingsPayloadBuilder.buildOpenListUpdatePayload(draft)
        do {
            let updated = try await store.save(
                apiClient: session.apiClient,
                server: server,
                token: token,
                payload: payload
            )
            openlistEnabled = updated.openlistEnabled
            openlistUrlInput = updated.openlistUrl ?? ""
            tokenInput = ""
            clearToken = false
            openlistDownloadMode = updated.openlistDownloadMode
            successMessage = "OpenList settings saved."
            AppHaptics.success()
        } catch {
            AppHaptics.error()
            errorMessage = error.localizedDescription
        }
    }
}
