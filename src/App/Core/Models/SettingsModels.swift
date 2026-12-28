import Foundation

enum EmailProviderId: String, Codable, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case resend
    case smtp

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .resend: "Resend"
        case .smtp: "SMTP"
        }
    }
}

enum DigestMode: String, Codable, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case debounce
    case interval
    case daily

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .debounce: "Debounce"
        case .interval: "Interval"
        case .daily: "Daily"
        }
    }
}

enum OpenListDownloadMode: String, Codable, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case proxy
    case direct

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .proxy: "Local Proxy"
        case .direct: "Direct URL"
        }
    }

    var shortDescription: String {
        switch self {
        case .proxy: "Streams through OpenList /p/ proxy (recommended for Baidu & Quark)."
        case .direct: "Uses OpenList raw_url and storage headers directly."
        }
    }
}

struct DigestScheduleConfig: Codable, Equatable, Sendable {
    var mode: DigestMode
    var debounceMinutes: Int
    var maxWaitMinutes: Int
    var intervalHours: Int
    var dailyTime: String
}

struct LibraryRootSetting: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let containerPath: String
    let jellyfinPath: String?

    private enum CodingKeys: String, CodingKey {
        case id, label, containerPath, jellyfinPath
    }

    init(id: String, label: String, containerPath: String, jellyfinPath: String? = nil) {
        self.id = id
        self.label = label
        self.containerPath = containerPath
        self.jellyfinPath = jellyfinPath
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(label, forKey: .label)
        try container.encode(containerPath, forKey: .containerPath)
        if let jellyfinPath, !jellyfinPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try container.encode(jellyfinPath, forKey: .jellyfinPath)
        }
    }
}

struct PublicSettings: Codable, Equatable, Sendable {
    let hasAIOStreamsUrl: Bool
    let aiostreamsHostHint: String?
    let jellyfinEnabled: Bool
    let jellyfinUrl: String?
    let hasJellyfinApiKey: Bool
    let jellyfinNamingEnabled: Bool
    let jellyfinExcludedLibraryIds: [String]
    let jellyfinExcludedTags: [String]
    let libraryRoots: [LibraryRootSetting]
    let maxConcurrentDownloads: Int
    let downloadSplit: Int
    let downloadSpeedLimit: String
    let downloadPerFileSpeedLimit: String
    let cachedOnlyDefault: Bool
    let creditsEnabled: Bool
    let defaultDailyCredits: Int
    let serverTimezone: String
    let emailEnabled: Bool
    let emailProvider: EmailProviderId
    let emailFromAddress: String?
    let emailFromName: String
    let hasResendApiKey: Bool
    let smtpHost: String?
    let smtpPort: Int
    let smtpSecure: Bool
    let smtpUser: String?
    let hasSmtpPassword: Bool
    let adminEmailRecipients: [String]
    let adminDigest: DigestScheduleConfig
    let userDigest: DigestScheduleConfig
    let suppressEmailIfReadInApp: Bool
    let notifyAdminOnDownloadFailed: Bool
    let hasOpensubtitlesApiKey: Bool
    let opensubtitlesUsername: String?
    let hasOpensubtitlesPassword: Bool
    let subtitlePreferredLanguages: [String]
    let openlistEnabled: Bool
    let openlistUrl: String?
    let hasOpenlistToken: Bool
    let openlistDownloadMode: OpenListDownloadMode

