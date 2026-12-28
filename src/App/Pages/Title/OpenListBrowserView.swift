import SwiftUI

struct OpenListBrowserView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let provider: FulfillmentProviderDTO
    let onProceedToMapper: ([ExternalSourceCandidate]) -> Void

    @State private var currentPath: String = "/"
    @State private var parentPath: String?
    @State private var entries: [OpenListEntryDTO] = []
    @State private var totalEntries: Int = 0
    @State private var currentPage: Int = 1
    @State private var isLoading: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var errorMessage: String?
    @State private var filterQuery: String = ""
    @State private var selectedByPath: [String: OpenListEntryDTO] = [:]

    @State private var browseSeq: Int = 0
    @State private var loadMoreSeq: Int = 0
    @State private var hasLoadedInitial: Bool = false

    private var isConfigured: Bool {
        provider.enabled && provider.configured
    }

    private var browseEndpoint: String {
        let raw = provider.endpoints.browse?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? "/api/openlist/list" : raw
    }

    private var breadcrumbs: [OpenListBreadcrumb] {
        ExternalFulfillmentUtils.buildOpenListBreadcrumbs(currentPath)
    }

    private var filteredEntries: [OpenListEntryDTO] {
        let query = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return entries }
        return entries.filter { $0.name.lowercased().contains(query) }
    }

    private var fileEntries: [OpenListEntryDTO] {
        filteredEntries.filter { !$0.isDir }
    }

    private var hasMoreEntries: Bool {
        totalEntries > entries.count && !entries.isEmpty
    }

    private var selectedCount: Int {
        selectedByPath.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: EditorialLayoutMetrics.sectionSpacing) {
            if !isConfigured {
                unconfiguredCard
            } else {
                navigationControlsCard
                directoryListingCard
                selectionFooterCard
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("openlistBrowser.root")
        .task(id: isConfigured) {
            if isConfigured && !hasLoadedInitial {
                hasLoadedInitial = true
                await browse(path: "/", refresh: false)
            } else if !isConfigured {
                hasLoadedInitial = false
            }
        }
    }

    // MARK: - Cards

    private var unconfiguredCard: some View {
        EditorialCardContainer(title: "\(provider.displayName) Not Configured") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "cloud.slash")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Enable \(provider.displayName) in Server Settings")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Configure \(provider.displayName) under Admin → Server Settings → Fulfillment Providers to browse remote files.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .editorialInsetSubCard()
            }
        }
        .accessibilityIdentifier("openlistBrowser.unconfiguredCard")
    }

    private var navigationControlsCard: some View {
        EditorialCardContainer(
            title: provider.displayName,
            trailing: selectedCount > 0 ? "\(selectedCount) selected" : "Read-only"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(Array(breadcrumbs.enumerated()), id: \.element.id) { index, crumb in
                                if index > 0 {
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Button {
                                    AppHaptics.selection()
                                    Task { await browse(path: crumb.path, refresh: false) }
                                } label: {
                                    Text(crumb.label)
                                        .font(.caption.monospaced())
                                        .fontWeight(index == breadcrumbs.count - 1 ? .bold : .regular)
                                        .foregroundStyle(index == breadcrumbs.count - 1 ? .primary : .secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 6)
                                        .background(Color.watchPaper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("openlistBrowser.crumb.\(crumb.path)")
                            }
                        }
                    }

                    Button {
                        AppHaptics.selection()
                        Task { await browse(path: currentPath, refresh: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: 36, minHeight: 36)
                    }
                    .buttonStyle(.registryOutline)
                    .controlSize(.small)
                    .disabled(isLoading)
                    .accessibilityLabel("Refresh \(provider.displayName) folder")
                    .accessibilityIdentifier("openlistBrowser.refreshButton")
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    TextField("Filter current folder…", text: $filterQuery)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("openlistBrowser.filterField")
                    if !filterQuery.isEmpty {
                        Button {
                            filterQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .editorialInsetSubCard()

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button("Select Videos") {
                            AppHaptics.selection()
                            selectByRoles([.video])
                        }
                        .buttonStyle(.registryOutline)
                        .controlSize(.small)
                        .disabled(fileEntries.isEmpty)
                        .accessibilityIdentifier("openlistBrowser.selectVideosButton")

                        Button("Videos & Subs") {
                            AppHaptics.selection()
                            selectByRoles([.video, .subtitle])
                        }
                        .buttonStyle(.registryOutline)
                        .controlSize(.small)
                        .disabled(fileEntries.isEmpty)
                        .accessibilityIdentifier("openlistBrowser.selectVideosAndSubsButton")

                        Button("All Files") {
                            AppHaptics.selection()
                            selectAllVisibleFiles()
                        }
                        .buttonStyle(.registryOutline)
                        .controlSize(.small)
                        .disabled(fileEntries.isEmpty)
                        .accessibilityIdentifier("openlistBrowser.selectAllButton")

                        if selectedCount > 0 {
                            Button("Clear (\(selectedCount))") {
                                AppHaptics.selection()
                                selectedByPath = [:]
                            }
                            .buttonStyle(.registryOutline)
                            .controlSize(.small)
                            .accessibilityIdentifier("openlistBrowser.clearSelectionButton")
                        }
                    }
                    .padding(.vertical, 2)
                }

                if let errorMessage {
                    InlineStatusBanner(message: errorMessage, style: .error)
                        .accessibilityIdentifier("openlistBrowser.errorBanner")
                }
            }
        }
    }

    private var directoryListingCard: some View {
        EditorialCardContainer(
            title: "Files & Folders",
            trailing: "\(entries.count) of \(totalEntries)"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if isLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                            .tint(Color.watchAccent)
                        Text("Loading \(provider.displayName) directory…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 16)
                } else {
                    if let parentPath {
                        Button {
                            AppHaptics.selection()
                            Task { await browse(path: parentPath, refresh: false) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.up.to.line")
                                    .foregroundStyle(.secondary)
                                Text(".. (Parent Directory)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(11)
                            .frame(minHeight: 44)
                            .editorialInsetSubCard()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("openlistBrowser.parentButton")
                    }

                    if filteredEntries.isEmpty {
                        Text("No files or folders in this directory.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .editorialInsetSubCard()
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(filteredEntries) { entry in
                                if entry.isDir {
                                    directoryRow(entry)
                                } else {
                                    fileRow(entry)
                                }
                            }
                        }
                    }

                    if hasMoreEntries {
                        Button {
                            Task { await loadMore() }
                        } label: {
                            HStack(spacing: 8) {
                                if isLoadingMore {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text("Loading more…")
                                } else {
                                    Text("Load More (\(entries.count) / \(totalEntries))")
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.registryOutline)
                        .controlSize(.small)
                        .disabled(isLoadingMore || isLoading)
                        .padding(.top, 4)
                        .accessibilityIdentifier("openlistBrowser.loadMoreButton")
                    }
                }
            }
        }
    }

    private func directoryRow(_ entry: OpenListEntryDTO) -> some View {
        Button {
            AppHaptics.selection()
            Task { await browse(path: entry.path, refresh: false) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(Color.watchAccent)
                Text(entry.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(11)
            .frame(minHeight: 44)
            .editorialInsetSubCard()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("openlistBrowser.dir.\(entry.name)")
    }

    private func fileRow(_ entry: OpenListEntryDTO) -> some View {
        let isSelected = selectedByPath[entry.path] != nil
        let roleIcon: String = switch entry.detectedRole {
        case .video: "film"
        case .subtitle: "captions.bubble"
        default: "doc"
        }
        let roleBadge: String = switch entry.detectedRole {
        case .video: "VIDEO"
        case .subtitle: "SUBTITLE"
        default: "EXTRA"
        }
        let roleTint: Color = switch entry.detectedRole {
        case .video: Color.watchAccent
        case .subtitle: .teal
        default: .secondary
        }

        return Button {
            AppHaptics.selection()
            toggleSelection(entry)
        } label: {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.body)
                    .foregroundStyle(isSelected ? Color.watchAccent : .secondary)

                Image(systemName: roleIcon)
                    .font(.subheadline)
                    .foregroundStyle(roleTint)

                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.name)
                        .font(.caption.weight(.semibold).monospaced())
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        if entry.sizeBytes > 0 {
                            Text(WatchFormatting.byteSize(entry.sizeBytes))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if let ext = entry.extension, !ext.isEmpty {
                            Text(ext)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: 4)

                StatusPillBadge(roleBadge, tint: roleTint)
            }
            .padding(11)
            .frame(minHeight: 48)
            .editorialInsetSubCard(highlighted: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("openlistBrowser.file.\(entry.name)")
    }

    private var selectionFooterCard: some View {
        EditorialCardContainer(
            title: "Episode Mapper",
            footer: "\(provider.displayName) stays strictly read-only. Removing rows in the mapper only drops them from this batch."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text(
                    selectedCount > 0
                        ? "\(selectedCount) file\(selectedCount == 1 ? "" : "s") selected across folders."
                        : "Select video, subtitle, or extra files from one or more folders to continue."
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                Button {
                    AppHaptics.selection()
                    let ordered = selectedByPath.values.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                    let candidates = ExternalFulfillmentUtils.buildRemoteBrowserCandidates(
                        entries: ordered,
                        providerID: provider.id
                    )
                    guard !candidates.isEmpty else { return }
                    onProceedToMapper(candidates)
                } label: {
                    Label(
                        "Map \(selectedCount) File\(selectedCount == 1 ? "" : "s")",
                        systemImage: "arrow.right.circle.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .controlSize(.large)
                .disabled(selectedCount == 0)
                .accessibilityIdentifier("openlistBrowser.proceedButton")
            }
        }
    }

    // MARK: - Selection & Networking

    private func toggleSelection(_ entry: OpenListEntryDTO) {
        guard !entry.isDir else { return }
        if selectedByPath[entry.path] != nil {
            selectedByPath.removeValue(forKey: entry.path)
        } else {
            selectedByPath[entry.path] = entry
        }
    }

    private func selectByRoles(_ roles: Set<OpenListEntryRole>) {
        for entry in fileEntries where roles.contains(entry.detectedRole) {
            selectedByPath[entry.path] = entry
        }
    }

    private func selectAllVisibleFiles() {
        for entry in fileEntries {
            selectedByPath[entry.path] = entry
        }
    }

    private func browse(path: String, refresh: Bool) async {
        guard isConfigured, let token = session.activeToken else { return }
        browseSeq += 1
        let seq = browseSeq
        loadMoreSeq += 1
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetPath = trimmed.isEmpty ? "/" : trimmed

        isLoading = true
        isLoadingMore = false
        errorMessage = nil

        defer {
            if seq == browseSeq {
                isLoading = false
            }
        }

        do {
            let response = try await session.apiClient.listProviderDirectory(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                endpoint: browseEndpoint,
                payload: OpenListListPayload(path: targetPath, refresh: refresh, page: 1, perPage: 200)
            )
            guard seq == browseSeq else { return }
            currentPath = response.path
            parentPath = response.parentPath
            entries = response.entries
            totalEntries = response.total
            currentPage = 1
            filterQuery = ""
        } catch {
            guard seq == browseSeq else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard isConfigured,
              !isLoading,
              !isLoadingMore,
              hasMoreEntries,
              let token = session.activeToken else { return }

        let seq = browseSeq
        loadMoreSeq += 1
        let moreSeq = loadMoreSeq
        let nextPage = currentPage + 1

        isLoadingMore = true
        errorMessage = nil

        defer {
            if moreSeq == loadMoreSeq {
                isLoadingMore = false
            }
        }

        do {
            let response = try await session.apiClient.listProviderDirectory(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                endpoint: browseEndpoint,
                payload: OpenListListPayload(path: currentPath, refresh: false, page: nextPage, perPage: 200)
            )
            guard seq == browseSeq && moreSeq == loadMoreSeq else { return }
            var existingPaths = Set(entries.map(\.path))
            let appended = response.entries.filter { existingPaths.insert($0.path).inserted }
            entries.append(contentsOf: appended)
            totalEntries = response.total
            currentPage = nextPage
        } catch {
            guard seq == browseSeq && moreSeq == loadMoreSeq else { return }
            errorMessage = error.localizedDescription
        }
    }
}
