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

    private var selectedCatalogDefinition: DiscoverCatalogDefinition? {
        manifestCatalogs.first {
            $0.mediaType == newMediaType && $0.catalogId == newCatalogId
        }
    }

    private var availableGenreOptions: [ManifestGenreOption] {
        if let definition = selectedCatalogDefinition {
            return CatalogShelfUtils.buildManifestGenreOptions(for: definition)
        }
        if newCatalogId == .year {
            return [ManifestGenreOption(value: "current", label: "Current Year (Dynamic)")]
        }
        return [ManifestGenreOption(value: "", label: "All Genres")]
    }

    private var canAddMoreShelves: Bool {
        shelves.count < CatalogShelfUtils.maxShelves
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

                Section("Add Shelf") {
                    if isLoadingManifest {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Loading catalog options…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if let manifestError {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(manifestError)
                                .font(.caption)
                                .foregroundStyle(.red)
                            Button("Retry Loading Catalogs") {
                                Task { await loadManifest() }
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }

                    Picker("Media Type", selection: $newMediaType) {
                        ForEach(CatalogMediaType.allCases, id: \.self) { type in
                            Text(type.pluralDisplayName).tag(type)
                        }
                    }
                    .accessibilityIdentifier("customize.add.mediaType")

                    Picker("Catalog", selection: $newCatalogId) {
                        ForEach(DiscoverCatalogId.allCases, id: \.self) { catalog in
                            Text(catalog.displayLabel).tag(catalog)
                        }
                    }
                    .accessibilityIdentifier("customize.add.catalogId")

                    Picker(newCatalogId == .year ? "Year" : "Genre", selection: $newGenre) {
                        ForEach(availableGenreOptions) { option in
                            Text(option.label).tag(option.value)
                        }
                    }
                    .accessibilityIdentifier("customize.add.genre")

                    TextField("Optional custom label", text: $newLabel)
                        .textInputAutocapitalization(.words)
                        .accessibilityIdentifier("customize.add.labelField")

                    if let addError {
                        Text(addError)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("customize.add.error")
                    }

                    Button {
                        addSelectedShelf()
                    } label: {
                        Label("Add Shelf", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .disabled(!canAddMoreShelves || isSaving || isResetting)
                    .accessibilityIdentifier("customize.add.button")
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
                    .disabled(isSaving || isResetting)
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
                    .disabled(shelves.isEmpty || isSaving || isResetting)
                    .accessibilityIdentifier("customize.saveButton")
                }
            }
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
                syncDefaultGenreSelection()
                await loadManifest()
            }
            .onChange(of: newMediaType) { _, _ in
                syncDefaultGenreSelection()
            }
            .onChange(of: newCatalogId) { _, _ in
                syncDefaultGenreSelection()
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

                Text("\(shelf.mediaType.pluralDisplayName) · \(shelf.catalogId.displayLabel)\(shelf.genre.map { " · \($0)" } ?? "")")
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
                        .foregroundStyle(index > 0 ? Color.watchAccent : Color.secondary.opacity(0.4))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .accessibilityLabel("Move \(CatalogShelfUtils.resolveShelfTitle(shelf)) up")
                .accessibilityIdentifier("customize.moveUp.\(shelf.id)")

                Button {
                    AppHaptics.selection()
                    shelves = CatalogShelfUtils.reorderShelf(shelves, fromIndex: index, toIndex: index + 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(index < shelves.count - 1 ? Color.watchAccent : Color.secondary.opacity(0.4))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(index >= shelves.count - 1)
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
            .accessibilityLabel("Enable \(CatalogShelfUtils.resolveShelfTitle(shelf))")
            .accessibilityIdentifier("customize.toggle.\(shelf.id)")

            if shelves.count > CatalogShelfUtils.minShelves {
                Button(role: .destructive) {
                    AppHaptics.selection()
                    shelves = CatalogShelfUtils.removeShelf(shelves, id: shelf.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(CatalogShelfUtils.resolveShelfTitle(shelf))")
                .accessibilityIdentifier("customize.remove.\(shelf.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("customize.row.\(shelf.id)")
    }

    // MARK: - Actions

    private func syncDefaultGenreSelection() {
        let validValues = Set(availableGenreOptions.map(\.value))
        if !validValues.contains(newGenre) {
            newGenre = availableGenreOptions.first?.value ?? (newCatalogId == .year ? "current" : "")
        }
    }

    private func addSelectedShelf() {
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
            syncDefaultGenreSelection()
        } catch {
            manifestError = error.localizedDescription
        }
    }

    private func saveChanges() async {
        guard let token = session.activeToken else { return }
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