    init(
        hasAIOStreamsUrl: Bool,
        aiostreamsHostHint: String?,
        jellyfinEnabled: Bool,
        jellyfinUrl: String?,
        hasJellyfinApiKey: Bool,
        jellyfinNamingEnabled: Bool,
        jellyfinExcludedLibraryIds: [String],
        jellyfinExcludedTags: [String],
        libraryRoots: [LibraryRootSetting],
        maxConcurrentDownloads: Int,
        downloadSplit: Int,
        downloadSpeedLimit: String,
        downloadPerFileSpeedLimit: String,
        cachedOnlyDefault: Bool,
        creditsEnabled: Bool,
        defaultDailyCredits: Int,
        serverTimezone: String,
        emailEnabled: Bool,
        emailProvider: EmailProviderId,
        emailFromAddress: String?,
        emailFromName: String,
        hasResendApiKey: Bool,
        smtpHost: String?,
        smtpPort: Int,
        smtpSecure: Bool,
        smtpUser: String?,
        hasSmtpPassword: Bool,
        adminEmailRecipients: [String],
        adminDigest: DigestScheduleConfig,
        userDigest: DigestScheduleConfig,
        suppressEmailIfReadInApp: Bool,
        notifyAdminOnDownloadFailed: Bool,
        hasOpensubtitlesApiKey: Bool = false,
        opensubtitlesUsername: String? = nil,
        hasOpensubtitlesPassword: Bool = false,
        subtitlePreferredLanguages: [String] = SettingsPayloadBuilder.defaultSubtitlePreferredLanguages,
        openlistEnabled: Bool = false,
        openlistUrl: String? = nil,
        hasOpenlistToken: Bool = false,
        openlistDownloadMode: OpenListDownloadMode = .proxy
    ) {
        self.hasAIOStreamsUrl = hasAIOStreamsUrl
        self.aiostreamsHostHint = aiostreamsHostHint
        self.jellyfinEnabled = jellyfinEnabled
        self.jellyfinUrl = jellyfinUrl
        self.hasJellyfinApiKey = hasJellyfinApiKey
        self.jellyfinNamingEnabled = jellyfinNamingEnabled
        self.jellyfinExcludedLibraryIds = jellyfinExcludedLibraryIds
        self.jellyfinExcludedTags = jellyfinExcludedTags
        self.libraryRoots = libraryRoots
        self.maxConcurrentDownloads = maxConcurrentDownloads
        self.downloadSplit = downloadSplit
        self.downloadSpeedLimit = downloadSpeedLimit
        self.downloadPerFileSpeedLimit = downloadPerFileSpeedLimit
        self.cachedOnlyDefault = cachedOnlyDefault
        self.creditsEnabled = creditsEnabled
        self.defaultDailyCredits = defaultDailyCredits
        self.serverTimezone = serverTimezone
        self.emailEnabled = emailEnabled
        self.emailProvider = emailProvider
        self.emailFromAddress = emailFromAddress
        self.emailFromName = emailFromName
        self.hasResendApiKey = hasResendApiKey
        self.smtpHost = smtpHost
        self.smtpPort = smtpPort
        self.smtpSecure = smtpSecure
        self.smtpUser = smtpUser
        self.hasSmtpPassword = hasSmtpPassword
        self.adminEmailRecipients = adminEmailRecipients
        self.adminDigest = adminDigest
        self.userDigest = userDigest
        self.suppressEmailIfReadInApp = suppressEmailIfReadInApp
        self.notifyAdminOnDownloadFailed = notifyAdminOnDownloadFailed
        self.hasOpensubtitlesApiKey = hasOpensubtitlesApiKey
        self.opensubtitlesUsername = opensubtitlesUsername
        self.hasOpensubtitlesPassword = hasOpensubtitlesPassword
        self.subtitlePreferredLanguages = subtitlePreferredLanguages
        self.openlistEnabled = openlistEnabled
        self.openlistUrl = openlistUrl
        self.hasOpenlistToken = hasOpenlistToken
        self.openlistDownloadMode = openlistDownloadMode
    }

