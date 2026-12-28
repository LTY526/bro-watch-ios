import Foundation

struct LibraryRootDraft: Equatable, Sendable {
    var localID: UUID = UUID()
    var id: String
    var label: String
    var containerPath: String
    var jellyfinPath: String

    init(
        localID: UUID = UUID(),
        id: String,
        label: String,
        containerPath: String,
        jellyfinPath: String = ""
    ) {
        self.localID = localID
        self.id = id
        self.label = label
        self.containerPath = containerPath
        self.jellyfinPath = jellyfinPath
    }
}

struct StreamAddonDraft: Equatable, Sendable {
    var manifestUrlInput: String
    var clearManifestUrl: Bool
    var cachedOnlyDefault: Bool
}

struct JellyfinDraft: Equatable, Sendable {
    var jellyfinEnabled: Bool
    var jellyfinUrl: String
    var apiKeyInput: String
    var clearApiKey: Bool
    var jellyfinExcludedLibraryIds: [String]?
    var jellyfinExcludedTags: [String]?
    var libraryRoots: [LibraryRootDraft]?

    init(
        jellyfinEnabled: Bool,
        jellyfinUrl: String,
        apiKeyInput: String,
        clearApiKey: Bool,
        jellyfinExcludedLibraryIds: [String]? = nil,
        jellyfinExcludedTags: [String]? = nil,
        libraryRoots: [LibraryRootDraft]? = nil
    ) {
        self.jellyfinEnabled = jellyfinEnabled
        self.jellyfinUrl = jellyfinUrl
        self.apiKeyInput = apiKeyInput
        self.clearApiKey = clearApiKey
        self.jellyfinExcludedLibraryIds = jellyfinExcludedLibraryIds
        self.jellyfinExcludedTags = jellyfinExcludedTags
        self.libraryRoots = libraryRoots
    }
}

struct DownloaderDraft: Equatable, Sendable {
    var maxConcurrentDownloads: Int
    var downloadSplit: Int
    var downloadSpeedLimit: String
    var downloadPerFileSpeedLimit: String?
    var jellyfinNamingEnabled: Bool?

    init(
        maxConcurrentDownloads: Int,
        downloadSplit: Int,
        downloadSpeedLimit: String,
        downloadPerFileSpeedLimit: String? = nil,
        jellyfinNamingEnabled: Bool? = nil
    ) {
        self.maxConcurrentDownloads = maxConcurrentDownloads
        self.downloadSplit = downloadSplit
        self.downloadSpeedLimit = downloadSpeedLimit
        self.downloadPerFileSpeedLimit = downloadPerFileSpeedLimit
        self.jellyfinNamingEnabled = jellyfinNamingEnabled
    }
}

struct CreditsSettingsDraft: Equatable, Sendable {
    var creditsEnabled: Bool
    var defaultDailyCredits: Int
    var serverTimezone: String
}

struct NotificationsSettingsDraft: Equatable, Sendable {
    var emailEnabled: Bool
    var emailProvider: EmailProviderId
    var emailFromAddress: String
    var emailFromName: String
    var resendApiKeyInput: String
    var clearResendApiKey: Bool
    var smtpHost: String
    var smtpPort: Int
    var smtpSecure: Bool
    var smtpUser: String
    var smtpPassInput: String
    var clearSmtpPassword: Bool
    var adminEmailRecipients: [String]
    var adminDigest: DigestScheduleConfig
    var userDigest: DigestScheduleConfig
    var suppressEmailIfReadInApp: Bool
    var notifyAdminOnDownloadFailed: Bool
}

struct TestEmailDraft: Equatable, Sendable {
    var to: String
    var emailProvider: EmailProviderId
    var emailFromAddress: String
    var emailFromName: String
    var resendApiKeyInput: String
    var clearResendApiKey: Bool
    var smtpHost: String
    var smtpPort: Int
    var smtpSecure: Bool
    var smtpUser: String
    var smtpPassInput: String
    var clearSmtpPassword: Bool
}

struct OpenSubtitlesDraft: Equatable, Sendable {
    var apiKeyInput: String
    var clearApiKey: Bool
    var username: String
    var passwordInput: String
    var clearPassword: Bool
    var preferredLanguages: [String]
}

struct TestOpenSubtitlesDraft: Equatable, Sendable {
    var apiKeyInput: String
    var clearApiKey: Bool
    var username: String
    var passwordInput: String
    var clearPassword: Bool
}

