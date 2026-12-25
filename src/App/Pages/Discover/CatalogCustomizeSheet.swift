import SwiftUI

struct CatalogCustomizeSheet: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let server: ServerProfile
    let initialShelves: [UserCatalogShelf]
    let onSaved: (UserCatalogPreferences) -> Void

    @State private var shelves: [UserCatalogShelf]
    @State private var manifestCatalogs: [DiscoverCatalogDefinition] = []
    @State private var isLoadingManifest: Bool = false
    @State private var manifestError: String?

    @State private var newMediaType: CatalogMediaType = .movie
    @State private var newCatalogId: DiscoverCatalogId = .top
    @State private var newGenre: String = ""
    @State private var newLabel: String = ""
    @State private var addError: String?

    @State private var isSaving: Bool = false
    @State private var isResetting: Bool = false
    @State private var saveError: String?
    @State private var showingResetConfirmation: Bool = false

    init(
        server: ServerProfile,
        initialShelves: [UserCatalogShelf],
        onSaved: @escaping (UserCatalogPreferences) -> Void
    ) {
        self.server = server
        self.initialShelves = initialShelves
        self.onSaved = onSaved
        _shelves = State(initialValue: initialShelves)
    }

    private var isBusy: Bool {
        isSaving || isResetting
    }

    private var isDirty: Bool {
        !CatalogShelfUtils.areShelvesEqual(shelves, initialShelves)
    }

    private var availableMediaTypes: [CatalogMediaType] {
        CatalogMediaType.allCases.filter { candidate in
            manifestCatalogs.contains { $0.mediaType == candidate }
        }
    }

    private var availableCatalogsForMediaType: [DiscoverCatalogDefinition] {
        manifestCatalogs.filter { $0.mediaType == newMediaType }
    }

    private var selectedCatalogDefinition: DiscoverCatalogDefinition? {
        availableCatalogsForMediaType.first { $0.catalogId == newCatalogId }
            ?? availableCatalogsForMediaType.first
    }

    private var availableGenreOptions: [ManifestGenreOption] {
        guard let definition = selectedCatalogDefinition else {
            return []
        }
        return CatalogShelfUtils.buildManifestGenreOptions(for: definition)
    }

    private var canAddMoreShelves: Bool {
        shelves.count < CatalogShelfUtils.maxShelves
    }

    private var isDraftDuplicate: Bool {
        guard selectedCatalogDefinition != nil else { return false }
        let trimmed = newGenre.trimmingCharacters(in: .whitespacesAndNewlines)
        return CatalogShelfUtils.hasDuplicateShelf(
            in: shelves,
            mediaType: newMediaType,
            catalogId: newCatalogId,
            genre: trimmed.isEmpty ? nil : trimmed
        )
    }

    private var canAddSelectedShelf: Bool {
        guard let definition = selectedCatalogDefinition,
              canAddMoreShelves,
              !isDraftDuplicate,
              !isBusy else {
            return false
        }
        if definition.catalogId == .year && newGenre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        return true
    }

    private var newShelfPreviewTitle: String {
        let trimmed = newGenre.trimmingCharacters(in: .whitespacesAndNewlines)
        return CatalogShelfUtils.resolveShelfTitle(
            UserCatalogShelf(
                id: "preview",
                mediaType: newMediaType,
                catalogId: newCatalogId,
                genre: trimmed.isEmpty ? nil : trimmed,
                label: nil,
                enabled: true
            )
        )
    }

    var body: some View {
        NavigationStack {
            List {
                if let saveError {
                    Section {
                        Text(saveError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    ForEach(Array(shelves.enumerated()), id: \.element.id) { index, shelf in
                        shelfRow(shelf: shelf, index: index)
                    }
                    .onMove { source, destination in
                        AppHaptics.selection()
                        shelves = CatalogShelfUtils.moveShelves(shelves, fromOffsets: source, toOffset: destination)
                    }
                } header: {
                    HStack {
                        Text("Your Shelves (\(shelves.count)/\(CatalogShelfUtils.maxShelves))")
                        Spacer()
                        Text("Drag to reorder")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Toggle shelves on or off, drag to reorder, or remove custom shelves (at least 1 shelf required).")
                }

                Section {
                    if isLoadingManifest {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Loading catalog options…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier("customize.manifest.loading")
                    } else if let manifestError {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(manifestError)
                                .font(.caption)
                                .foregroundStyle(.red)
                            Button("Retry Loading Catalogs") {
                                Task { await loadManifest() }
                            }
                            .font(.caption.weight(.semibold))
                            .disabled(isBusy)
                            .accessibilityIdentifier("customize.manifest.retryButton")
                        }
                        .accessibilityIdentifier("customize.manifest.error")
                    } else if availableMediaTypes.isEmpty {
                        Text("No additional catalog definitions were returned by Cinemeta.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("customize.manifest.empty")
                    } else {
                        Picker("Media Type", selection: $newMediaType) {
                            ForEach(availableMediaTypes, id: \.self) { type in
                                Text(type.pluralDisplayName).tag(type)
                            }
                        }
                        .disabled(isBusy || !canAddMoreShelves)
                        .accessibilityIdentifier("customize.add.mediaType")

                        Picker("Catalog", selection: $newCatalogId) {
                            ForEach(availableCatalogsForMediaType, id: \.catalogId) { definition in
                                Text(definition.catalogId.displayLabel).tag(definition.catalogId)
                            }
                        }
                        .disabled(isBusy || !canAddMoreShelves || availableCatalogsForMediaType.isEmpty)
                        .accessibilityIdentifier("customize.add.catalogId")

                        Picker(newCatalogId == .year ? "Year" : "Genre", selection: $newGenre) {
                            ForEach(availableGenreOptions) { option in
                                Text(option.label).tag(option.value)
                            }
                        }
                        .disabled(isBusy || !canAddMoreShelves || availableGenreOptions.isEmpty)
                        .accessibilityIdentifier("customize.add.genre")

                        TextField("Default: \(newShelfPreviewTitle)", text: $newLabel)
                            .textInputAutocapitalization(.words)
                            .disabled(isBusy || !canAddMoreShelves)
                            .onSubmit {
                                if canAddSelectedShelf {
                                    addSelectedShelf()
                                }
                            }
                            .accessibilityIdentifier("customize.add.labelField")

                        if let addError {
                            Text(addError)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .accessibilityIdentifier("customize.add.error")
                        } else if !canAddMoreShelves {
                            Text("You have reached the maximum of \(CatalogShelfUtils.maxShelves) shelves. Remove a shelf to add another.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("customize.add.capNotice")
                        } else if isDraftDuplicate {
                            Text("This catalog shelf is already in your list.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("customize.add.duplicateNotice")
                        }

                        Button {
                            addSelectedShelf()
                        } label: {
                            Label("Add Shelf", systemImage: "plus.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.registry)
                        .disabled(!canAddSelectedShelf)
                        .accessibilityIdentifier("customize.add.button")
                    }
                } header: {
                    HStack {
                        Text("Add Shelf")
                        Spacer()
                        if !canAddMoreShelves {
                            Text("Max \(CatalogShelfUtils.maxShelves) reached")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        showingResetConfirmation = true
                    } label: {
                        HStack {
                            Spacer()
                            if isResetting {
                                ProgressView()
                            } else {
                                Text("Reset to Default Shelves")
                                    .font(.subheadline.weight(.semibold))
                            }
                            Spacer()
                        }
                    }
                    .disabled(isSaving || isResetting)
                    .accessibilityIdentifier("customize.resetButton")
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Customize Discover")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isBusy)
                    .accessibilityIdentifier("customize.cancelButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await saveChanges() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!isDirty || shelves.isEmpty || isBusy)
                    .accessibilityIdentifier("customize.saveButton")
                }
            }
            .interactiveDismissDisabled(isBusy)
            .confirmationDialog(
                "Reset Discover Shelves?",
                isPresented: $showingResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Reset to Defaults", role: .destructive) {
                    Task { await resetToDefaults() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This restores the server's default Discover shelf layout.")
            }
            .task {
                await loadManifest()
            }
            .onChange(of: newMediaType) { _, _ in
                addError = nil
                syncSelectionWithManifest()
            }
            .onChange(of: newCatalogId) { _, _ in
                addError = nil
                syncDefaultGenreSelection()
            }
            .onChange(of: newGenre) { _, _ in
                addError = nil
            }
            .onChange(of: newLabel) { _, _ in
                addError = nil
            }
        }
        .accessibilityIdentifier("customize.sheet")
    }

    private func shelfRow(shelf: UserCatalogShelf, index: Int) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(CatalogShelfUtils.resolveShelfTitle(shelf))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(shelf.enabled ? .primary : .secondary)
                    .lineLimit(1)

                Text("\(shelf.mediaType.pluralDisplayName) · \(CatalogShelfUtils.shelfSubtitle(for: shelf))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Button {
                    AppHaptics.selection()
                    shelves = CatalogShelfUtils.reorderShelf(shelves, fromIndex: index, toIndex: index - 1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(!isBusy && index > 0 ? Color.watchAccent : Color.secondary.opacity(0.4))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(isBusy || index == 0)
                .accessibilityLabel("Move \(CatalogShelfUtils.resolveShelfTitle(shelf)) up")
                .accessibilityIdentifier("customize.moveUp.\(shelf.id)")

                Button {
                    AppHaptics.selection()
                    shelves = CatalogShelfUtils.reorderShelf(shelves, fromIndex: index, toIndex: index + 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(!isBusy && index < shelves.count - 1 ? Color.watchAccent : Color.secondary.opacity(0.4))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(isBusy || index >= shelves.count - 1)
                .accessibilityLabel("Move \(CatalogShelfUtils.resolveShelfTitle(shelf)) down")
                .accessibilityIdentifier("customize.moveDown.\(shelf.id)")
            }

            Toggle("", isOn: Binding(
                get: { shelf.enabled },
                set: { next in
                    AppHaptics.selection()
                    shelves = CatalogShelfUtils.toggleShelfEnabled(shelves, id: shelf.id, enabled: next)
                }
            ))
            .labelsHidden()
            .tint(Color.watchAccent)
            .disabled(isBusy)
            .accessibilityLabel("Enable \(CatalogShelfUtils.resolveShelfTitle(shelf))")
            .accessibilityIdentifier("customize.toggle.\(shelf.id)")

            if shelves.count > CatalogShelfUtils.minShelves {
                Button(role: .destructive) {
                    AppHaptics.selection()
                    shelves = CatalogShelfUtils.removeShelf(shelves, id: shelf.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isBusy ? Color.secondary : Color.red)
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .accessibilityLabel("Remove \(CatalogShelfUtils.resolveShelfTitle(shelf))")
                .accessibilityIdentifier("customize.remove.\(shelf.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("customize.row.\(shelf.id)")
    }

    // MARK: - Actions

    private func syncSelectionWithManifest() {
        if !availableMediaTypes.isEmpty && !availableMediaTypes.contains(newMediaType) {
            newMediaType = availableMediaTypes[0]
        }
        if !availableCatalogsForMediaType.isEmpty,
           !availableCatalogsForMediaType.contains(where: { $0.catalogId == newCatalogId }) {
            newCatalogId = availableCatalogsForMediaType[0].catalogId
        }
        syncDefaultGenreSelection()
    }

    private func syncDefaultGenreSelection() {
        let validValues = Set(availableGenreOptions.map(\.value))
        if !validValues.contains(newGenre) {
            newGenre = availableGenreOptions.first?.value ?? ""
        }
    }

    private func addSelectedShelf() {
        guard canAddSelectedShelf else { return }
        addError = nil
        let result = CatalogShelfUtils.addCustomShelf(
            to: shelves,
            mediaType: newMediaType,
            catalogId: newCatalogId,
            genre: newGenre.isEmpty ? nil : newGenre,
            label: newLabel.isEmpty ? nil : newLabel
        )

        switch result {
        case .success(let updated, _):
            AppHaptics.success()
            shelves = updated
            newLabel = ""
            addError = nil
        case .failure(let error):
            AppHaptics.warning()
            addError = error.localizedDescription
        }
    }

    private func loadManifest() async {
        guard let token = session.activeToken else { return }
        isLoadingManifest = true
        manifestError = nil
        defer { isLoadingManifest = false }

        do {
            let response = try await session.apiClient.fetchDiscoverManifest(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id
            )
            manifestCatalogs = response.catalogs
            syncSelectionWithManifest()
        } catch {
            manifestCatalogs = []
            manifestError = error.localizedDescription
        }
    }

    private func saveChanges() async {
        guard isDirty, !shelves.isEmpty, !isBusy, let token = session.activeToken else { return }
        isSaving = true
        saveError = nil
        defer { isSaving = false }

        do {
            let response = try await session.apiClient.saveCatalogPreferences(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                shelves: shelves
            )
            AppHaptics.success()
            onSaved(response.preferences)
            dismiss()
        } catch {
            AppHaptics.error()
            saveError = error.localizedDescription
        }
    }

    private func resetToDefaults() async {
        guard let token = session.activeToken else { return }
        isResetting = true
        saveError = nil
        defer { isResetting = false }

        do {
            let response = try await session.apiClient.resetCatalogPreferences(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id
            )
            AppHaptics.success()
            onSaved(response.preferences)
            dismiss()
        } catch {
            AppHaptics.error()
            saveError = error.localizedDescription
        }
    }
}