    private enum CodingKeys: String, CodingKey {
        case hasAIOStreamsUrl, aiostreamsHostHint
        case jellyfinEnabled, jellyfinUrl, hasJellyfinApiKey, jellyfinNamingEnabled
        case jellyfinExcludedLibraryIds, jellyfinExcludedTags, libraryRoots
        case maxConcurrentDownloads, downloadSplit, downloadSpeedLimit, downloadPerFileSpeedLimit
        case cachedOnlyDefault
        case creditsEnabled, defaultDailyCredits, serverTimezone
        case emailEnabled, emailProvider, emailFromAddress, emailFromName
        case hasResendApiKey, smtpHost, smtpPort, smtpSecure, smtpUser, hasSmtpPassword
        case adminEmailRecipients, adminDigest, userDigest
        case suppressEmailIfReadInApp, notifyAdminOnDownloadFailed
        case hasOpensubtitlesApiKey, opensubtitlesUsername, hasOpensubtitlesPassword, subtitlePreferredLanguages
        case openlistEnabled, openlistUrl, hasOpenlistToken, openlistDownloadMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hasAIOStreamsUrl = (try? c.decodeIfPresent(Bool.self, forKey: .hasAIOStreamsUrl)) ?? false
        aiostreamsHostHint = try? c.decodeIfPresent(String.self, forKey: .aiostreamsHostHint)
        jellyfinEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .jellyfinEnabled)) ?? false
        jellyfinUrl = try? c.decodeIfPresent(String.self, forKey: .jellyfinUrl)
        hasJellyfinApiKey = (try? c.decodeIfPresent(Bool.self, forKey: .hasJellyfinApiKey)) ?? false
        jellyfinNamingEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .jellyfinNamingEnabled)) ?? true
        jellyfinExcludedLibraryIds = (try? c.decodeIfPresent([String].self, forKey: .jellyfinExcludedLibraryIds)) ?? []
        jellyfinExcludedTags = (try? c.decodeIfPresent([String].self, forKey: .jellyfinExcludedTags)) ?? []
        libraryRoots = (try? c.decodeIfPresent([LibraryRootSetting].self, forKey: .libraryRoots)) ?? []
        maxConcurrentDownloads = (try? c.decodeIfPresent(Int.self, forKey: .maxConcurrentDownloads)) ?? 3
        downloadSplit = (try? c.decodeIfPresent(Int.self, forKey: .downloadSplit)) ?? 16
        downloadSpeedLimit = (try? c.decodeIfPresent(String.self, forKey: .downloadSpeedLimit)) ?? "0"
        downloadPerFileSpeedLimit = (try? c.decodeIfPresent(String.self, forKey: .downloadPerFileSpeedLimit)) ?? "0"
        cachedOnlyDefault = (try? c.decodeIfPresent(Bool.self, forKey: .cachedOnlyDefault)) ?? true
        creditsEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .creditsEnabled)) ?? false
        defaultDailyCredits = (try? c.decodeIfPresent(Int.self, forKey: .defaultDailyCredits)) ?? 5
        serverTimezone = (try? c.decodeIfPresent(String.self, forKey: .serverTimezone)) ?? "UTC"
        emailEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .emailEnabled)) ?? false
        emailProvider = (try? c.decodeIfPresent(EmailProviderId.self, forKey: .emailProvider)) ?? .resend
        emailFromAddress = try? c.decodeIfPresent(String.self, forKey: .emailFromAddress)
        emailFromName = (try? c.decodeIfPresent(String.self, forKey: .emailFromName)) ?? "bro-watch"
        hasResendApiKey = (try? c.decodeIfPresent(Bool.self, forKey: .hasResendApiKey)) ?? false
        smtpHost = try? c.decodeIfPresent(String.self, forKey: .smtpHost)
        smtpPort = (try? c.decodeIfPresent(Int.self, forKey: .smtpPort)) ?? 587
        smtpSecure = (try? c.decodeIfPresent(Bool.self, forKey: .smtpSecure)) ?? false
        smtpUser = try? c.decodeIfPresent(String.self, forKey: .smtpUser)
        hasSmtpPassword = (try? c.decodeIfPresent(Bool.self, forKey: .hasSmtpPassword)) ?? false
        adminEmailRecipients = (try? c.decodeIfPresent([String].self, forKey: .adminEmailRecipients)) ?? []
        adminDigest = (try? c.decodeIfPresent(DigestScheduleConfig.self, forKey: .adminDigest))
            ?? SettingsPayloadBuilder.defaultAdminDigest
        userDigest = (try? c.decodeIfPresent(DigestScheduleConfig.self, forKey: .userDigest))
            ?? SettingsPayloadBuilder.defaultUserDigest
        suppressEmailIfReadInApp = (try? c.decodeIfPresent(Bool.self, forKey: .suppressEmailIfReadInApp)) ?? true
        notifyAdminOnDownloadFailed = (try? c.decodeIfPresent(Bool.self, forKey: .notifyAdminOnDownloadFailed)) ?? false
        hasOpensubtitlesApiKey = (try? c.decodeIfPresent(Bool.self, forKey: .hasOpensubtitlesApiKey)) ?? false
        opensubtitlesUsername = try? c.decodeIfPresent(String.self, forKey: .opensubtitlesUsername)
        hasOpensubtitlesPassword = (try? c.decodeIfPresent(Bool.self, forKey: .hasOpensubtitlesPassword)) ?? false
        subtitlePreferredLanguages = (try? c.decodeIfPresent([String].self, forKey: .subtitlePreferredLanguages))
            ?? SettingsPayloadBuilder.defaultSubtitlePreferredLanguages
        openlistEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .openlistEnabled)) ?? false
        openlistUrl = try? c.decodeIfPresent(String.self, forKey: .openlistUrl)
        hasOpenlistToken = (try? c.decodeIfPresent(Bool.self, forKey: .hasOpenlistToken)) ?? false
        openlistDownloadMode = (try? c.decodeIfPresent(OpenListDownloadMode.self, forKey: .openlistDownloadMode)) ?? .proxy
    }
}

