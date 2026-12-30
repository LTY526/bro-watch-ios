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
    private enum FolderPickerTarget: Identifiable, Equatable {
        case newRoot
        case existingRoot(localID: UUID, initialPath: String)

        var id: String {
            switch self {
            case .newRoot: "new"
            case .existingRoot(let localID, _): localID.uuidString
            }
        }

        var initialPath: String? {
            switch self {
            case .newRoot: nil
            case .existingRoot(_, let path): path
            }
        }
    }

    @State private var libraryRoots: [LibraryRootDraft] = []
    @State private var autoSlugLocalIDs: Set<UUID> = []
    @State private var detectedRoots: [MediaRootInfo] = []
    @State private var rootsMode: String? = nil
    @State private var browseFilesystemAllowed: Bool = false
    @State private var folderPickerTarget: FolderPickerTarget? = nil
    @State private var hasHydrated: Bool = false

    @State private var libraries: [JellyfinLibraryDTO] = []
    @State private var hasLoadedLibraries: Bool = false
    @State private var isLoadingLibraries: Bool = false
    @State private var librariesError: String?

    @State private var isTesting: Bool = false
    @State private var isRefreshingLibrary: Bool = false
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

    private var isDynamicRootsMode: Bool {
        rootsMode == "dynamic"
    }

    private var canBrowseFolders: Bool {
        browseFilesystemAllowed || !detectedRoots.isEmpty
    }

    private var canRefreshLibrary: Bool {
        !jellyfinUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(store.settings?.jellyfinUrl?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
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
                        .accessibilityIdentifier("admin.settings.jellyfin.saveErrorBanner")
                    }
                    if let successMessage {
                        BroInlineStatusBanner(
                            message: successMessage,
                            style: .success,
                            onDismiss: { self.successMessage = nil }
                        )
                    }

                    connectionCard
                    if let testError {
                        BroInlineStatusBanner(
                            message: testError,
                            style: .error,
                            onDismiss: { self.testError = nil }
                        )
                        .accessibilityIdentifier("admin.settings.jellyfin.testErrorBanner")
                    }
                    if let testResult {
                        testResultCard(testResult)
                    }
                    availabilityVisibilityCard
                    detectedMountsCard
                    libraryRootsCard
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, BroLayoutMetrics.sectionSpacing)
                .id("jellyfin.top")
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: errorMessage) { _, next in
                if next != nil {
                    withAnimation { proxy.scrollTo("jellyfin.top", anchor: .top) }
                }
            }
            .onChange(of: successMessage) { _, next in
                if next != nil {
                    withAnimation { proxy.scrollTo("jellyfin.top", anchor: .top) }
                }
            }
        }
        .background(BroColor.paper.ignoresSafeArea())
        .navigationTitle("Jellyfin & Libraries")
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
                            Label("Save Jellyfin & Library Settings", systemImage: "checkmark.circle.fill")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bro)
                .controlSize(.large)
                .disabled(isSaving)
                .accessibilityIdentifier("admin.settings.jellyfin.saveButton")
            }
        }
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
        .sheet(item: $folderPickerTarget) { target in
            ContainerFolderPickerSheet(
                server: server,
                initialPath: target.initialPath,
                browseFilesystemAllowed: browseFilesystemAllowed,
                detectedRoots: detectedRoots
            ) { selectedPath in
                handlePickedFolder(selectedPath, for: target)
            }
        }
    }

    private var connectionCard: some View {
        BroCardContainer(
            title: "Jellyfin Connection",
            trailing: hasConfiguredApiKey ? "Key Stored" : "No Key",
            footer: "API keys are write-only and never returned by the server. Leave blank to keep your existing key."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Enable Jellyfin Integration", isOn: $jellyfinEnabled)
                    .font(.subheadline.weight(.medium))
                    .tint(BroColor.accent)
                    .accessibilityIdentifier("admin.settings.jellyfin.enabledToggle")

                VStack(alignment: .leading, spacing: 6) {
                    Text("Jellyfin Server URL")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("http://192.168.1.10:8096", text: $jellyfinUrl)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .broInsetSubCard()
                        .accessibilityIdentifier("admin.settings.jellyfin.urlField")
                        .onChange(of: jellyfinUrl) { _, _ in
                            testResult = nil
                            testError = nil
                            librariesError = nil
                            errorMessage = nil
                        }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Jellyfin API Key")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    SecureField(
                        hasConfiguredApiKey
                            ? "Replace API key (leave blank to keep)"
                            : "Jellyfin API key",
                        text: $apiKeyInput
                    )
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(clearApiKey)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .broInsetSubCard()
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
                            .foregroundStyle(clearApiKey ? BroColor.statusNegative : .secondary)
                    }
                    .tint(BroColor.statusNegative)
                    .accessibilityIdentifier("admin.settings.jellyfin.clearKeyToggle")
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await runJellyfinTest() }
                    } label: {
                        Text(isTesting ? "Testing…" : "Test Jellyfin")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.broOutline)
                    .disabled(isTesting || isSaving)
                    .accessibilityIdentifier("admin.settings.jellyfin.testButton")

                    Button {
                        Task { await fetchLibraries() }
                    } label: {
                        Text(isLoadingLibraries ? "Loading…" : "Fetch Libraries")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.broOutline)
                    .disabled(isLoadingLibraries || isSaving)
                    .accessibilityIdentifier("admin.settings.jellyfin.fetchLibrariesButton")
                }

                Button {
                    Task { await refreshJellyfinLibrary() }
                } label: {
                    HStack(spacing: 6) {
                        if isRefreshingLibrary {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(isRefreshingLibrary ? "Refreshing Library…" : "Refresh Library")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broOutline)
                .disabled(isRefreshingLibrary || isSaving || !canRefreshLibrary)
                .accessibilityIdentifier("admin.settings.jellyfin.refreshLibraryButton")
            }
        }
    }

    private func testResultCard(_ result: JellyfinTestResult) -> some View {
        BroCardContainer(title: result.ok ? "Jellyfin Connected" : "Jellyfin Test Failed") {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: result.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(result.ok ? BroColor.statusPositive : BroColor.statusNegative)
                if result.ok {
                    Text("\(result.serverName ?? "Jellyfin") \(result.version.map { "v\($0)" } ?? "")")
                        .font(.subheadline.weight(.semibold))
                } else {
                    Text(result.error ?? "Unable to connect to Jellyfin.")
                        .font(.caption)
                        .foregroundStyle(BroColor.statusNegative)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .broInsetSubCard(highlighted: result.ok)
        }
        .accessibilityIdentifier("admin.settings.jellyfin.testResult")
    }

    private var availabilityVisibilityCard: some View {
        BroCardContainer(
            title: "Availability Visibility",
            footer: "Items in excluded libraries or carrying excluded tags are hidden from \"In Library\" badges."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let librariesError {
                    Text(librariesError)
                        .font(.caption)
                        .foregroundStyle(BroColor.statusNegative)
                }

                if hasLoadedLibraries && libraries.isEmpty {
                    Text("No Jellyfin libraries were returned by the server.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .broInsetSubCard()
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
                                        .foregroundStyle(isExcluded ? BroColor.accent : .secondary)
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
                                                    .background(BroColor.surfaceSubtle, in: Capsule())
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
                                .broInsetSubCard(highlighted: isExcluded)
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
                            .font(.subheadline)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .broInsetSubCard()
                            .accessibilityIdentifier("admin.settings.jellyfin.tagInput")
                            .onSubmit {
                                flushExcludedTagInput()
                            }

                        Button("Add") {
                            flushExcludedTagInput()
                        }
                        .buttonStyle(.broOutline)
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
        BroCardContainer(
            title: "Detected Container Mounts",
            trailing: "\(detectedRoots.count)",
            footer: isDynamicRootsMode
                ? "Active container roots derived from your saved Library Root presets. Use Browse Folder below to pick any mounted directory."
                : "Reported from MEDIA_ROOTS in your server container. Tap Use to create a preset."
        ) {
            if detectedRoots.isEmpty {
                Text(
                    isDynamicRootsMode
                        ? "No library roots saved yet. Use Browse Folder below to pick a mounted container directory."
                        : "No media mount paths reported by the server."
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .broInsetSubCard()
            } else {
                VStack(spacing: 8) {
                    ForEach(detectedRoots) { root in
                        let alreadyAdded = libraryRoots.contains {
                            $0.containerPath.trimmingCharacters(in: .whitespacesAndNewlines) == root.path
                        }
                        let statusLabel = (root.exists && root.writable)
                            ? "WRITABLE"
                            : (root.exists ? "READ-ONLY" : "MISSING")
                        let statusTint: Color = (root.exists && root.writable) ? BroColor.statusPositive : BroColor.statusWarning

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(root.path)
                                    .font(.caption.weight(.semibold))
                                    .monospaced()
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                BroStatusPill(statusLabel, tint: statusTint)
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
                            .buttonStyle(.broOutline)
                            .controlSize(.regular)
                            .disabled(alreadyAdded)
                            .accessibilityIdentifier("admin.settings.jellyfin.useMount.\(root.path)")
                        }
                        .padding(10)
                        .broInsetSubCard()
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.settings.jellyfin.detectedMountsCard")
    }

    private var libraryRootsCard: some View {
        BroCardContainer(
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
                        .broInsetSubCard()
                } else {
                    ForEach($libraryRoots, id: \.localID) { $root in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .bottom, spacing: 8) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Label")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    TextField("Label (e.g. Movies)", text: $root.label)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                        .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                                                .strokeBorder(BroColor.borderStrong, lineWidth: BroBorder.standard)
                                        }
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
                                }

                                Button(role: .destructive) {
                                    autoSlugLocalIDs.remove(root.localID)
                                    libraryRoots.removeAll { $0.localID == root.localID }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(BroColor.statusNegative)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove library root")
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Slug ID")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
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
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                                        .strokeBorder(BroColor.borderStrong, lineWidth: BroBorder.standard)
                                }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Container Path")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 8) {
                                    TextField("Container path (e.g. /media/movies)", text: $root.containerPath)
                                        .font(.caption)
                                        .monospaced()
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                        .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                                                .strokeBorder(BroColor.borderStrong, lineWidth: BroBorder.standard)
                                        }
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

                                    Button {
                                        AppHaptics.selection()
                                        folderPickerTarget = .existingRoot(
                                            localID: root.localID,
                                            initialPath: root.containerPath
                                        )
                                    } label: {
                                        Label("Browse", systemImage: "folder")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.broOutline)
                                    .controlSize(.regular)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .disabled(!canBrowseFolders)
                                    .accessibilityIdentifier(
                                        "admin.settings.jellyfin.browseRoot.\(root.id.isEmpty ? root.localID.uuidString : root.id)"
                                    )
                                }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Jellyfin Path (Optional)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("Jellyfin path (optional, e.g. /data/movies)", text: $root.jellyfinPath)
                                    .font(.caption)
                                    .monospaced()
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(BroColor.card, in: RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: BroRadius.sm, style: .continuous)
                                            .strokeBorder(BroColor.borderStrong, lineWidth: BroBorder.standard)
                                    }
                            }
                        }
                        .padding(10)
                        .broInsetSubCard()
                    }
                }

                VStack(spacing: 8) {
                    Button {
                        AppHaptics.selection()
                        folderPickerTarget = .newRoot
                    } label: {
                        Label("Browse Folder", systemImage: "folder.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.broOutline)
                    .disabled(!canBrowseFolders)
                    .accessibilityIdentifier("admin.settings.jellyfin.browseFolderButton")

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
                    .buttonStyle(.broOutline)
                    .accessibilityIdentifier("admin.settings.jellyfin.addRootButton")
                }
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
        .foregroundStyle(BroColor.accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(BroColor.accent.opacity(0.14), in: Capsule())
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

    private func handlePickedFolder(_ selectedPath: String, for target: FolderPickerTarget) {
        switch target {
        case .newRoot:
            let draft = SettingsPayloadBuilder.makeLibraryRootDraft(
                containerPath: selectedPath,
                existingIds: libraryRoots.map(\.id)
            )
            libraryRoots.append(draft)
            errorMessage = nil

        case .existingRoot(let localID, _):
            guard let idx = libraryRoots.firstIndex(where: { $0.localID == localID }) else { return }
            let otherIDs = libraryRoots.filter { $0.localID != localID }.map(\.id)
            SettingsPayloadBuilder.applyPickedContainerPath(
                selectedPath,
                to: &libraryRoots[idx],
                existingIds: otherIDs,
                allowAutoSlug: autoSlugLocalIDs.contains(localID)
            )
            errorMessage = nil
        }
    }

    private func loadDetectedRoots() async {
        guard let token = session.activeToken else { return }
        if let res = try? await session.apiClient.fetchMediaRoots(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id
        ) {
            detectedRoots = res.roots
            rootsMode = res.mode
            browseFilesystemAllowed = res.canBrowseFilesystem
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

    private func refreshJellyfinLibrary() async {
        errorMessage = nil
        successMessage = nil
        let trimmedUrl = jellyfinUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedUrl.isEmpty && !SettingsPayloadBuilder.isValidHTTPURL(trimmedUrl) {
            errorMessage = "Jellyfin URL must be a valid http:// or https:// address."
            return
        }
        guard let token = session.activeToken else { return }

        isRefreshingLibrary = true
        defer { isRefreshingLibrary = false }

        do {
            let payload = SettingsPayloadBuilder.buildTestJellyfinPayload(
                jellyfinUrl: trimmedUrl,
                candidateApiKey: clearApiKey ? "" : apiKeyInput
            )
            _ = try await session.apiClient.refreshJellyfinLibrary(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: payload
            )
            successMessage = "Jellyfin library refresh triggered."
            AppHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
            AppHaptics.warning()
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
            await loadDetectedRoots()
            successMessage = "Jellyfin and library settings saved."
            AppHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
