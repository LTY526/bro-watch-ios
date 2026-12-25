import SwiftUI

struct StreamAddonSettingsView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let store: AdminSettingsStore

    @State private var manifestUrlInput: String = ""
    @State private var clearManifestUrl: Bool = false
    @State private var cachedOnlyDefault: Bool = true
    @State private var hasHydrated: Bool = false

    @State private var showingClearConfirmation: Bool = false
    @State private var isSaving: Bool = false
    @State private var isTesting: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var testResult: ManifestTestResult?

    private var hasConfiguredManifest: Bool {
        store.settings?.hasAIOStreamsUrl ?? false
    }

    private var canTestManifest: Bool {
        let trimmed = manifestUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty || (hasConfiguredManifest && !clearManifestUrl)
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
                    title: "AIOStreams Manifest",
                    trailing: hasConfiguredManifest ? "Configured" : "Not Set",
                    footer: "Stored manifest URLs are write-only and never returned by the server. Leave the field blank to keep the existing secret."
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        if hasConfiguredManifest {
                            HStack(spacing: 8) {
                                Image(systemName: "lock.shield.fill")
                                    .foregroundStyle(Color.watchAccent)
                                Text(store.settings?.aiostreamsHostHint ?? "Hidden host")
                                    .font(.caption.weight(.semibold))
                                    .monospaced()
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("WRITE-ONLY")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.watchAccent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.watchAccent.opacity(0.14), in: Capsule())
                            }
                            .padding(10)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.settings.addon.hostHintBadge")
                        }

                        SecureField(
                            hasConfiguredManifest
                                ? "Replace manifest URL (leave blank to keep)"
                                : "https://addon.example.com/manifest.json",
                            text: $manifestUrlInput
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(clearManifestUrl)
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.addon.manifestField")
                        .onChange(of: manifestUrlInput) { _, newValue in
                            if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                clearManifestUrl = false
                            }
                            testResult = nil
                            errorMessage = nil
                        }

                        if hasConfiguredManifest {
                            Toggle(isOn: Binding(
                                get: { clearManifestUrl },
                                set: { nextValue in
                                    if nextValue {
                                        showingClearConfirmation = true
                                    } else {
                                        clearManifestUrl = false
                                        testResult = nil
                                    }
                                }
                            )) {
                                Text("Clear stored manifest URL on save")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(clearManifestUrl ? .red : .secondary)
                            }
                            .tint(.red)
                            .accessibilityIdentifier("admin.settings.addon.clearToggle")
                        }

                        Toggle("Cached-only filter default", isOn: $cachedOnlyDefault)
                            .tint(Color.watchAccent)
                            .accessibilityIdentifier("admin.settings.addon.cachedOnlyToggle")
                    }
                }

                if let testResult {
                    testResultCard(testResult)
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await runManifestTest() }
                    } label: {
                        Text(isTesting ? "Testing…" : "Test Manifest")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registryOutline)
                    .disabled(isTesting || isSaving || !canTestManifest)
                    .accessibilityIdentifier("admin.settings.addon.testButton")

                    Button {
                        Task { await save() }
                    } label: {
                        Text(isSaving ? "Saving…" : "Save")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .disabled(isSaving || isTesting)
                    .accessibilityIdentifier("admin.settings.addon.saveButton")
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Stream Addon")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            hydrateIfNeeded()
        }
        .alert("Clear Stored Manifest URL?", isPresented: $showingClearConfirmation) {
            Button("Clear on Save", role: .destructive) {
                manifestUrlInput = ""
                clearManifestUrl = true
                testResult = nil
            }
            Button("Cancel", role: .cancel) {
                clearManifestUrl = false
            }
        } message: {
            Text("Saving will remove the configured AIOStreams manifest URL until you enter a new one.")
        }
    }

    private func hydrateIfNeeded() {
        guard !hasHydrated, let settings = store.settings else { return }
        hasHydrated = true
        manifestUrlInput = ""
        clearManifestUrl = false
        cachedOnlyDefault = settings.cachedOnlyDefault
    }

    private func testResultCard(_ result: ManifestTestResult) -> some View {
        EditorialCardContainer(title: result.ok ? "Manifest Verified" : "Manifest Test Failed") {
            VStack(alignment: .leading, spacing: 6) {
                if result.ok {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(result.addonName ?? "Stream Addon")
                            .font(.subheadline.weight(.semibold))
                        if let version = result.version, !version.isEmpty {
                            Text("v\(version)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let host = result.hostHint, !host.isEmpty {
                        Text("Host: \(host)")
                            .font(.caption)
                            .monospaced()
                            .foregroundStyle(.secondary)
                    }
                    if let resources = result.resources, !resources.isEmpty {
                        Text("Resources: \(resources.joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                        Text(result.error ?? "Unable to verify manifest.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .editorialInsetSubCard(highlighted: result.ok)
        }
        .accessibilityIdentifier("admin.settings.addon.testResult")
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

    private func runManifestTest() async {
        errorMessage = nil
        successMessage = nil
        let trimmed = manifestUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && !SettingsPayloadBuilder.isValidHTTPURL(trimmed) {
            errorMessage = "Manifest URL must be a valid http:// or https:// address."
            return
        }
        guard let token = session.activeToken else { return }

        isTesting = true
        defer { isTesting = false }

        do {
            let payload = SettingsPayloadBuilder.buildTestManifestPayload(clearManifestUrl ? "" : trimmed)
            testResult = try await session.apiClient.testAIOStreamsManifest(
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
            errorMessage = error.localizedDescription
        }
    }

    private func save() async {
        errorMessage = nil
        successMessage = nil
        let trimmed = manifestUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clearManifestUrl && !trimmed.isEmpty && !SettingsPayloadBuilder.isValidHTTPURL(trimmed) {
            errorMessage = "Manifest URL must be a valid http:// or https:// address."
            return
        }
        guard let token = session.activeToken else { return }

        isSaving = true
        defer { isSaving = false }

        let payload = SettingsPayloadBuilder.buildStreamAddonUpdatePayload(
            StreamAddonDraft(
                manifestUrlInput: manifestUrlInput,
                clearManifestUrl: clearManifestUrl,
                cachedOnlyDefault: cachedOnlyDefault
            )
        )

        do {
            let updated = try await store.save(
                apiClient: session.apiClient,
                server: server,
                token: token,
                payload: payload
            )
            manifestUrlInput = ""
            clearManifestUrl = false
            cachedOnlyDefault = updated.cachedOnlyDefault
            successMessage = "Stream Addon settings saved."
            AppHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