struct SettingsResponse: Codable, Equatable, Sendable {
    let settings: PublicSettings
}

struct UpdateSettingsPayload: Encodable, Equatable, Sendable {
    var aiostreamsManifestUrl: String?
    var clearAIOStreamsUrl: Bool?
    var jellyfinEnabled: Bool?
    var jellyfinUrl: NullablePatch<String> = .unchanged
    var jellyfinApiKey: String?
    var clearJellyfinApiKey: Bool?
    var jellyfinNamingEnabled: Bool?
    var jellyfinExcludedLibraryIds: [String]?
    var jellyfinExcludedTags: [String]?
    var libraryRoots: [LibraryRootSetting]?
    var maxConcurrentDownloads: Int?
    var downloadSplit: Int?
    var downloadSpeedLimit: String?
    var downloadPerFileSpeedLimit: String?
    var cachedOnlyDefault: Bool?
    var creditsEnabled: Bool?
    var defaultDailyCredits: Int?
    var serverTimezone: String?
    var emailEnabled: Bool?
    var emailProvider: EmailProviderId?
    var emailFromAddress: NullablePatch<String> = .unchanged
    var emailFromName: String?
    var resendApiKey: String?
    var clearResendApiKey: Bool?
    var smtpHost: NullablePatch<String> = .unchanged
    var smtpPort: Int?
    var smtpSecure: Bool?
    var smtpUser: NullablePatch<String> = .unchanged
    var smtpPass: String?
    var clearSmtpPassword: Bool?
    var adminEmailRecipients: [String]?
    var adminDigest: DigestScheduleConfig?
    var userDigest: DigestScheduleConfig?
    var suppressEmailIfReadInApp: Bool?
    var notifyAdminOnDownloadFailed: Bool?
    var opensubtitlesApiKey: String?
    var clearOpensubtitlesApiKey: Bool?
    var opensubtitlesUsername: NullablePatch<String> = .unchanged
    var opensubtitlesPassword: String?
    var clearOpensubtitlesPassword: Bool?
    var subtitlePreferredLanguages: [String]?
    var openlistEnabled: Bool?
    var openlistUrl: NullablePatch<String> = .unchanged
    var openlistToken: String?
    var clearOpenlistToken: Bool?
    var openlistDownloadMode: OpenListDownloadMode?

    private enum CodingKeys: String, CodingKey {
        case aiostreamsManifestUrl, clearAIOStreamsUrl
        case jellyfinEnabled, jellyfinUrl, jellyfinApiKey, clearJellyfinApiKey
        case jellyfinNamingEnabled, jellyfinExcludedLibraryIds, jellyfinExcludedTags, libraryRoots
        case maxConcurrentDownloads, downloadSplit, downloadSpeedLimit, downloadPerFileSpeedLimit
        case cachedOnlyDefault
        case creditsEnabled, defaultDailyCredits, serverTimezone
        case emailEnabled, emailProvider, emailFromAddress, emailFromName
        case resendApiKey, clearResendApiKey
        case smtpHost, smtpPort, smtpSecure, smtpUser, smtpPass, clearSmtpPassword
        case adminEmailRecipients, adminDigest, userDigest
        case suppressEmailIfReadInApp, notifyAdminOnDownloadFailed
        case opensubtitlesApiKey, clearOpensubtitlesApiKey
        case opensubtitlesUsername, opensubtitlesPassword, clearOpensubtitlesPassword
        case subtitlePreferredLanguages
        case openlistEnabled, openlistUrl, openlistToken, clearOpenlistToken, openlistDownloadMode
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)

        if let aiostreamsManifestUrl { try c.encode(aiostreamsManifestUrl, forKey: .aiostreamsManifestUrl) }
        if let clearAIOStreamsUrl { try c.encode(clearAIOStreamsUrl, forKey: .clearAIOStreamsUrl) }

