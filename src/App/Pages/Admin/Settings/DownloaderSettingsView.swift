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
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                if let errorMessage {
                    statusBanner(message: errorMessage, isError: true)
                }
                if let successMessage {
                    statusBanner(message: successMessage, isError: false)
                }

                EditorialCardContainer(
                    title: "Concurrency & Connections",
                    footer: "Controls aria2 active download slots and per-file connection splitting (1–16)."
                ) {
                    VStack(spacing: 12) {
                        Stepper(
                            "Max Concurrent Downloads: \(maxConcurrentDownloads)",
                            value: $maxConcurrentDownloads,
                            in: SettingsPayloadBuilder.minConcurrentDownloads...SettingsPayloadBuilder.maxConcurrentDownloads
                        )
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.downloader.concurrentStepper")

                        Stepper(
                            "Connection Split: \(downloadSplit)",
                            value: $downloadSplit,
                            in: SettingsPayloadBuilder.minDownloadSplit...SettingsPayloadBuilder.maxDownloadSplit
                        )
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.downloader.splitStepper")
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
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundStyle(.orange)
                                Text("Per-file speed limit exceeds the global speed limit — active downloads will still be capped at the global speed limit.")
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(10)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityIdentifier("admin.settings.downloader.speedWarning")
                        }
                    }
                }

                EditorialCardContainer(
                    title: "Media Naming",
                    footer: "Defaults new downloads to Jellyfin-friendly Title (Year) / Season XX naming."
                ) {
                    Toggle("Jellyfin Naming Default", isOn: $jellyfinNamingEnabled)
                        .tint(Color.watchAccent)
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("admin.settings.downloader.namingToggle")
                }

                Button {
                    Task { await save() }
                } label: {
                    Text(isSaving ? "Saving…" : "Save Downloader Settings")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registry)
                .disabled(isSaving)
                .accessibilityIdentifier("admin.settings.downloader.saveButton")
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Downloader")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            hydrateIfNeeded()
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
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField("0 (unlimited)", text: value)
                    .keyboardType(.numberPad)
                    .padding(10)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier(identifier)

                Picker("Unit", selection: unit) {
                    ForEach(SpeedLimitUnit.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 128)
            }
        }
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