struct OpenListDraft: Equatable, Sendable {
    var openlistEnabled: Bool
    var openlistUrl: String
    var tokenInput: String
    var clearToken: Bool
    var openlistDownloadMode: OpenListDownloadMode
}

struct TestOpenListDraft: Equatable, Sendable {
    var openlistUrl: String
    var tokenInput: String
    var clearToken: Bool
}

enum SettingsPayloadBuilder: Sendable {
    static let maxAdminEmailRecipients = 50
    static let maxSecretLength = 512
    static let maxSubtitlePreferredLanguages = 20
    static let defaultSubtitlePreferredLanguages = ["en", "zh-cn", "zh-tw"]
    static let minDailyCredits = 0
    static let maxDailyCredits = 1000
    static let minConcurrentDownloads = 1
    static let maxConcurrentDownloads = 16
    static let minDownloadSplit = 1
    static let maxDownloadSplit = 16

    static let defaultAdminDigest = DigestScheduleConfig(
        mode: .debounce,
        debounceMinutes: 10,
        maxWaitMinutes: 60,
        intervalHours: 4,
        dailyTime: "09:00"
    )

    static let defaultUserDigest = DigestScheduleConfig(
        mode: .debounce,
        debounceMinutes: 5,
        maxWaitMinutes: 30,
        intervalHours: 4,
        dailyTime: "09:00"
    )

    private static let knownTimeZoneSet: Set<String> = Set(TimeZone.knownTimeZoneIdentifiers)

    // MARK: - Normalization Helpers