        if let jellyfinEnabled { try c.encode(jellyfinEnabled, forKey: .jellyfinEnabled) }
        try encodeNullablePatch(jellyfinUrl, into: &c, forKey: .jellyfinUrl)
        if let jellyfinApiKey { try c.encode(jellyfinApiKey, forKey: .jellyfinApiKey) }
        if let clearJellyfinApiKey { try c.encode(clearJellyfinApiKey, forKey: .clearJellyfinApiKey) }

        if let jellyfinNamingEnabled { try c.encode(jellyfinNamingEnabled, forKey: .jellyfinNamingEnabled) }
        if let jellyfinExcludedLibraryIds { try c.encode(jellyfinExcludedLibraryIds, forKey: .jellyfinExcludedLibraryIds) }
        if let jellyfinExcludedTags { try c.encode(jellyfinExcludedTags, forKey: .jellyfinExcludedTags) }
        if let libraryRoots { try c.encode(libraryRoots, forKey: .libraryRoots) }

        if let maxConcurrentDownloads { try c.encode(maxConcurrentDownloads, forKey: .maxConcurrentDownloads) }
        if let downloadSplit { try c.encode(downloadSplit, forKey: .downloadSplit) }
        if let downloadSpeedLimit { try c.encode(downloadSpeedLimit, forKey: .downloadSpeedLimit) }
        if let downloadPerFileSpeedLimit { try c.encode(downloadPerFileSpeedLimit, forKey: .downloadPerFileSpeedLimit) }

        if let cachedOnlyDefault { try c.encode(cachedOnlyDefault, forKey: .cachedOnlyDefault) }

        if let creditsEnabled { try c.encode(creditsEnabled, forKey: .creditsEnabled) }
        if let defaultDailyCredits { try c.encode(defaultDailyCredits, forKey: .defaultDailyCredits) }
        if let serverTimezone { try c.encode(serverTimezone, forKey: .serverTimezone) }

        if let emailEnabled { try c.encode(emailEnabled, forKey: .emailEnabled) }
        if let emailProvider { try c.encode(emailProvider, forKey: .emailProvider) }
        try encodeNullablePatch(emailFromAddress, into: &c, forKey: .emailFromAddress)
        if let emailFromName { try c.encode(emailFromName, forKey: .emailFromName) }

        if let resendApiKey { try c.encode(resendApiKey, forKey: .resendApiKey) }
        if let clearResendApiKey { try c.encode(clearResendApiKey, forKey: .clearResendApiKey) }

        try encodeNullablePatch(smtpHost, into: &c, forKey: .smtpHost)
        if let smtpPort { try c.encode(smtpPort, forKey: .smtpPort) }
        if let smtpSecure { try c.encode(smtpSecure, forKey: .smtpSecure) }
        try encodeNullablePatch(smtpUser, into: &c, forKey: .smtpUser)
        if let smtpPass { try c.encode(smtpPass, forKey: .smtpPass) }
        if let clearSmtpPassword { try c.encode(clearSmtpPassword, forKey: .clearSmtpPassword) }

        if let adminEmailRecipients { try c.encode(adminEmailRecipients, forKey: .adminEmailRecipients) }
        if let adminDigest { try c.encode(adminDigest, forKey: .adminDigest) }
        if let userDigest { try c.encode(userDigest, forKey: .userDigest) }

        if let suppressEmailIfReadInApp { try c.encode(suppressEmailIfReadInApp, forKey: .suppressEmailIfReadInApp) }
        if let notifyAdminOnDownloadFailed { try c.encode(notifyAdminOnDownloadFailed, forKey: .notifyAdminOnDownloadFailed) }

        if let opensubtitlesApiKey { try c.encode(opensubtitlesApiKey, forKey: .opensubtitlesApiKey) }
        if let clearOpensubtitlesApiKey { try c.encode(clearOpensubtitlesApiKey, forKey: .clearOpensubtitlesApiKey) }
        try encodeNullablePatch(opensubtitlesUsername, into: &c, forKey: .opensubtitlesUsername)
        if let opensubtitlesPassword { try c.encode(opensubtitlesPassword, forKey: .opensubtitlesPassword) }
        if let clearOpensubtitlesPassword { try c.encode(clearOpensubtitlesPassword, forKey: .clearOpensubtitlesPassword) }
        if let subtitlePreferredLanguages { try c.encode(subtitlePreferredLanguages, forKey: .subtitlePreferredLanguages) }

