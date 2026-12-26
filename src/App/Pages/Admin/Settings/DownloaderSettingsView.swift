import SwiftUI

struct DownloaderSettingsView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let store: AdminSettingsStore

    @State private var maxConcurrentDownloads: Int = 3
    @State private var downloadSplit: Int = 16
    @State private var globalSpeedValue: String = "0"
    @State private var globalSpeedUnit: SpeedLimitUnit = .megabytesPerSecond
    @State private var perFileSpeedValue: String = "0"
    @State private var perFileSpeedUnit: SpeedLimitUnit = .megabytesPerSecond
    @State private var jellyfinNamingEnabled: Bool = true
    @State private var hasHydrated: Bool = false

    @State private var isSaving: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?

    private var perFileExceedsTotal: Bool {
        let totalVal = Int(globalSpeedValue.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let perFileVal = Int(perFileSpeedValue.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        return SettingsPayloadBuilder.perFileSpeedExceedsTotal(
            perFileValue: perFileVal,
            perFileUnit: perFileSpeedUnit,
            totalValue: totalVal,
            totalUnit: globalSpeedUnit
        )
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
                }
                if let successMessage {
                    InlineStatusBanner(
                        message: successMessage,
                        style: .success,
                        onDismiss: { self.successMessage = nil }
                    )
                }

                EditorialCardContainer(
                    title: "Concurrency & Connections",
                    footer: "Controls aria2 active download slots and per-file connection splitting (1–16)."
                ) {
                    VStack(spacing: 12) {
                        concurrencyRow(
                            title: "Max Concurrent Downloads",
                            value: $maxConcurrentDownloads,
                            singularUnit: "active download",
                            pluralUnit: "active downloads",
                            range: SettingsPayloadBuilder.minConcurrentDownloads...SettingsPayloadBuilder.maxConcurrentDownloads,
                            identifier: "admin.settings.downloader.concurrentStepper"
                        )

                        concurrencyRow(
                            title: "Connection Split",
                            value: $downloadSplit,
                            singularUnit: "connection / file",
                            pluralUnit: "connections / file",
                            range: SettingsPayloadBuilder.minDownloadSplit...SettingsPayloadBuilder.maxDownloadSplit,
                            identifier: "admin.settings.downloader.splitStepper"
                        )
                    }
                }

                EditorialCardContainer(
                    title: "Speed Limits",
                    footer: "Enter 0 for unlimited speed."
                ) {
                    VStack(spacing: 12) {
                        speedRow(
                            title: "Global Speed Limit",
                            value: $globalSpeedValue,
                            unit: $globalSpeedUnit,
                            identifier: "admin.settings.downloader.globalSpeedField"
                        )

                        speedRow(
                            title: "Per-File Speed Limit",
                            value: $perFileSpeedValue,
                            unit: $perFileSpeedUnit,
                            identifier: "admin.settings.downloader.perFileSpeedField"
                        )

                        if perFileExceedsTotal {
                            InlineStatusBanner(
                                message: "Per-file speed limit exceeds the global speed limit — active downloads will still be capped at the global speed limit.",
                                style: .warning
                            )
                            .accessibilityIdentifier("admin.settings.downloader.speedWarning")
                        }
                    }
                }

                EditorialCardContainer(
                    title: "Media Naming",
                    footer: "Defaults new downloads to Jellyfin-friendly Title (Year) / Season XX naming."
                ) {
                    Toggle("Jellyfin Naming Default", isOn: $jellyfinNamingEnabled)
                        .font(.subheadline.weight(.medium))
                        .tint(Color.watchAccent)
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.downloader.namingToggle")
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            .id("downloader.top")
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: errorMessage) { _, next in
            if next != nil {
                withAnimation { proxy.scrollTo("downloader.top", anchor: .top) }
            }
        }
        .onChange(of: successMessage) { _, next in
            if next != nil {
                withAnimation { proxy.scrollTo("downloader.top", anchor: .top) }
            }
        }
        }
        .keyboardDoneToolbar()
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Downloader")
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
                            Label("Save Downloader Settings", systemImage: "checkmark.circle.fill")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .controlSize(.large)
                .disabled(isSaving)
                .accessibilityIdentifier("admin.settings.downloader.saveButton")
            }
        }
        .onAppear {
            hydrateIfNeeded()
        }
    }

    private func concurrencyRow(
        title: String,
        value: Binding<Int>,
        singularUnit: String,
        pluralUnit: String,
        range: ClosedRange<Int>,
        identifier: String
    ) -> some View {
        let unit = value.wrappedValue == 1 ? singularUnit : pluralUnit
        return VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Stepper(value: value, in: range) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(value.wrappedValue)")
                        .font(.subheadline.weight(.semibold).monospaced())
                        .foregroundStyle(.primary)
                    Text(unit)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .editorialInsetSubCard()
            .accessibilityLabel(title)
            .accessibilityIdentifier(identifier)
        }
    }

    private func speedRow(
        title: String,
        value: Binding<String>,
        unit: Binding<SpeedLimitUnit>,
        identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField("0 (unlimited)", text: value)
                    .font(.subheadline)
                    .keyboardType(.numberPad)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier(identifier)

                Picker("Unit", selection: unit) {
                    ForEach(SpeedLimitUnit.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private func hydrateIfNeeded() {
        guard !hasHydrated, let settings = store.settings else { return }
        hasHydrated = true
        maxConcurrentDownloads = settings.maxConcurrentDownloads
        downloadSplit = settings.downloadSplit
        let globalParsed = SettingsPayloadBuilder.parseSpeedLimit(settings.downloadSpeedLimit)
        globalSpeedValue = String(globalParsed.value)
        globalSpeedUnit = globalParsed.unit
        let perFileParsed = SettingsPayloadBuilder.parseSpeedLimit(settings.downloadPerFileSpeedLimit)
        perFileSpeedValue = String(perFileParsed.value)
        perFileSpeedUnit = perFileParsed.unit
        jellyfinNamingEnabled = settings.jellyfinNamingEnabled
    }

    private func save() async {
        errorMessage = nil
        successMessage = nil

        let trimmedGlobal = globalSpeedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let globalNum = Int(trimmedGlobal.isEmpty ? "0" : trimmedGlobal), globalNum >= 0 else {
            errorMessage = "Global speed limit must be a non-negative whole number."
            return
        }
        let trimmedPerFile = perFileSpeedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let perFileNum = Int(trimmedPerFile.isEmpty ? "0" : trimmedPerFile), perFileNum >= 0 else {
            errorMessage = "Per-file speed limit must be a non-negative whole number."
            return
        }

        let formattedGlobal = SettingsPayloadBuilder.formatSpeedLimitSetting(value: globalNum, unit: globalSpeedUnit)
        let formattedPerFile = SettingsPayloadBuilder.formatSpeedLimitSetting(value: perFileNum, unit: perFileSpeedUnit)
        guard SettingsPayloadBuilder.isValidSpeedLimit(formattedGlobal),
              SettingsPayloadBuilder.isValidSpeedLimit(formattedPerFile) else {
            errorMessage = "Speed limits must be 0 or a positive rate (e.g. 10M or 500K)."
            return
        }
        guard let token = session.activeToken else { return }

        isSaving = true
        defer { isSaving = false }

        let payload = SettingsPayloadBuilder.buildDownloaderUpdatePayload(
            DownloaderDraft(
                maxConcurrentDownloads: maxConcurrentDownloads,
                downloadSplit: downloadSplit,
                downloadSpeedLimit: formattedGlobal,
                downloadPerFileSpeedLimit: formattedPerFile,
                jellyfinNamingEnabled: jellyfinNamingEnabled
            )
        )

        do {
            let updated = try await store.save(
                apiClient: session.apiClient,
                server: server,
                token: token,
                payload: payload
            )
            maxConcurrentDownloads = updated.maxConcurrentDownloads
            downloadSplit = updated.downloadSplit
            let updatedGlobal = SettingsPayloadBuilder.parseSpeedLimit(updated.downloadSpeedLimit)
            globalSpeedValue = String(updatedGlobal.value)
            globalSpeedUnit = updatedGlobal.unit
            let updatedPerFile = SettingsPayloadBuilder.parseSpeedLimit(updated.downloadPerFileSpeedLimit)
            perFileSpeedValue = String(updatedPerFile.value)
            perFileSpeedUnit = updatedPerFile.unit
            jellyfinNamingEnabled = updated.jellyfinNamingEnabled
            successMessage = "Downloader settings saved."
            AppHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
