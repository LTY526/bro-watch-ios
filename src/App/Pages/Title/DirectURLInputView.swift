import SwiftUI

struct DirectURLInputView: View {
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let provider: FulfillmentProviderDTO
    let onProceedToMapper: ([ExternalSourceCandidate]) -> Void

    @State private var rawURLsText: String = ""
    @State private var entries: [DirectURLDraftEntry] = []
    @State private var parseErrors: [String] = []

    @State private var headersExpanded: Bool = false
    @State private var userAgent: String = ""
    @State private var cookie: String = ""
    @State private var referer: String = ""
    @State private var customHeaders: String = ""

    @State private var skipRedirectResolve: Bool = true
    @State private var isProbing: Bool = false
    @State private var probeError: String?
    @State private var probeSeq: Int = 0

    private var probeEndpoint: String {
        let raw = provider.endpoints.probe?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? "/api/external/probe-urls" : raw
    }

    private var parsedHeaders: ParsedHeadersResult {
        ExternalFulfillmentUtils.parseHeaderLines(
            userAgent: userAgent,
            cookie: cookie,
            referer: referer,
            customLines: customHeaders
        )
    }

    private var missingExtensionCount: Int {
        entries.filter { ExternalFulfillmentUtils.directURLNeedsVideoExtensionWarning($0) }.count
    }

    private var canProbe: Bool {
        !isProbing && !entries.isEmpty && parsedHeaders.errors.isEmpty
    }

    private var canProceed: Bool {
        !isProbing && !entries.isEmpty && parseErrors.isEmpty && parsedHeaders.errors.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: EditorialLayoutMetrics.sectionSpacing) {
            urlInputCard
            headersCard
            probeControlsCard

            if !parseErrors.isEmpty || !parsedHeaders.errors.isEmpty || probeError != nil {
                errorsCard
            }

            if missingExtensionCount > 0 {
                missingExtensionWarningCard
            }

            if !entries.isEmpty {
                parsedEntriesCard
            }

            proceedCard
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("directUrls.root")
    }

    // MARK: - Cards

    private var urlInputCard: some View {
        EditorialCardContainer(
            title: provider.displayName,
            trailing: entries.isEmpty ? nil : "\(entries.count) parsed",
            footer: "One per line: https://... or filename.mp4 | https://..."
        ) {
            ZStack(alignment: .topLeading) {
                if rawURLsText.isEmpty {
                    Text("https://cdn.example.com/Show.S01E01.mp4\nEpisode 02.mkv | https://dl.example.com/file?token=...")
                        .font(.caption.monospaced())
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $rawURLsText)
                    .font(.caption.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 112)
                    .padding(6)
                    .accessibilityIdentifier("directUrls.textEditor")
                    .onChange(of: rawURLsText) { _, next in
                        reparseURLs(next)
                    }
            }
            .editorialInsetSubCard()
        }
    }