        if let openlistEnabled { try c.encode(openlistEnabled, forKey: .openlistEnabled) }
        try encodeNullablePatch(openlistUrl, into: &c, forKey: .openlistUrl)
        if let openlistToken { try c.encode(openlistToken, forKey: .openlistToken) }
        if let clearOpenlistToken { try c.encode(clearOpenlistToken, forKey: .clearOpenlistToken) }
        if let openlistDownloadMode { try c.encode(openlistDownloadMode, forKey: .openlistDownloadMode) }
    }

    private func encodeNullablePatch(
        _ patch: NullablePatch<String>,
        into container: inout KeyedEncodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) throws {
        switch patch {
        case .unchanged:
            break
        case .clear:
            try container.encodeNil(forKey: key)
        case .value(let value):
            try container.encode(value, forKey: key)
        }
    }
}

struct TestManifestPayload: Encodable, Equatable, Sendable {
    let manifestUrl: String?

    private enum CodingKeys: String, CodingKey {
        case manifestUrl
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let manifestUrl {
            try container.encode(manifestUrl, forKey: .manifestUrl)
        }
    }
}

struct ManifestTestResult: Codable, Equatable, Sendable {
    let ok: Bool
    let addonName: String?
    let version: String?
    let hostHint: String?
    let resources: [String]?
    let error: String?
}

struct TestJellyfinPayload: Encodable, Equatable, Sendable {
    let jellyfinUrl: String?
    let jellyfinApiKey: String?

    var isEmpty: Bool {
        jellyfinUrl == nil && jellyfinApiKey == nil
    }

    private enum CodingKeys: String, CodingKey {
        case jellyfinUrl, jellyfinApiKey
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let jellyfinUrl {
            try container.encode(jellyfinUrl, forKey: .jellyfinUrl)
        }
        if let jellyfinApiKey {
            try container.encode(jellyfinApiKey, forKey: .jellyfinApiKey)
        }
    }
}

struct JellyfinTestResult: Codable, Equatable, Sendable {
    let ok: Bool
    let serverName: String?
    let version: String?
    let error: String?
}

struct JellyfinLibraryDTO: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let collectionType: String?
    let locations: [String]
}

struct JellyfinLibrariesResponse: Codable, Equatable, Sendable {
    let libraries: [JellyfinLibraryDTO]
}

struct JellyfinRefreshResponse: Codable, Equatable, Sendable {
    let ok: Bool
}

struct TestEmailPayload: Encodable, Equatable, Sendable {
    var to: String
    var emailProvider: EmailProviderId?
    var emailFromAddress: NullablePatch<String> = .unchanged
    var emailFromName: String?
    var resendApiKey: String?
    var clearResendApiKey: Bool?
    var smtpHost: NullablePatch<String> = .unchanged
    var smtpPort: Int?
    var smtpSecure: Bool?
    var smtpUser: NullablePatch<String> = .unchanged
    var smtpPass: String?
    var clearSmtpPassword: Bool?

    private enum CodingKeys: String, CodingKey {
        case to, emailProvider, emailFromAddress, emailFromName
        case resendApiKey, clearResendApiKey
        case smtpHost, smtpPort, smtpSecure, smtpUser, smtpPass, clearSmtpPassword
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(to, forKey: .to)
        if let emailProvider { try c.encode(emailProvider, forKey: .emailProvider) }
        switch emailFromAddress {
        case .unchanged: break
        case .clear: try c.encodeNil(forKey: .emailFromAddress)
        case .value(let val): try c.encode(val, forKey: .emailFromAddress)
        }
        if let emailFromName { try c.encode(emailFromName, forKey: .emailFromName) }
        if let resendApiKey { try c.encode(resendApiKey, forKey: .resendApiKey) }
        if let clearResendApiKey { try c.encode(clearResendApiKey, forKey: .clearResendApiKey) }
        switch smtpHost {
        case .unchanged: break
        case .clear: try c.encodeNil(forKey: .smtpHost)
        case .value(let val): try c.encode(val, forKey: .smtpHost)
        }
        if let smtpPort { try c.encode(smtpPort, forKey: .smtpPort) }
        if let smtpSecure { try c.encode(smtpSecure, forKey: .smtpSecure) }
        switch smtpUser {
        case .unchanged: break
        case .clear: try c.encodeNil(forKey: .smtpUser)
        case .value(let val): try c.encode(val, forKey: .smtpUser)
        }
        if let smtpPass { try c.encode(smtpPass, forKey: .smtpPass) }
        if let clearSmtpPassword { try c.encode(clearSmtpPassword, forKey: .clearSmtpPassword) }
    }
}

