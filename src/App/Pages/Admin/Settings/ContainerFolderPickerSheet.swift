import SwiftUI

struct ContainerFolderPickerSheet: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let server: ServerProfile
    let initialPath: String?
    let browseFilesystemAllowed: Bool
    let detectedRoots: [MediaRootInfo]
    let onSelect: (String) -> Void

    @State private var browseResult: BrowseMediaResult?
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var browseSeq: Int = 0

    private var activeScope: String? {
        browseFilesystemAllowed ? "filesystem" : nil
    }

    private var canConfirmSelection: Bool {
        guard !isLoading, let path = browseResult?.path else { return false }
        return SettingsPayloadBuilder.canSelectLibraryRootPath(path)
    }

    private var quickJumpPaths: [(label: String, path: String)] {
        var seen = Set<String>()
        var choices: [(label: String, path: String)] = []
        if browseFilesystemAllowed {
            seen.insert("/")
            choices.append((label: "/", path: "/"))
        }
        for root in detectedRoots where !seen.contains(root.path) {
            seen.insert(root.path)
            choices.append((label: root.path, path: root.path))
        }
        return choices
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if !quickJumpPaths.isEmpty {
                        quickJumpCard
                    }

                    directoryBrowserCard
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Browse Container Folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Select Folder") {
                        guard let path = browseResult?.path,
                              SettingsPayloadBuilder.canSelectLibraryRootPath(path) else { return }
                        AppHaptics.success()
                        onSelect(path)
                        dismiss()
                    }
                    .disabled(!canConfirmSelection)
                    .accessibilityIdentifier("containerFolderPicker.confirmButton")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("containerFolderPicker.root")
            .task {
                await initialize()
            }
        }
        .tint(Color.watchAccent)
    }

    // MARK: - Cards

    private var quickJumpCard: some View {
        EditorialCardContainer(title: browseFilesystemAllowed ? "Quick Jump" : "Media Roots") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickJumpPaths, id: \.path) { choice in
                        EditorialFilterChip(
                            title: choice.label,
                            systemImage: choice.path == "/" ? "internaldrive.fill" : "externaldrive.fill",
                            isSelected: browseResult?.path == choice.path
                        ) {
                            AppHaptics.selection()
                            Task { await browse(path: choice.path) }
                        }
                        .accessibilityIdentifier("containerFolderPicker.rootChip.\(choice.path)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var directoryBrowserCard: some View {
        EditorialCardContainer(
            title: "Folders",
            footer: browseFilesystemAllowed
                ? "Browsing container directories. System directories and / cannot be selected as a library root."
                : "Confined to configured MEDIA_ROOTS directories."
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
                                        .background(Color.watchPaper, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("containerFolderPicker.crumb.\(crumb.path)")
                            }
                        }
                    }

                    if !SettingsPayloadBuilder.canSelectLibraryRootPath(current.path) {
                        Text("Open a mounted folder before tapping Select Folder.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("containerFolderPicker.rootSelectionHint")
                    }
                }

                if let errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        InlineStatusBanner(message: errorMessage, style: .error)
                        Button(browseFilesystemAllowed ? "Return to /" : "Retry") {
                            let fallback = browseFilesystemAllowed
                                ? "/"
                                : (detectedRoots.first(where: { $0.exists })?.path ?? detectedRoots.first?.path)
                            Task { await browse(path: fallback) }
                        }
                        .buttonStyle(.registryOutline)
                        .controlSize(.small)
                    }
                }

                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(Color.watchAccent)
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
                                .editorialInsetSubCard()
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("containerFolderPicker.parentButton")
                        }

                        if current.visibleDirectories.isEmpty {
                            Text(
                                SettingsPayloadBuilder.canSelectLibraryRootPath(current.path)
                                    ? "No subdirectories here. Tap Select Folder to use this directory."
                                    : "No browsable directories found here."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .editorialInsetSubCard()
                        } else {
                            ForEach(current.visibleDirectories) { dir in
                                Button {
                                    AppHaptics.selection()
                                    Task { await browse(path: dir.path) }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "folder.fill")
                                            .foregroundStyle(Color.watchAccent)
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
                                    .editorialInsetSubCard()
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("containerFolderPicker.dir.\(dir.name)")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func initialize() async {
        let trimmedInitial = initialPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedInitial.isEmpty {
            if await tryBrowse(path: trimmedInitial) {
                return
            }
        }

        let fallbackPath: String? = browseFilesystemAllowed
            ? "/"
            : (detectedRoots.first(where: { $0.exists })?.path ?? detectedRoots.first?.path)
        await browse(path: fallbackPath)
    }

    private func tryBrowse(path: String) async -> Bool {
        guard let token = session.activeToken else { return false }
        browseSeq += 1
        let seq = browseSeq
        isLoading = true
        errorMessage = nil

        do {
            let result = try await session.apiClient.browseMediaDirectory(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                path: path,
                scope: activeScope
            )
            guard seq == browseSeq else { return true }
            browseResult = result
            isLoading = false
            return true
        } catch {
            guard seq == browseSeq else { return true }
            return false
        }
    }

    private func browse(path: String?) async {
        guard let token = session.activeToken else {
            isLoading = false
            errorMessage = "Authentication required."
            return
        }
        browseSeq += 1
        let seq = browseSeq
        isLoading = true
        errorMessage = nil

        do {
            let result = try await session.apiClient.browseMediaDirectory(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                path: path,
                scope: activeScope
            )
            guard seq == browseSeq else { return }
            browseResult = result
            isLoading = false
        } catch {
            guard seq == browseSeq else { return }
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }
}
