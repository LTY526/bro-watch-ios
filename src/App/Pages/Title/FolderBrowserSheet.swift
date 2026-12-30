import SwiftUI

struct FolderDestinationConfig: Equatable, Sendable {
    var destinationDir: String
    var useJellyfinNaming: Bool
    var smartNaming: Bool
    var collisionPolicy: CollisionPolicy
}

struct FolderBrowserSheet: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let server: ServerProfile
    let mediaType: CatalogMediaType
    let imdbId: String
    let title: String
    let year: String?
    let season: Int?
    let episode: Int?
    let episodeTitle: String?
    let originalFilename: String?
    let fileRole: DownloadFileRole?
    let presetRoots: [DownloadLibraryRootPreset]
    let initialConfig: FolderDestinationConfig
    let onApply: (FolderDestinationConfig, PreviewPathResponse?) -> Void

    @State private var roots: [MediaRootInfo] = []
    @State private var browseResult: BrowseMediaResult?
    @State private var lastDestination: LastDestinationInfo?
    @State private var isLoading: Bool = true
    @State private var isCreatingFolder: Bool = false
    @State private var errorMessage: String?

    @State private var newFolderName: String = ""
    @State private var useJellyfinNaming: Bool
    @State private var smartNaming: Bool
    @State private var collisionPolicy: CollisionPolicy
    @State private var pathPreview: PreviewPathResponse?
    @State private var isLoadingPreview: Bool = false
    @State private var previewSeq: Int = 0

    init(
        server: ServerProfile,
        mediaType: CatalogMediaType,
        imdbId: String,
        title: String,
        year: String?,
        season: Int?,
        episode: Int?,
        episodeTitle: String?,
        originalFilename: String?,
        fileRole: DownloadFileRole? = nil,
        presetRoots: [DownloadLibraryRootPreset],
        initialConfig: FolderDestinationConfig,
        onApply: @escaping (FolderDestinationConfig, PreviewPathResponse?) -> Void
    ) {
        self.server = server
        self.mediaType = mediaType
        self.imdbId = imdbId
        self.title = title
        self.year = year
        self.season = season
        self.episode = episode
        self.episodeTitle = episodeTitle
        self.originalFilename = originalFilename
        self.fileRole = fileRole
        self.presetRoots = presetRoots
        self.initialConfig = initialConfig
        self.onApply = onApply
        _useJellyfinNaming = State(initialValue: initialConfig.useJellyfinNaming)
        _smartNaming = State(initialValue: initialConfig.smartNaming)
        _collisionPolicy = State(initialValue: initialConfig.collisionPolicy)
    }

    private var rootChoices: [(label: String, path: String)] {
        var seen = Set<String>()
        var choices: [(label: String, path: String)] = []
        for preset in presetRoots where !seen.contains(preset.containerPath) {
            seen.insert(preset.containerPath)
            choices.append((label: "\(preset.label) (\(preset.containerPath))", path: preset.containerPath))
        }
        for root in roots where !seen.contains(root.path) {
            seen.insert(root.path)
            choices.append((label: root.path, path: root.path))
        }
        return choices
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: BroLayoutMetrics.sectionSpacing) {
                    if let lastDestination {
                        lastDestinationCard(lastDestination)
                    }

                    if !rootChoices.isEmpty {
                        mediaRootsCard
                    }

                    directoryBrowserCard

                    if let current = browseResult {
                        createSubfolderCard(currentPath: current.path)
                    }

                    namingAndCollisionCard

                    pathPreviewCard
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, BroLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(BroColor.paper.ignoresSafeArea())
            .navigationTitle("Destination Folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isCreatingFolder)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use Folder") {
                        guard let current = browseResult else { return }
                        AppHaptics.success()
                        let config = FolderDestinationConfig(
                            destinationDir: current.path,
                            useJellyfinNaming: useJellyfinNaming,
                            smartNaming: smartNaming,
                            collisionPolicy: collisionPolicy
                        )
                        onApply(config, pathPreview)
                        dismiss()
                    }
                    .disabled(browseResult == nil || isCreatingFolder)
                    .accessibilityIdentifier("folderBrowser.confirmButton")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("folderBrowser.root")
            .task {
                await initialize()
            }
        }
        .tint(BroColor.accent)
        .interactiveDismissDisabled(isCreatingFolder)
    }

    // MARK: - Cards

    private func lastDestinationCard(_ remembered: LastDestinationInfo) -> some View {
        BroCardContainer(title: "Last Used Destination") {
            Button {
                AppHaptics.selection()
                useJellyfinNaming = remembered.useJellyfinNaming
                if mediaType == .series, let smart = remembered.smartNaming {
                    smartNaming = smart
                }
                collisionPolicy = .error
                Task { await browse(path: remembered.destinationBaseDir) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(BroColor.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(remembered.destinationBaseDir)
                            .font(.caption.weight(.semibold).monospaced())
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Text(remembered.useJellyfinNaming ? "Jellyfin naming enabled" : "Raw filename naming")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("Use")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(BroColor.accent)
                }
                .padding(10)
                .broInsetSubCard()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("folderBrowser.lastDestinationButton")
        }
    }

    private var mediaRootsCard: some View {
        BroCardContainer(title: "Media Roots") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(rootChoices, id: \.path) { choice in
                        BroFilterChip(
                            title: choice.label,
                            systemImage: "externaldrive.fill",
                            isSelected: browseResult?.mountRoot == choice.path
                        ) {
                            AppHaptics.selection()
                            Task { await browse(path: choice.path) }
                        }
                        .accessibilityIdentifier("folderBrowser.rootChip.\(choice.path)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var directoryBrowserCard: some View {
        BroCardContainer(
            title: "Folders",
            footer: "Confined to mounted media roots · .incomplete staging directories are hidden."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if let current = browseResult {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(Array(current.breadcrumbs.enumerated()), id: \.element.id) { index, crumb in
                                if index > 0 {
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Button {
                                    AppHaptics.selection()
                                    Task { await browse(path: crumb.path) }
                                } label: {
                                    Text(crumb.label)
                                        .font(.caption.monospaced())
                                        .fontWeight(index == current.breadcrumbs.count - 1 ? .bold : .regular)
                                        .foregroundStyle(index == current.breadcrumbs.count - 1 ? .primary : .secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(BroColor.paper, in: RoundedRectangle(cornerRadius: BroRadius.compact, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if let errorMessage {
                    BroInlineStatusBanner(message: errorMessage, style: .error)
                }

                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(BroColor.accent)
                        Text("Loading folders…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                } else if let current = browseResult {
                    VStack(spacing: 6) {
                        if let parentPath = current.parentPath {
                            Button {
                                AppHaptics.selection()
                                Task { await browse(path: parentPath) }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "arrow.up.to.line")
                                        .foregroundStyle(.secondary)
                                    Text(".. (Parent Directory)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(10)
                                .broInsetSubCard()
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("folderBrowser.parentButton")
                        }

                        if current.visibleDirectories.isEmpty {
                            Text("No subdirectories here. Select this folder or create a subfolder below.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .broInsetSubCard()
                        } else {
                            ForEach(current.visibleDirectories) { dir in
                                Button {
                                    AppHaptics.selection()
                                    Task { await browse(path: dir.path) }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "folder.fill")
                                            .foregroundStyle(BroColor.accent)
                                        Text(dir.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(10)
                                    .broInsetSubCard()
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("folderBrowser.dir.\(dir.name)")
                            }
                        }
                    }
                }
            }
        }
    }

    private func createSubfolderCard(currentPath: String) -> some View {
        BroCardContainer(
            title: "New Subfolder",
            footer: "Creates a folder inside \(currentPath)"
        ) {
            HStack(spacing: 8) {
                TextField("Folder name…", text: $newFolderName)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .broInsetSubCard()
                    .accessibilityIdentifier("folderBrowser.newFolderField")

                Button {
                    Task { await createFolder(parentPath: currentPath) }
                } label: {
                    if isCreatingFolder {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Create", systemImage: "folder.badge.plus")
                    }
                }
                .buttonStyle(.broOutline)
                .disabled(isCreatingFolder || newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("folderBrowser.createFolderButton")
            }
        }
    }

    private var namingAndCollisionCard: some View {
        BroCardContainer(title: "Naming & Collision Policy") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Jellyfin Naming", isOn: $useJellyfinNaming)
                    .font(.subheadline.weight(.medium))
                    .tint(BroColor.accent)
                    .accessibilityIdentifier("folderBrowser.jellyfinToggle")
                    .onChange(of: useJellyfinNaming) { _, _ in
                        collisionPolicy = .error
                        Task { await refreshPreview() }
                    }

                if mediaType == .series {
                    Toggle("Smart Naming (Match Existing Series Style)", isOn: $smartNaming)
                        .font(.subheadline.weight(.medium))
                        .tint(BroColor.accent)
                        .accessibilityIdentifier("folderBrowser.smartNamingToggle")
                        .onChange(of: smartNaming) { _, _ in
                            collisionPolicy = .error
                            Task { await refreshPreview() }
                        }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("COLLISION POLICY")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)

                    Picker("Collision Policy", selection: $collisionPolicy) {
                        ForEach(CollisionPolicy.selectableCases, id: \.self) { policy in
                            Text(policy.shortLabel).tag(policy)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("folderBrowser.collisionPicker")
                    .onChange(of: collisionPolicy) { _, _ in
                        Task { await refreshPreview() }
                    }
                }
            }
        }
    }

    private var pathPreviewCard: some View {
        BroCardContainer(
            title: "Destination Path Preview",
            trailing: isLoadingPreview ? "Updating…" : nil
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if let preview = pathPreview {
                    Text(preview.resolvedPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .broInsetSubCard()
                        .accessibilityIdentifier("folderBrowser.previewPath")

                    if let detected = preview.detectedNaming {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.caption)
                                .foregroundStyle(BroColor.statusPositive)
                            Text("Matched existing naming from \(detected.sampleCount) file\(detected.sampleCount == 1 ? "" : "s") (\(detected.sampleFilename)) · \(detected.summary)")
                                .font(.caption)
                                .foregroundStyle(BroColor.statusPositive)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("folderBrowser.detectedNaming")
                    }

                    if preview.collision && collisionPolicy == .error {
                        BroInlineStatusBanner(
                            message: "Destination file already exists. Switch Collision Policy to Suffix or Overwrite, or pick another folder.",
                            style: .warning
                        )
                        .accessibilityIdentifier("folderBrowser.collisionWarning")
                    }
                } else if let current = browseResult {
                    Text(current.path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .broInsetSubCard()
                }
            }
        }
        .accessibilityIdentifier("folderBrowser.previewCard")
    }

    // MARK: - Actions

    private func initialize() async {
        guard let token = session.activeToken else { return }
        isLoading = true
        errorMessage = nil

        let apiClient = session.apiClient
        async let rootsFetch = try? apiClient.fetchMediaRoots(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id
        )
        async let lastDestFetch = try? apiClient.fetchLastDestination(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id,
            mediaType: mediaType,
            imdbId: imdbId
        )

        let (rootsRes, lastDestRes) = await (rootsFetch, lastDestFetch)
        roots = rootsRes?.roots ?? []
        lastDestination = lastDestRes?.lastDestination

        let preferred = initialConfig.destinationDir.trimmingCharacters(in: .whitespacesAndNewlines)
        if !preferred.isEmpty {
            if await tryBrowse(path: preferred) {
                isLoading = false
                return
            }
        }
        if let remembered = lastDestination?.destinationBaseDir, !remembered.isEmpty {
            if remembered != preferred {
                collisionPolicy = .error
            }
            if await tryBrowse(path: remembered) {
                isLoading = false
                return
            }
        }

        let fallbackRoot = roots.first(where: { $0.exists })?.path ?? roots.first?.path
        await browse(path: fallbackRoot)
    }

    private func tryBrowse(path: String) async -> Bool {
        guard let token = session.activeToken else { return false }
        do {
            let result = try await session.apiClient.browseMediaDirectory(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                path: path
            )
            browseResult = result
            errorMessage = nil
            await refreshPreview()
            return true
        } catch {
            return false
        }
    }

    private func browse(path: String?) async {
        guard let token = session.activeToken else { return }
        collisionPolicy = .error
        isLoading = true
        errorMessage = nil
        do {
            let result = try await session.apiClient.browseMediaDirectory(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                path: path
            )
            browseResult = result
            isLoading = false
            await refreshPreview()
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    private func createFolder(parentPath: String) async {
        guard let token = session.activeToken else { return }
        let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !isCreatingFolder else { return }

        isCreatingFolder = true
        errorMessage = nil
        defer { isCreatingFolder = false }

        do {
            let created = try await session.apiClient.createMediaDirectory(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                parentPath: parentPath,
                name: name
            )
            newFolderName = ""
            AppHaptics.success()
            await browse(path: created.path)
        } catch {
            AppHaptics.error()
            errorMessage = error.localizedDescription
        }
    }

    private func refreshPreview() async {
        guard let token = session.activeToken, let baseDir = browseResult?.path, !baseDir.isEmpty else {
            pathPreview = nil
            return
        }
        previewSeq += 1
        let seq = previewSeq
        isLoadingPreview = true
        defer {
            if seq == previewSeq {
                isLoadingPreview = false
            }
        }

        let payload = PreviewPathPayload(
            baseDir: baseDir,
            mediaType: mediaType,
            title: title,
            year: year,
            season: mediaType == .series ? (season ?? 1) : nil,
            episode: mediaType == .series ? (episode ?? 1) : nil,
            episodeTitle: mediaType == .series ? episodeTitle : nil,
            originalFilename: originalFilename,
            extension: SourcePickerUtils.extractFileExtension(originalFilename),
            useJellyfinNaming: useJellyfinNaming,
            smartNaming: mediaType == .series ? smartNaming : false,
            collisionPolicy: collisionPolicy,
            fileRole: fileRole
        )

        do {
            let result = try await session.apiClient.previewDestinationPath(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: payload
            )
            guard seq == previewSeq else { return }
            pathPreview = result
        } catch {
            guard seq == previewSeq else { return }
            pathPreview = nil
        }
    }
}