struct EmailTestResult: Codable, Equatable, Sendable {
    let ok: Bool
    let provider: EmailProviderId?
    let error: String?
}

struct TestOpenSubtitlesPayload: Encodable, Equatable, Sendable {
    var opensubtitlesApiKey: String?
    var clearOpensubtitlesApiKey: Bool?
    var opensubtitlesUsername: NullablePatch<String> = .unchanged
    var opensubtitlesPassword: String?
    var clearOpensubtitlesPassword: Bool?

    private enum CodingKeys: String, CodingKey {
        case opensubtitlesApiKey, clearOpensubtitlesApiKey
        case opensubtitlesUsername, opensubtitlesPassword, clearOpensubtitlesPassword
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let opensubtitlesApiKey { try c.encode(opensubtitlesApiKey, forKey: .opensubtitlesApiKey) }
        if let clearOpensubtitlesApiKey { try c.encode(clearOpensubtitlesApiKey, forKey: .clearOpensubtitlesApiKey) }
        switch opensubtitlesUsername {
        case .unchanged: break
        case .clear: try c.encodeNil(forKey: .opensubtitlesUsername)
        case .value(let val): try c.encode(val, forKey: .opensubtitlesUsername)
        }
        if let opensubtitlesPassword { try c.encode(opensubtitlesPassword, forKey: .opensubtitlesPassword) }
        if let clearOpensubtitlesPassword { try c.encode(clearOpensubtitlesPassword, forKey: .clearOpensubtitlesPassword) }
    }
}

struct OpenSubtitlesTestResult: Codable, Equatable, Sendable {
    let ok: Bool
    let authenticated: Bool?
    let remaining: Int?
    let allowedDownloads: Int?
    let userLevel: String?
    let error: String?
}

struct TestOpenListPayload: Encodable, Equatable, Sendable {
    var openlistUrl: NullablePatch<String> = .unchanged
    var openlistToken: String?
    var clearOpenlistToken: Bool?

    private enum CodingKeys: String, CodingKey {
        case openlistUrl, openlistToken, clearOpenlistToken
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch openlistUrl {
        case .unchanged: break
        case .clear: try c.encodeNil(forKey: .openlistUrl)
        case .value(let val): try c.encode(val, forKey: .openlistUrl)
        }
        if let openlistToken { try c.encode(openlistToken, forKey: .openlistToken) }
        if let clearOpenlistToken { try c.encode(clearOpenlistToken, forKey: .clearOpenlistToken) }
    }
}

struct OpenListTestDrive: Codable, Equatable, Hashable, Identifiable, Sendable {
    let name: String
    let path: String

    var id: String { path }
}

struct OpenListTestResult: Codable, Equatable, Sendable {
    let ok: Bool
    let drives: [OpenListTestDrive]?
    let error: String?
}

enum SpeedLimitUnit: String, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case megabytesPerSecond = "M"
    case kilobytesPerSecond = "K"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .megabytesPerSecond: "MB/s"
        case .kilobytesPerSecond: "KB/s"
        }
    }
}

struct ParsedSpeedLimit: Equatable, Sendable {
    let value: Int
    let unit: SpeedLimitUnit
}

enum CommonIANATimezones: Sendable {
    static let all: [String] = [
        "UTC",
        "America/New_York",
        "America/Chicago",
        "America/Denver",
        "America/Los_Angeles",
        "America/Toronto",
        "America/Vancouver",
        "America/Sao_Paulo",
        "Europe/London",
        "Europe/Paris",
        "Europe/Berlin",
        "Europe/Amsterdam",
        "Europe/Madrid",
        "Europe/Rome",
        "Europe/Stockholm",
        "Europe/Warsaw",
        "Europe/Istanbul",
        "Asia/Dubai",
        "Asia/Kolkata",
        "Asia/Bangkok",
        "Asia/Singapore",
        "Asia/Shanghai",
        "Asia/Hong_Kong",
        "Asia/Taipei",
        "Asia/Seoul",
        "Asia/Tokyo",
        "Australia/Sydney",
        "Australia/Melbourne",
        "Pacific/Auckland",
    ]
}