    static func normalizeExcludedLibraryIds(_ ids: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in ids {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    static func normalizeExcludedTags(_ tags: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in tags {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !cleaned.isEmpty, seen.insert(cleaned).inserted else { continue }
            result.append(cleaned)
        }
        return result
    }

    static func parseExcludedTagInput(_ rawInput: String) -> [String] {
        normalizeExcludedTags(rawInput.split(separator: ",").map(String.init))
    }

    static func normalizeAdminEmailRecipients(_ recipients: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in recipients {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !cleaned.isEmpty, seen.insert(cleaned).inserted else { continue }
            result.append(cleaned)
        }
        return result
    }

    static func parseAdminEmailRecipientsInput(_ rawInput: String) -> (valid: [String], invalid: [String]) {
        let separators = CharacterSet(charactersIn: "\n\r,;")
        let tokens = rawInput
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var valid: [String] = []
        var invalid: [String] = []
        var seen: Set<String> = []

        for token in tokens {
            guard isValidEmailAddress(token) else {
                invalid.append(token)
                continue
            }
            let lower = token.lowercased()
            if seen.insert(lower).inserted {
                valid.append(lower)
            }
        }
        return (valid: valid, invalid: invalid)
    }

    static func slugifyRootId(_ labelOrPath: String, existingIds: [String]) -> String {
        let lower = labelOrPath.lowercased()
        let replaced = lower.replacingOccurrences(
            of: #"[^a-z0-9]+"#,
            with: "-",
            options: .regularExpression
        )
        let trimmed = replaced.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let base = trimmed.isEmpty ? "library" : String(trimmed.prefix(48))

        let used = Set(existingIds)
        if !used.contains(base) {
            return base
        }

        var index = 2
        while used.contains("\(base)-\(index)") {
            index += 1
        }
        return "\(base)-\(index)"
    }

    // MARK: - Validators

    static func isValidHTTPURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host, !host.isEmpty else {
            return false
        }
        return true
    }

    static func isValidEmailAddress(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3, trimmed.count <= 254 else { return false }
        guard trimmed.range(of: #"[\r\n\s]"#, options: .regularExpression) == nil else { return false }
        guard trimmed.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil else {
            return false
        }
        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let local = String(parts[0])
        let domain = String(parts[1])
        guard !local.isEmpty, !domain.isEmpty else { return false }
        if local.hasPrefix(".") || local.hasSuffix(".") || local.contains("..") { return false }
        if domain.hasPrefix(".") || domain.hasSuffix(".") || domain.contains("..") { return false }
        return true
    }

    static func isValidDailyTime(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.range(of: #"^([01]\d|2[0-3]):([0-5]\d)$"#, options: .regularExpression) != nil
    }

    static func isValidSpeedLimit(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.range(of: #"^(0|[1-9]\d*[KMGkmg]?)$"#, options: .regularExpression) != nil
    }

    static func isValidIANATimeZone(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 100 else { return false }
        // Reject raw fixed offsets like +08:00 or -0500
        if trimmed.range(of: #"^[+-]\d{2}:?\d{2}$"#, options: .regularExpression) != nil {
            return false
        }
        // Reject offset aliases that Foundation accepts (GMT+8, UTC+8, GMT+0800) but Node Intl rejects
        if trimmed.range(of: #"^(?:GMT|UTC)[+-].*$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return false
        }
        guard let tz = TimeZone(identifier: trimmed) else { return false }
        // Reject any input that Foundation normalized to a fixed-offset GMT±HHMM zone
        if tz.identifier.range(of: #"^GMT[+-]\d{4}$"#, options: .regularExpression) != nil {
            return false
        }
        // Accept UTC, GMT, Foundation known zones, and modern Area/Location IANA aliases (e.g. Asia/Kolkata)
        return trimmed == "UTC"
            || trimmed == "GMT"
            || knownTimeZoneSet.contains(trimmed)
            || trimmed.contains("/")
    }

    static func detectDeviceTimeZone() -> String {
        let current = TimeZone.current.identifier
        return isValidIANATimeZone(current) ? current : "UTC"
    }

    static func validateDigestSchedule(_ config: DigestScheduleConfig, label: String) -> String? {
        if config.debounceMinutes < 0 || config.debounceMinutes > 1440 {
            return "\(label): quiet window must be a whole number between 0 and 1440 minutes."
        }
        if config.maxWaitMinutes < 0 || config.maxWaitMinutes > 1440 {
            return "\(label): max wait must be a whole number between 0 and 1440 minutes."
        }
        if config.maxWaitMinutes < config.debounceMinutes {
            return "\(label): max wait (\(config.maxWaitMinutes)m) must be greater than or equal to the quiet window (\(config.debounceMinutes)m)."
        }
        if config.intervalHours < 1 || config.intervalHours > 24 {
            return "\(label): interval must be a whole number between 1 and 24 hours."
        }
        if !isValidDailyTime(config.dailyTime) {
            return "\(label): daily send time must use 24-hour HH:MM format (for example 09:00 or 21:30)."
        }
        return nil
    }

    static func validateNotificationsSettingsDraft(_ draft: NotificationsSettingsDraft) -> String? {
        let trimmedFromAddress = draft.emailFromAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.emailEnabled && trimmedFromAddress.isEmpty {
            return "From Address is required when outbound email delivery is enabled."
        }
        if !trimmedFromAddress.isEmpty && !isValidEmailAddress(trimmedFromAddress) {
            return "From Address must be a valid email address (for example noreply@yourdomain.com)."
        }

        let trimmedFromName = draft.emailFromName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedFromName.count > 120 || trimmedFromName.range(of: #"[\r\n]"#, options: .regularExpression) != nil {
            return "From Name must be at most 120 characters without line breaks."
        }

        if draft.resendApiKeyInput.count > maxSecretLength {
            return "Resend API key must be at most \(maxSecretLength) characters."
        }

        let trimmedHost = draft.smtpHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedHost.count > 255 || trimmedHost.range(of: #"[\r\n\s]"#, options: .regularExpression) != nil {
            return "SMTP Host must be a valid hostname without spaces."
        }

        if draft.smtpPort < 1 || draft.smtpPort > 65535 {
            return "SMTP Port must be a whole number between 1 and 65535."
        }

        let trimmedUser = draft.smtpUser.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedUser.count > 255 || trimmedUser.range(of: #"[\r\n]"#, options: .regularExpression) != nil {
            return "SMTP Username must be at most 255 characters without line breaks."
        }

        if draft.smtpPassInput.count > maxSecretLength {
            return "SMTP Password must be at most \(maxSecretLength) characters."
        }

        let normalizedRecipients = normalizeAdminEmailRecipients(draft.adminEmailRecipients)
        if normalizedRecipients.count > maxAdminEmailRecipients {
            return "At most \(maxAdminEmailRecipients) static admin email recipients are allowed."
        }
        if let invalidRecipient = normalizedRecipients.first(where: { !isValidEmailAddress($0) }) {
            return "Invalid static admin recipient email address: \"\(invalidRecipient)\"."
        }

        if let adminDigestError = validateDigestSchedule(draft.adminDigest, label: "Admin digest schedule") {
            return adminDigestError
        }
        if let userDigestError = validateDigestSchedule(draft.userDigest, label: "User digest schedule") {
            return userDigestError
        }

        return nil
    }

    static func validateTestEmailDraft(_ draft: TestEmailDraft) -> String? {
        let trimmedTo = draft.to.trimmingCharacters(in: .whitespacesAndNewlines)
        if !isValidEmailAddress(trimmedTo) {
            return "Enter a valid recipient email address for the test email."
        }

        let trimmedFromAddress = draft.emailFromAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedFromAddress.isEmpty || !isValidEmailAddress(trimmedFromAddress) {
            return "Enter a valid From Address before sending a test email."
        }

        let trimmedFromName = draft.emailFromName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedFromName.count > 120 || trimmedFromName.range(of: #"[\r\n]"#, options: .regularExpression) != nil {
            return "From Name must be at most 120 characters without line breaks."
        }

        if draft.emailProvider == .resend && draft.resendApiKeyInput.count > maxSecretLength {
            return "Resend API key must be at most \(maxSecretLength) characters."
        }

        if draft.emailProvider == .smtp {
            let trimmedHost = draft.smtpHost.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedHost.isEmpty {
                return "Enter an SMTP Host before sending a test email via SMTP."
            }
            if trimmedHost.count > 255 || trimmedHost.range(of: #"[\r\n\s]"#, options: .regularExpression) != nil {
                return "SMTP Host must be a valid hostname without spaces."
            }
            if draft.smtpPort < 1 || draft.smtpPort > 65535 {
                return "SMTP Port must be a whole number between 1 and 65535."
            }
            let trimmedUser = draft.smtpUser.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedUser.count > 255 || trimmedUser.range(of: #"[\r\n]"#, options: .regularExpression) != nil {
                return "SMTP Username must be at most 255 characters without line breaks."
            }
            if draft.smtpPassInput.count > maxSecretLength {
                return "SMTP Password must be at most \(maxSecretLength) characters."
            }
        }

        return nil
    }

    static func validateLibraryRoots(_ roots: [LibraryRootDraft]) -> String? {
        if roots.count > 64 {
            return "At most 64 library roots are allowed."
        }
        var seenIDs: Set<String> = []
        for root in roots {
            let id = root.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = root.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let containerPath = root.containerPath.trimmingCharacters(in: .whitespacesAndNewlines)
            let jellyfinPath = root.jellyfinPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if id.isEmpty || id.count > 64 {
                return "Each library root requires an ID (1–64 characters)."
            }
            if !seenIDs.insert(id).inserted {
                return "Library root IDs must be unique (duplicate: \"\(id)\")."
            }
            if label.isEmpty || label.count > 120 {
                return "Each library root requires a label (1–120 characters)."
            }
            if containerPath.isEmpty || containerPath.count > 512 {
                return "Each library root requires a container path (1–512 characters)."
            }
            if containerPath.hasPrefix("/") && containerPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty {
                return "Library root container path cannot be \"/\"."
            }
            if jellyfinPath.count > 512 {
                return "Jellyfin path must be at most 512 characters."
            }
        }
        return nil
    }

    // MARK: - Speed Limit Helpers

    static func parseSpeedLimit(_ raw: String?) -> ParsedSpeedLimit {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "0" {
            return ParsedSpeedLimit(value: 0, unit: .megabytesPerSecond)
        }
        guard let regex = try? NSRegularExpression(pattern: #"^([1-9]\d*)([KMG])?$"#, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let amountRange = Range(match.range(at: 1), in: trimmed),
              let amount = Int(trimmed[amountRange]) else {
            return ParsedSpeedLimit(value: 0, unit: .megabytesPerSecond)
        }

        let unitStr: String
        if let unitRange = Range(match.range(at: 2), in: trimmed) {
            unitStr = trimmed[unitRange].uppercased()
        } else {
            unitStr = ""
        }

        switch unitStr {
        case "G":
            return ParsedSpeedLimit(value: amount * 1024, unit: .megabytesPerSecond)
        case "M":
            return ParsedSpeedLimit(value: amount, unit: .megabytesPerSecond)
        case "K":
            return ParsedSpeedLimit(value: amount, unit: .kilobytesPerSecond)
        default:
            if amount >= 1024 * 1024 {
                return ParsedSpeedLimit(
                    value: max(1, Int((Double(amount) / Double(1024 * 1024)).rounded())),
                    unit: .megabytesPerSecond
                )
            }
            return ParsedSpeedLimit(
                value: max(1, Int((Double(amount) / 1024.0).rounded())),
                unit: .kilobytesPerSecond
            )
        }
    }

    static func formatSpeedLimitSetting(value: Int, unit: SpeedLimitUnit) -> String {
        let clean = max(0, value)
        guard clean > 0 else { return "0" }
        return "\(clean)\(unit.rawValue)"
    }

    static func canSelectLibraryRootPath(_ rawPath: String?) -> Bool {
        guard let rawPath else { return false }
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else { return false }
        return !trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty
    }

    static func defaultLibraryRootLabel(for containerPath: String) -> String {
        let segment = containerPath.split(separator: "/").last.map(String.init) ?? "Media"
        return segment.isEmpty
            ? "Media"
            : segment.prefix(1).uppercased() + segment.dropFirst()
    }

    static func makeLibraryRootDraft(
        containerPath: String,
        existingIds: [String]
    ) -> LibraryRootDraft {
        let trimmedPath = containerPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = defaultLibraryRootLabel(for: trimmedPath)
        let id = slugifyRootId(label, existingIds: existingIds)
        return LibraryRootDraft(
            id: id,
            label: label,
            containerPath: trimmedPath,
            jellyfinPath: ""
        )
    }

    static func applyPickedContainerPath(
        _ selectedPath: String,
        to draft: inout LibraryRootDraft,
        existingIds: [String],
        allowAutoSlug: Bool
    ) {
        let trimmedPath = selectedPath.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.containerPath = trimmedPath
        guard !trimmedPath.isEmpty else { return }

        if draft.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            draft.label = defaultLibraryRootLabel(for: trimmedPath)
        }

        let hasBlankID = draft.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasBlankID || allowAutoSlug {
            let labelTrimmed = draft.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let source = labelTrimmed.isEmpty ? defaultLibraryRootLabel(for: trimmedPath) : labelTrimmed
            draft.id = slugifyRootId(source, existingIds: existingIds)
        }
    }

    static func makeDetectedRootDraft(
        from root: MediaRootInfo,
        existingIds: [String]
    ) -> LibraryRootDraft {
        makeLibraryRootDraft(containerPath: root.path, existingIds: existingIds)
    }

    static func speedLimitToKbps(value: Int, unit: SpeedLimitUnit) -> Int {
        let clean = max(0, value)
        guard clean > 0 else { return 0 }
        return unit == .megabytesPerSecond ? clean * 1024 : clean
    }

    static func perFileSpeedExceedsTotal(
        perFileValue: Int,
        perFileUnit: SpeedLimitUnit,
        totalValue: Int,
        totalUnit: SpeedLimitUnit
    ) -> Bool {
        let perFileKbps = speedLimitToKbps(value: perFileValue, unit: perFileUnit)
        let totalKbps = speedLimitToKbps(value: totalValue, unit: totalUnit)
        return perFileKbps > 0 && totalKbps > 0 && perFileKbps > totalKbps
    }

    // MARK: - Payload Builders

    static func buildStreamAddonUpdatePayload(_ draft: StreamAddonDraft) -> UpdateSettingsPayload {
        var payload = UpdateSettingsPayload()
        payload.cachedOnlyDefault = draft.cachedOnlyDefault

        let trimmedUrl = draft.manifestUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.clearManifestUrl {
            payload.clearAIOStreamsUrl = true
        } else if !trimmedUrl.isEmpty {
            payload.aiostreamsManifestUrl = trimmedUrl
        }
        return payload
    }

    static func buildJellyfinUpdatePayload(_ draft: JellyfinDraft) -> UpdateSettingsPayload {
        var payload = UpdateSettingsPayload()
        payload.jellyfinEnabled = draft.jellyfinEnabled

        let trimmedUrl = draft.jellyfinUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        payload.jellyfinUrl = trimmedUrl.isEmpty ? .clear : .value(trimmedUrl)

        let trimmedKey = draft.apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.clearApiKey {
            payload.clearJellyfinApiKey = true
        } else if !trimmedKey.isEmpty {
            payload.jellyfinApiKey = trimmedKey
        }

        if let excludedIds = draft.jellyfinExcludedLibraryIds {
            payload.jellyfinExcludedLibraryIds = normalizeExcludedLibraryIds(excludedIds)
        }
        if let excludedTags = draft.jellyfinExcludedTags {
            payload.jellyfinExcludedTags = normalizeExcludedTags(excludedTags)
        }
        if let roots = draft.libraryRoots {
            payload.libraryRoots = roots.map { root in
                let id = root.id.trimmingCharacters(in: .whitespacesAndNewlines)
                let label = root.label.trimmingCharacters(in: .whitespacesAndNewlines)
                let containerPath = root.containerPath.trimmingCharacters(in: .whitespacesAndNewlines)
                let jellyfinPath = root.jellyfinPath.trimmingCharacters(in: .whitespacesAndNewlines)
                return LibraryRootSetting(
                    id: id,
                    label: label,
                    containerPath: containerPath,
                    jellyfinPath: jellyfinPath.isEmpty ? nil : jellyfinPath
                )
            }
        }
        return payload
    }

    static func buildDownloaderUpdatePayload(_ draft: DownloaderDraft) -> UpdateSettingsPayload {
        var payload = UpdateSettingsPayload()
        payload.maxConcurrentDownloads = draft.maxConcurrentDownloads
        payload.downloadSplit = draft.downloadSplit
        let speed = draft.downloadSpeedLimit.trimmingCharacters(in: .whitespacesAndNewlines)
        payload.downloadSpeedLimit = speed.isEmpty ? "0" : speed
        if let perFileRaw = draft.downloadPerFileSpeedLimit {
            let perFile = perFileRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            payload.downloadPerFileSpeedLimit = perFile.isEmpty ? "0" : perFile
        }
        if let naming = draft.jellyfinNamingEnabled {
            payload.jellyfinNamingEnabled = naming
        }
        return payload
    }

    static func buildCreditsSettingsUpdatePayload(_ draft: CreditsSettingsDraft) -> UpdateSettingsPayload {
        var payload = UpdateSettingsPayload()
        payload.creditsEnabled = draft.creditsEnabled
        payload.defaultDailyCredits = max(minDailyCredits, min(maxDailyCredits, draft.defaultDailyCredits))
        let trimmedTz = draft.serverTimezone.trimmingCharacters(in: .whitespacesAndNewlines)
        payload.serverTimezone = trimmedTz.isEmpty ? "UTC" : trimmedTz
        return payload
    }

    static func buildNotificationsSettingsUpdatePayload(_ draft: NotificationsSettingsDraft) -> UpdateSettingsPayload {
        let trimmedFromAddress = draft.emailFromAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedFromName = draft.emailFromName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedHost = draft.smtpHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUser = draft.smtpUser.trimmingCharacters(in: .whitespacesAndNewlines)

        var payload = UpdateSettingsPayload()
        payload.emailEnabled = draft.emailEnabled
        payload.emailProvider = draft.emailProvider
        payload.emailFromAddress = trimmedFromAddress.isEmpty ? .clear : .value(trimmedFromAddress)
        payload.emailFromName = trimmedFromName.isEmpty ? "bro-watch" : trimmedFromName
        payload.smtpHost = trimmedHost.isEmpty ? .clear : .value(trimmedHost)
        payload.smtpPort = draft.smtpPort
        payload.smtpSecure = draft.smtpSecure
        payload.smtpUser = trimmedUser.isEmpty ? .clear : .value(trimmedUser)
        payload.adminEmailRecipients = normalizeAdminEmailRecipients(draft.adminEmailRecipients)
        payload.adminDigest = DigestScheduleConfig(
            mode: draft.adminDigest.mode,
            debounceMinutes: draft.adminDigest.debounceMinutes,
            maxWaitMinutes: draft.adminDigest.maxWaitMinutes,
            intervalHours: draft.adminDigest.intervalHours,
            dailyTime: draft.adminDigest.dailyTime.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        payload.userDigest = DigestScheduleConfig(
            mode: draft.userDigest.mode,
            debounceMinutes: draft.userDigest.debounceMinutes,
            maxWaitMinutes: draft.userDigest.maxWaitMinutes,
            intervalHours: draft.userDigest.intervalHours,
            dailyTime: draft.userDigest.dailyTime.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        payload.suppressEmailIfReadInApp = draft.suppressEmailIfReadInApp
        payload.notifyAdminOnDownloadFailed = draft.notifyAdminOnDownloadFailed

        let trimmedResendKey = draft.resendApiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.clearResendApiKey {
            payload.clearResendApiKey = true
        } else if !trimmedResendKey.isEmpty {
            payload.resendApiKey = trimmedResendKey
        }

        let trimmedSmtpPass = draft.smtpPassInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.clearSmtpPassword {
            payload.clearSmtpPassword = true
        } else if !trimmedSmtpPass.isEmpty {
            payload.smtpPass = trimmedSmtpPass
        }

        return payload
    }

    static func buildTestManifestPayload(_ candidateUrl: String) -> TestManifestPayload {
        let trimmed = candidateUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        return TestManifestPayload(manifestUrl: trimmed.isEmpty ? nil : trimmed)
    }

    static func buildTestJellyfinPayload(
        jellyfinUrl: String,
        candidateApiKey: String
    ) -> TestJellyfinPayload {
        let trimmedUrl = jellyfinUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = candidateApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return TestJellyfinPayload(
            jellyfinUrl: trimmedUrl.isEmpty ? nil : trimmedUrl,
            jellyfinApiKey: trimmedKey.isEmpty ? nil : trimmedKey
        )
    }

    static func buildTestEmailPayload(_ draft: TestEmailDraft) -> TestEmailPayload {
        let trimmedFromAddress = draft.emailFromAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedFromName = draft.emailFromName.trimmingCharacters(in: .whitespacesAndNewlines)

        var payload = TestEmailPayload(
            to: draft.to.trimmingCharacters(in: .whitespacesAndNewlines),
            emailProvider: draft.emailProvider,
            emailFromAddress: trimmedFromAddress.isEmpty ? .clear : .value(trimmedFromAddress),
            emailFromName: trimmedFromName.isEmpty ? "bro-watch" : trimmedFromName
        )

        if draft.emailProvider == .resend {
            let trimmedKey = draft.resendApiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
            if draft.clearResendApiKey {
                payload.clearResendApiKey = true
            } else if !trimmedKey.isEmpty {
                payload.resendApiKey = trimmedKey
            }
        } else {
            let trimmedHost = draft.smtpHost.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedUser = draft.smtpUser.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedPass = draft.smtpPassInput.trimmingCharacters(in: .whitespacesAndNewlines)
            payload.smtpHost = trimmedHost.isEmpty ? .clear : .value(trimmedHost)
            payload.smtpPort = draft.smtpPort
            payload.smtpSecure = draft.smtpSecure
            payload.smtpUser = trimmedUser.isEmpty ? .clear : .value(trimmedUser)
            if draft.clearSmtpPassword {
                payload.clearSmtpPassword = true
            } else if !trimmedPass.isEmpty {
                payload.smtpPass = trimmedPass
            }
        }

        return payload
    }

    // MARK: - OpenSubtitles Helpers & Payloads

    static func isValidSubtitleLanguageCode(_ raw: String) -> Bool {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard cleaned.count >= 2, cleaned.count <= 12 else { return false }
        return cleaned.range(of: #"^[a-z]{2,3}(?:-[a-z0-9]{2,4})?$"#, options: .regularExpression) != nil
    }

    static func normalizeSubtitlePreferredLanguages(_ languages: [String]) -> [String] {
        var seen: Set<String> = []
        var normalized: [String] = []
        for raw in languages {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard isValidSubtitleLanguageCode(cleaned), seen.insert(cleaned).inserted else { continue }
            normalized.append(cleaned)
        }
        return normalized
    }

    static func parseSubtitleLanguagesInput(_ rawInput: String) -> (valid: [String], invalid: [String]) {
        let separators = CharacterSet(charactersIn: "\n\r,; \t")
        let tokens = rawInput
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        var valid: [String] = []
        var invalid: [String] = []
        var seen: Set<String> = []

        for token in tokens {
            if !isValidSubtitleLanguageCode(token) {
                invalid.append(token)
                continue
            }
            if seen.insert(token).inserted {
                valid.append(token)
            }
        }
        return (valid: valid, invalid: invalid)
    }

    static func validateOpenSubtitlesDraft(_ draft: OpenSubtitlesDraft) -> String? {
        if draft.apiKeyInput.count > maxSecretLength {
            return "OpenSubtitles API key must be at most \(maxSecretLength) characters."
        }

        let trimmedUsername = draft.username.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedUsername.count > 255 || trimmedUsername.range(of: #"[\r\n]"#, options: .regularExpression) != nil {
            return "OpenSubtitles username must be at most 255 characters without line breaks."
        }

        if draft.passwordInput.count > maxSecretLength {
            return "OpenSubtitles password must be at most \(maxSecretLength) characters."
        }

        let trimmedLangs = draft.preferredLanguages
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        if let invalidLang = trimmedLangs.first(where: { !isValidSubtitleLanguageCode($0) }) {
            return "Invalid subtitle language code \"\(invalidLang)\". Use ISO codes such as en, zh-cn, zh-tw, es, or ja."
        }

        let uniqueLangs = normalizeSubtitlePreferredLanguages(trimmedLangs)
        if uniqueLangs.count > maxSubtitlePreferredLanguages {
            return "At most \(maxSubtitlePreferredLanguages) preferred subtitle languages are allowed."
        }

        return nil
    }

    static func buildOpenSubtitlesUpdatePayload(_ draft: OpenSubtitlesDraft) -> UpdateSettingsPayload {
        let trimmedUsername = draft.username.trimmingCharacters(in: .whitespacesAndNewlines)
        var payload = UpdateSettingsPayload()
        payload.opensubtitlesUsername = trimmedUsername.isEmpty ? .clear : .value(trimmedUsername)
        payload.subtitlePreferredLanguages = normalizeSubtitlePreferredLanguages(draft.preferredLanguages)

        let trimmedApiKey = draft.apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.clearApiKey {
            payload.clearOpensubtitlesApiKey = true
        } else if !trimmedApiKey.isEmpty {
            payload.opensubtitlesApiKey = trimmedApiKey
        }

        let trimmedPassword = draft.passwordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.clearPassword {
            payload.clearOpensubtitlesPassword = true
        } else if !trimmedPassword.isEmpty {
            payload.opensubtitlesPassword = trimmedPassword
        }

        return payload
    }

    static func buildTestOpenSubtitlesPayload(_ draft: TestOpenSubtitlesDraft) -> TestOpenSubtitlesPayload {
        let trimmedUsername = draft.username.trimmingCharacters(in: .whitespacesAndNewlines)
        var payload = TestOpenSubtitlesPayload(
            opensubtitlesUsername: trimmedUsername.isEmpty ? .clear : .value(trimmedUsername)
        )

        let trimmedApiKey = draft.apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.clearApiKey {
            payload.clearOpensubtitlesApiKey = true
        } else if !trimmedApiKey.isEmpty {
            payload.opensubtitlesApiKey = trimmedApiKey
        }

        let trimmedPassword = draft.passwordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.clearPassword {
            payload.clearOpensubtitlesPassword = true
        } else if !trimmedPassword.isEmpty {
            payload.opensubtitlesPassword = trimmedPassword
        }

        return payload
    }

    // MARK: - OpenList Helpers & Payloads

    static func validateOpenListDraft(_ draft: OpenListDraft) -> String? {
        let trimmedUrl = draft.openlistUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedUrl.isEmpty && !isValidHTTPURL(trimmedUrl) {
            return "OpenList URL must be a valid http:// or https:// address."
        }

        let trimmedToken = draft.tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.tokenInput.count > maxSecretLength {
            return "OpenList token must be at most \(maxSecretLength) characters."
        }
        if draft.clearToken && !trimmedToken.isEmpty {
            return "Cannot set a new OpenList token and clear the stored token at the same time."
        }

        return nil
    }

    static func validateTestOpenListDraft(_ draft: TestOpenListDraft) -> String? {
        let trimmedUrl = draft.openlistUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedUrl.isEmpty && !isValidHTTPURL(trimmedUrl) {
            return "OpenList URL must be a valid http:// or https:// address."
        }

        let trimmedToken = draft.tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.tokenInput.count > maxSecretLength {
            return "OpenList token must be at most \(maxSecretLength) characters."
        }
        if draft.clearToken && !trimmedToken.isEmpty {
            return "Cannot set a new OpenList token and clear the stored token at the same time."
        }

        return nil
    }

    static func buildOpenListUpdatePayload(_ draft: OpenListDraft) -> UpdateSettingsPayload {
        let trimmedUrl = draft.openlistUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedUrl = trimmedUrl.replacingOccurrences(of: #"/+$"#, with: "", options: .regularExpression)

        var payload = UpdateSettingsPayload()
        payload.openlistEnabled = draft.openlistEnabled
        payload.openlistUrl = normalizedUrl.isEmpty ? .clear : .value(normalizedUrl)
        payload.openlistDownloadMode = draft.openlistDownloadMode

        let trimmedToken = draft.tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.clearToken {
            payload.clearOpenlistToken = true
        } else if !trimmedToken.isEmpty {
            payload.openlistToken = trimmedToken
        }

        return payload
    }

    static func buildTestOpenListPayload(_ draft: TestOpenListDraft) -> TestOpenListPayload {
        let trimmedUrl = draft.openlistUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedUrl = trimmedUrl.replacingOccurrences(of: #"/+$"#, with: "", options: .regularExpression)

        var payload = TestOpenListPayload(
            openlistUrl: normalizedUrl.isEmpty ? .clear : .value(normalizedUrl)
        )

        let trimmedToken = draft.tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.clearToken {
            payload.clearOpenlistToken = true
        } else if !trimmedToken.isEmpty {
            payload.openlistToken = trimmedToken
        }

        return payload
    }
}