    private var headersCard: some View {
        let count = parsedHeaders.headers?.count ?? 0
        return EditorialCardContainer(
            title: "Optional Request Headers",
            trailing: count > 0 ? "\(count) set" : (headersExpanded ? "Hide" : "Optional")
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.snappy(duration: 0.2)) {
                        headersExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.doc")
                            .foregroundStyle(Color.watchAccent)
                        Text(count > 0 ? "\(count) header\(count == 1 ? "" : "s") attached to requests" : "Add User-Agent, Cookie, Referer, or custom headers")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: headersExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(minHeight: 44)
                    .editorialInsetSubCard(highlighted: count > 0)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("directUrls.headersToggleButton")

                if headersExpanded {
                    VStack(alignment: .leading, spacing: 10) {
                        headerField(label: "User-Agent", placeholder: "Mozilla/5.0 …", text: $userAgent, id: "directUrls.userAgentField")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Cookie")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            SecureField("Optional cookie string…", text: $cookie)
                                .font(.subheadline)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("directUrls.cookieField")
                        }
                        headerField(label: "Referer", placeholder: "https://…", text: $referer, id: "directUrls.refererField")

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Additional Headers (Header-Name: value, one per line)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextEditor(text: $customHeaders)
                                .font(.caption.monospaced())
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: 64)
                                .padding(6)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("directUrls.customHeadersEditor")
                        }
                    }
                }
            }
        }
    }

    private var probeControlsCard: some View {
        EditorialCardContainer(
            title: "Link Handling",
            footer: "URLs are only probed when you tap Probe URLs so single-use or rate-limited links are never burned automatically."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Skip redirect pre-probe (recommended)", isOn: $skipRedirectResolve)
                    .font(.subheadline.weight(.medium))
                    .tint(Color.watchAccent)
                    .accessibilityIdentifier("directUrls.skipRedirectToggle")

                Button {
                    Task { await probeURLs() }
                } label: {
                    HStack(spacing: 8) {
                        if isProbing {
                            ProgressView()
                                .controlSize(.small)
                            Text("Probing URLs…")
                        } else {
                            Label("Probe URLs (\(entries.count))", systemImage: "magnifyingglass.circle")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .disabled(!canProbe)
                .accessibilityIdentifier("directUrls.probeButton")
            }
        }
    }

    private var errorsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(parseErrors, id: \.self) { err in
                InlineStatusBanner(message: err, style: .error)
            }
            ForEach(parsedHeaders.errors, id: \.self) { err in
                InlineStatusBanner(message: err, style: .error)
            }
            if let probeError {
                InlineStatusBanner(message: probeError, style: .error)
            }
        }
        .accessibilityIdentifier("directUrls.errorBanner")
    }

    private var missingExtensionWarningCard: some View {
        InlineStatusBanner(
            title: "\(missingExtensionCount) URL\(missingExtensionCount == 1 ? "" : "s") missing a file extension",
            message: "Extensionless video URLs can fail media validation. Tap Probe URLs to detect metadata, or choose a container extension (.mp4 / .mkv) below.",
            style: .warning
        )
        .accessibilityIdentifier("directUrls.missingExtensionWarning")
    }

    private var parsedEntriesCard: some View {
        EditorialCardContainer(
            title: "Parsed Links",
            trailing: "\(entries.count)"
        ) {
            LazyVStack(spacing: 8) {
                ForEach(entries) { entry in
                    parsedEntryRow(entry)
                }
            }
        }
    }

    private func parsedEntryRow(_ entry: DirectURLDraftEntry) -> some View {
        let needsExt = ExternalFulfillmentUtils.directURLNeedsVideoExtensionWarning(entry)
        let effectiveExt = ExternalFulfillmentUtils.getEffectiveDirectURLExtension(entry)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.filename)
                        .font(.caption.weight(.semibold).monospaced())
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    FlowChipsLayout(spacing: 5) {
                        if let effectiveExt {
                            StatusPillBadge(effectiveExt, tint: Color.watchAccent)
                        } else {
                            StatusPillBadge("NO EXT", tint: .orange)
                        }
                        if let sizeBytes = entry.sizeBytes, sizeBytes > 0 {
                            StatusPillBadge(WatchFormatting.byteSize(sizeBytes), tint: .secondary)
                        }
                        if entry.probeStatus == .ok {
                            StatusPillBadge("PROBED", tint: .green)
                        } else if entry.probeStatus == .error {
                            StatusPillBadge("PROBE FAILED", tint: .red)
                        }
                    }
                }
                Spacer(minLength: 4)
            }

            if let probeErr = entry.probeError {
                Text(probeErr)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }

            if needsExt || entry.extensionOverride != nil {
                HStack(spacing: 8) {
                    Text("Container")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        Button("Keep as-is") {
                            AppHaptics.selection()
                            setExtensionOverride(id: entry.id, extensionValue: nil)
                        }
                        ForEach(ExternalFulfillmentUtils.directURLVideoExtensionChoices, id: \.self) { choice in
                            Button {
                                AppHaptics.selection()
                                setExtensionOverride(id: entry.id, extensionValue: choice)
                            } label: {
                                if entry.extensionOverride == choice {
                                    Label(choice, systemImage: "checkmark")
                                } else {
                                    Text(choice)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(entry.extensionOverride ?? "Pick .mp4 / .mkv")
                                .font(.caption.weight(.semibold).monospaced())
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .foregroundStyle(Color.watchAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(minHeight: 34)
                        .editorialInsetSubCard()
                    }
                    .accessibilityIdentifier("directUrls.extPicker.\(entry.lineNumber)")
                }
            }
        }
        .padding(11)
        .editorialInsetSubCard(highlighted: entry.probeStatus == .ok)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("directUrls.entry.\(entry.lineNumber)")
    }

    private var proceedCard: some View {
        EditorialCardContainer(title: "Continue to Episode Mapper") {
            Button {
                AppHaptics.selection()
                let candidates = ExternalFulfillmentUtils.buildDirectURLCandidates(
                    entries: entries,
                    headers: parsedHeaders.headers,
                    skipRedirectResolve: skipRedirectResolve,
                    sourceProvider: DownloadSourceProvider(rawValue: provider.id)
                )
                guard !candidates.isEmpty else { return }
                onProceedToMapper(candidates)
            } label: {
                Label(
                    "Map \(entries.count) URL\(entries.count == 1 ? "" : "s")",
                    systemImage: "arrow.right.circle.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.registry)
            .controlSize(.large)
            .disabled(!canProceed)
            .accessibilityIdentifier("directUrls.proceedButton")
        }
    }

    private func headerField(label: String, placeholder: String, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .editorialInsetSubCard()
                .accessibilityIdentifier(id)
        }
    }

    // MARK: - Actions

    private func reparseURLs(_ raw: String) {
        probeSeq += 1
        isProbing = false
        let prevByURL = Dictionary(entries.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        let parsed = ExternalFulfillmentUtils.parseDirectURLLines(raw)
        parseErrors = parsed.errors
        probeError = nil

        entries = parsed.entries.map { entry in
            guard let prev = prevByURL[entry.url] else { return entry }
            var merged = entry
            merged.extensionOverride = prev.extensionOverride
            if prev.probeStatus == .ok {
                merged.probeStatus = .ok
                if merged.explicitLabel == nil {
                    merged.filename = prev.filename
                }
                merged.extension = prev.extension ?? merged.extension
                merged.sizeBytes = prev.sizeBytes
                merged.contentType = prev.contentType
            }
            return merged
        }
    }

    private func setExtensionOverride(id: String, extensionValue: String?) {
        entries = entries.map { entry in
            guard entry.id == id else { return entry }
            var copy = entry
            copy.extensionOverride = extensionValue
            return copy
        }
    }

    private func probeURLs() async {
        guard canProbe, let token = session.activeToken else { return }
        probeSeq += 1
        let seq = probeSeq
        isProbing = true
        probeError = nil
        let snapshot = entries
        let headers = parsedHeaders.headers

        defer {
            if seq == probeSeq {
                isProbing = false
            }
        }

        do {
            let chunks = ExternalFulfillmentUtils.chunkProbeURLItems(entries: snapshot, headers: headers)
            var allResults: [ProbeURLItemResultDTO] = []
            for chunk in chunks {
                let response = try await session.apiClient.probeDirectUrls(
                    baseURL: server.baseURL,
                    token: token,
                    serverID: server.id,
                    endpoint: probeEndpoint,
                    payload: ProbeURLsPayload(items: chunk)
                )
                guard seq == probeSeq else { return }
                allResults.append(contentsOf: response.results)
            }
            guard seq == probeSeq else { return }
            entries = ExternalFulfillmentUtils.applyProbeResults(to: entries, results: allResults)
            AppHaptics.success()
        } catch {
            guard seq == probeSeq else { return }
            AppHaptics.error()
            probeError = error.localizedDescription
        }
    }
}
