import SwiftUI

struct JellyfinSettingsView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let store: AdminSettingsStore

    @State private var jellyfinEnabled: Bool = false
    @State private var jellyfinUrl: String = ""
    @State private var apiKeyInput: String = ""
    @State private var clearApiKey: Bool = false
    @State private var excludedLibraryIds: [String] = []
    @State private var excludedTags: [String] = []
    @State private var newTagInput: String = ""
    @State private var libraryRoots: [LibraryRootDraft] = []
    @State private var autoSlugLocalIDs: Set<UUID> = []
    @State private var detectedRoots: [MediaRootInfo] = []
    @State private var hasHydrated: Bool = false

    @State private var libraries: [JellyfinLibraryDTO] = []
    @State private var hasLoadedLibraries: Bool = false
    @State private var isLoadingLibraries: Bool = false
    @State private var librariesError: String?

    @State private var isTesting: Bool = false
    @State private var testError: String?
    @State private var testResult: JellyfinTestResult?

    @State private var showingClearKeyConfirmation: Bool = false
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?

    private var hasConfiguredApiKey: Bool {
        store.settings?.hasJellyfinApiKey ?? false
    }

    private var unmatchedExcludedLibraryIds: [String] {
        let fetchedIds = Set(libraries.map(\.id))
        return excludedLibraryIds.filter { !fetchedIds.contains($0) }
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

                connectionCard
                if let testError {
                    statusBanner(message: testError, isError: true)
                        .accessibilityIdentifier("admin.settings.jellyfin.testErrorBanner")
                }
                if let testResult {
                    testResultCard(testResult)
                }
                availabilityVisibilityCard
                detectedMountsCard
                libraryRootsCard

                if let errorMessage {
                    statusBanner(message: errorMessage, isError: true)
                        .accessibilityIdentifier("admin.settings.jellyfin.saveErrorBanner")
                }

                Button {
                    Task { await save() }
                } label: {
                    Text(isSaving ? "Saving…" : "Save Jellyfin & Library Settings")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .disabled(isSaving)
                .accessibilityIdentifier("admin.settings.jellyfin.saveButton")
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Jellyfin & Libraries")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            hydrateIfNeeded()
        }
        .task {
            await loadDetectedRoots()
        }
        .alert("Clear Stored Jellyfin API Key?", isPresented: $showingClearKeyConfirmation) {
            Button("Clear on Save", role: .destructive) {
                apiKeyInput = ""
                clearApiKey = true
                testResult = nil
                testError = nil
                librariesError = nil
            }
            Button("Cancel", role: .cancel) {
                clearApiKey = false
            }
        } message: {
            Text("Saving will remove the stored Jellyfin API key.")
        }
    }

    private var connectionCard: some View {
        EditorialCardContainer(
            title: "Jellyfin Connection",
            trailing: hasConfiguredApiKey ? "Key Stored" : "No Key",
            footer: "API keys are write-only and never returned by the server. Leave blank to keep your existing key."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Enable Jellyfin Integration", isOn: $jellyfinEnabled)
                    .tint(Color.watchAccent)
                    .accessibilityIdentifier("admin.settings.jellyfin.enabledToggle")

                TextField("http://192.168.1.10:8096", text: $jellyfinUrl)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .padding(12)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("admin.settings.jellyfin.urlField")
                    .onChange(of: jellyfinUrl) { _, _ in
                        testResult = nil
                        testError = nil
                        librariesError = nil
                        errorMessage = nil
                    }

                SecureField(
                    hasConfiguredApiKey
                        ? "Replace API key (leave blank to keep)"
                        : "Jellyfin API key",
                    text: $apiKeyInput
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(clearApiKey)
                .padding(12)
                .editorialInsetSubCard()
                .accessibilityIdentifier("admin.settings.jellyfin.apiKeyField")
                .onChange(of: apiKeyInput) { _, newValue in
                    if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        clearApiKey = false
                    }
                    testResult = nil
                    testError = nil
                    librariesError = nil
                    errorMessage = nil
                }

                if hasConfiguredApiKey {
                    Toggle(isOn: Binding(
                        get: { clearApiKey },
                        set: { nextValue in
                            if nextValue {
                                showingClearKeyConfirmation = true
                            } else {
                                clearApiKey = false
                                testResult = nil
                                testError = nil
                                librariesError = nil
                            }
                        }
                    )) {
                        Text("Clear stored API key on save")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(clearApiKey ? .red : .secondary)
                    }
                    .tint(.red)
                    .accessibilityIdentifier("admin.settings.jellyfin.clearKeyToggle")
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await runJellyfinTest() }
                    } label: {
                        Text(isTesting ? "Testing…" : "Test Jellyfin")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registryOutline)
                    .disabled(isTesting || isSaving)
                    .accessibilityIdentifier("admin.settings.jellyfin.testButton")

                    Button {
                        Task { await fetchLibraries() }
                    } label: {
                        Text(isLoadingLibraries ? "Loading…" : "Fetch Libraries")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registryOutline)
                    .disabled(isLoadingLibraries || isSaving)
                    .accessibilityIdentifier("admin.settings.jellyfin.fetchLibrariesButton")
                }
            }
        }
    }

    private func testResultCard(_ result: JellyfinTestResult) -> some View {
        EditorialCardContainer(title: result.ok ? "Jellyfin Connected" : "Jellyfin Test Failed") {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: result.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(result.ok ? .green : .red)
                if result.ok {
                    Text("\(result.serverName ?? "Jellyfin") \(result.version.map { "v\($0)" } ?? "")")
                        .font(.subheadline.weight(.semibold))
                } else {
                    Text(result.error ?? "Unable to connect to Jellyfin.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .editorialInsetSubCard(highlighted: result.ok)
        }
        .accessibilityIdentifier("admin.settings.jellyfin.testResult")
    }

    private var availabilityVisibilityCard: some View {
        EditorialCardContainer(
            title: "Availability Visibility",
            footer: "Items in excluded libraries or carrying excluded tags are hidden from \"In Library\" badges."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let librariesError {
                    Text(librariesError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if hasLoadedLibraries && libraries.isEmpty {
                    Text("No Jellyfin libraries were returned by the server.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.jellyfin.emptyLibraries")
                } else if !libraries.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Excluded Libraries")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)

                        ForEach(libraries) { lib in
                            let isExcluded = excludedLibraryIds.contains(lib.id)
                            Button {
                                AppHaptics.selection()
                                if isExcluded {
                                    excludedLibraryIds.removeAll { $0 == lib.id }
                                } else {
                                    excludedLibraryIds = SettingsPayloadBuilder.normalizeExcludedLibraryIds(excludedLibraryIds + [lib.id])
                                }
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: isExcluded ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(isExcluded ? Color.watchAccent : .secondary)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(lib.name)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                            if let type = lib.collectionType, !type.isEmpty {
                                                Text(type)
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1)
                                                    .background(Color.primary.opacity(0.08), in: Capsule())
                                            }
                                        }
                                        if !lib.locations.isEmpty {
                                            Text(lib.locations.joined(separator: ", "))
                                                .font(.caption2)
                                                .monospaced()
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                        Text("ID: \(lib.id)")
                                            .font(.caption2)
                                            .monospaced()
                                            .foregroundStyle(.secondary.opacity(0.85))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(10)
                                .editorialInsetSubCard(highlighted: isExcluded)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("admin.settings.jellyfin.library.\(lib.id)")
                        }
                    }
                }

                if !unmatchedExcludedLibraryIds.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Saved Excluded Library IDs")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(unmatchedExcludedLibraryIds, id: \.self) { libId in
                                    removableChip(label: libId) {
                                        excludedLibraryIds.removeAll { $0 == libId }
                                    }
                                }
                            }
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Excluded Tags")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        TextField("Add tags (comma-separated)", text: $newTagInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(10)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.settings.jellyfin.tagInput")
                            .onSubmit {
                                flushExcludedTagInput()
                            }

                        Button("Add") {
                            flushExcludedTagInput()
                        }
                        .buttonStyle(.registryOutline)
                        .disabled(newTagInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("admin.settings.jellyfin.addTagButton")
                    }

                    if !excludedTags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(excludedTags, id: \.self) { tag in
                                    removableChip(label: tag) {
                                        excludedTags.removeAll { $0 == tag }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var detectedMountsCard: some View {
        EditorialCardContainer(
            title: "Detected Container Mounts",
            trailing: "\(detectedRoots.count)",
            footer: "Reported from MEDIA_ROOTS in your server container. Tap Use to create a preset."
        ) {
            if detectedRoots.isEmpty {
                Text("No media mount paths reported by the server.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .editorialInsetSubCard()
            } else {
                VStack(spacing: 8) {
                    ForEach(detectedRoots) { root in
                        let alreadyAdded = libraryRoots.contains {
                            $0.containerPath.trimmingCharacters(in: .whitespacesAndNewlines) == root.path
                        }
                        let statusLabel = (root.exists && root.writable)
                            ? "WRITABLE"
                            : (root.exists ? "READ-ONLY" : "MISSING")
                        let statusTint: Color = (root.exists && root.writable) ? .green : .orange

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(root.path)
                                    .font(.caption.weight(.semibold))
                                    .monospaced()
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Text(statusLabel)
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(statusTint)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2)
                                    .background(statusTint.opacity(0.14), in: Capsule())
                            }

                            Spacer(minLength: 8)

                            Button(alreadyAdded ? "Added" : "Use") {
                                AppHaptics.selection()
                                let existingIds = libraryRoots.map(\.id)
                                let draft = SettingsPayloadBuilder.makeDetectedRootDraft(
                                    from: root,
                                    existingIds: existingIds
                                )
                                libraryRoots.append(draft)
                                errorMessage = nil
                            }
                            .buttonStyle(.registryOutline)
                            .controlSize(.small)
                            .disabled(alreadyAdded)
                            .accessibilityIdentifier("admin.settings.jellyfin.useMount.\(root.path)")
                        }
                        .padding(10)
                        .editorialInsetSubCard()
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.settings.jellyfin.detectedMountsCard")
    }

    private var libraryRootsCard: some View {
        EditorialCardContainer(
            title: "Library Root Presets",
            trailing: "\(libraryRoots.count)",
            footer: "Maps container download paths to Jellyfin server paths for targeted library refreshes."
        ) {
            VStack(spacing: 10) {
                if libraryRoots.isEmpty {
                    Text("No library root presets configured.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .editorialInsetSubCard()
                } else {
                    ForEach($libraryRoots) { $root in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("Label (e.g. Movies)", text: $root.label)
                                    .font(.subheadline.weight(.semibold))
                                    .onChange(of: root.label) { _, newValue in
                                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if autoSlugLocalIDs.contains(root.localID) || root.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                            autoSlugLocalIDs.insert(root.localID)
                                            let existing = libraryRoots.filter { $0.localID != root.localID }.map(\.id)
                                            let source = trimmed.isEmpty
                                                ? root.containerPath.split(separator: "/").last.map(String.init) ?? ""
                                                : trimmed
                                            root.id = source.isEmpty
                                                ? ""
                                                : SettingsPayloadBuilder.slugifyRootId(source, existingIds: existing)
                                        }
                                    }
                                Button(role: .destructive) {
                                    autoSlugLocalIDs.remove(root.localID)
                                    libraryRoots.removeAll { $0.localID == root.localID }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                            }

                            TextField(
                                "Slug ID (e.g. movies)",
                                text: Binding(
                                    get: { root.id },
                                    set: { manualID in
                                        root.id = manualID
                                        if manualID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                            autoSlugLocalIDs.insert(root.localID)
                                        } else {
                                            autoSlugLocalIDs.remove(root.localID)
                                        }
                                    }
                                )
                            )
                            .font(.caption)
                            .monospaced()
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(8)
                            .background(Color.watchCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                            TextField("Container path (e.g. /media/movies)", text: $root.containerPath)
                                .font(.caption)
                                .monospaced()
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(8)
                                .background(Color.watchCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .onChange(of: root.containerPath) { _, newPath in
                                    let labelTrimmed = root.label.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if labelTrimmed.isEmpty && (autoSlugLocalIDs.contains(root.localID) || root.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                                        autoSlugLocalIDs.insert(root.localID)
                                        let segment = newPath.split(separator: "/").last.map(String.init) ?? ""
                                        let existing = libraryRoots.filter { $0.localID != root.localID }.map(\.id)
                                        root.id = segment.isEmpty
                                            ? ""
                                            : SettingsPayloadBuilder.slugifyRootId(segment, existingIds: existing)
                                    }
                                }

                            TextField("Jellyfin path (optional, e.g. /data/movies)", text: $root.jellyfinPath)
                                .font(.caption)
                                .monospaced()
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(8)
                                .background(Color.watchCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .padding(10)
                        .editorialInsetSubCard()
                    }
                }

                Button {
                    AppHaptics.selection()
                    let newRoot = LibraryRootDraft(
                        id: "",
                        label: "",
                        containerPath: "",
                        jellyfinPath: ""
                    )
                    autoSlugLocalIDs.insert(newRoot.localID)
                    libraryRoots.append(newRoot)
                } label: {
                    Label("Add Library Root", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .accessibilityIdentifier("admin.settings.jellyfin.addRootButton")
            }
        }
    }

    private func removableChip(label: String, onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Color.watchAccent)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.watchAccent.opacity(0.14), in: Capsule())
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
        jellyfinEnabled = settings.jellyfinEnabled
        jellyfinUrl = settings.jellyfinUrl ?? ""
        apiKeyInput = ""
        clearApiKey = false
        excludedLibraryIds = settings.jellyfinExcludedLibraryIds
        excludedTags = settings.jellyfinExcludedTags
        libraryRoots = settings.libraryRoots.map {
            LibraryRootDraft(
                id: $0.id,
                label: $0.label,
                containerPath: $0.containerPath,
                jellyfinPath: $0.jellyfinPath ?? ""
            )
        }
    }

    private func flushExcludedTagInput() {
        let parsed = SettingsPayloadBuilder.parseExcludedTagInput(newTagInput)
        if !parsed.isEmpty {
            excludedTags = SettingsPayloadBuilder.normalizeExcludedTags(excludedTags + parsed)
        }
        newTagInput = ""
    }

    private func loadDetectedRoots() async {
        guard let token = session.activeToken else { return }
        if let res = try? await session.apiClient.fetchMediaRoots(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id
        ) {
            detectedRoots = res.roots
        }
    }

    private func runJellyfinTest() async {
        testError = nil
        errorMessage = nil
        successMessage = nil
        let trimmedUrl = jellyfinUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedUrl.isEmpty && !SettingsPayloadBuilder.isValidHTTPURL(trimmedUrl) {
            testError = "Jellyfin URL must be a valid http:// or https:// address."
            return
        }
        guard let token = session.activeToken else { return }

        isTesting = true
        defer { isTesting = false }

        do {
            let payload = SettingsPayloadBuilder.buildTestJellyfinPayload(
                jellyfinUrl: trimmedUrl,
                candidateApiKey: clearApiKey ? "" : apiKeyInput
            )
            testResult = try await session.apiClient.testJellyfin(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: payload
            )
            if testResult?.ok == true { AppHaptics.success() } else { AppHaptics.warning() }
        } catch {
            testError = error.localizedDescription
        }
    }

    private func fetchLibraries() async {
        librariesError = nil
        guard let token = session.activeToken else { return }
        isLoadingLibraries = true
        defer { isLoadingLibraries = false }

        let candidate = SettingsPayloadBuilder.buildTestJellyfinPayload(
            jellyfinUrl: jellyfinUrl,
            candidateApiKey: clearApiKey ? "" : apiKeyInput
        )
        do {
            let response = try await session.apiClient.fetchJellyfinLibraries(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                candidate: candidate.isEmpty ? nil : candidate
            )
            libraries = response.libraries
            hasLoadedLibraries = true
            AppHaptics.selection()
        } catch {
            librariesError = error.localizedDescription
        }
    }

    private func save() async {
        errorMessage = nil
        successMessage = nil

        if !newTagInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            flushExcludedTagInput()
        }

        // Auto-slugify any library root whose ID is still blank while label or path is populated
        for idx in libraryRoots.indices {
            if libraryRoots[idx].id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let labelTrimmed = libraryRoots[idx].label.trimmingCharacters(in: .whitespacesAndNewlines)
                let pathSegment = libraryRoots[idx].containerPath.split(separator: "/").last.map(String.init) ?? ""
                let source = labelTrimmed.isEmpty ? pathSegment : labelTrimmed
                if !source.isEmpty {
                    let otherIDs = libraryRoots.enumerated().compactMap { $0.offset == idx ? nil : $0.element.id }
                    libraryRoots[idx].id = SettingsPayloadBuilder.slugifyRootId(source, existingIds: otherIDs)
                }
            }
        }

        let trimmedUrl = jellyfinUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedUrl.isEmpty && !SettingsPayloadBuilder.isValidHTTPURL(trimmedUrl) {
            errorMessage = "Jellyfin URL must be a valid http:// or https:// address."
            return
        }
        if !clearApiKey && apiKeyInput.count > SettingsPayloadBuilder.maxSecretLength {
            errorMessage = "Jellyfin API key must be at most \(SettingsPayloadBuilder.maxSecretLength) characters."
            return
        }
        if let rootsError = SettingsPayloadBuilder.validateLibraryRoots(libraryRoots) {
            errorMessage = rootsError
            return
        }
        guard let token = session.activeToken else { return }

        isSaving = true
        defer { isSaving = false }

        let payload = SettingsPayloadBuilder.buildJellyfinUpdatePayload(
            JellyfinDraft(
                jellyfinEnabled: jellyfinEnabled,
                jellyfinUrl: jellyfinUrl,
                apiKeyInput: apiKeyInput,
                clearApiKey: clearApiKey,
                jellyfinExcludedLibraryIds: excludedLibraryIds,
                jellyfinExcludedTags: excludedTags,
                libraryRoots: libraryRoots
            )
        )

        do {
            let updated = try await store.save(
                apiClient: session.apiClient,
                server: server,
                token: token,
                payload: payload
            )
            apiKeyInput = ""
            clearApiKey = false
            jellyfinEnabled = updated.jellyfinEnabled
            jellyfinUrl = updated.jellyfinUrl ?? ""
            excludedLibraryIds = updated.jellyfinExcludedLibraryIds
            excludedTags = updated.jellyfinExcludedTags
            libraryRoots = updated.libraryRoots.map {
                LibraryRootDraft(
                    id: $0.id,
                    label: $0.label,
                    containerPath: $0.containerPath,
                    jellyfinPath: $0.jellyfinPath ?? ""
                )
            }
            autoSlugLocalIDs = []
            successMessage = "Jellyfin and library settings saved."
            AppHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
