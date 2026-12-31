import Foundation

// MARK: - Provider Open Enums

enum ProviderUiKind: Equatable, Hashable, Sendable, Codable {
    case streamSearch
    case remoteBrowser
    case urlPaste
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "stream_search": self = .streamSearch
        case "remote_browser": self = .remoteBrowser
        case "url_paste": self = .urlPaste
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .streamSearch: "stream_search"
        case .remoteBrowser: "remote_browser"
        case .urlPaste: "url_paste"
        case .unknown(let value): value
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.init(rawValue: raw)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

enum ProviderRetryStrategy: Equatable, Hashable, Sendable, Codable {
    case autoRefetchStream
    case autoResolveRef
    case freshUrlRequired
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "auto_refetch_stream": self = .autoRefetchStream
        case "auto_resolve_ref": self = .autoResolveRef
        case "fresh_url_required": self = .freshUrlRequired
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .autoRefetchStream: "auto_refetch_stream"
        case .autoResolveRef: "auto_resolve_ref"
        case .freshUrlRequired: "fresh_url_required"
        case .unknown(let value): value
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.init(rawValue: raw)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

enum ProviderConfigFieldType: Equatable, Hashable, Sendable, Codable {
    case url
    case secret
    case text
    case boolean
    case select
    case number
    case unknown(String)

    init(rawValue: String) {
        switch rawValue.lowercased() {
        case "url": self = .url
        case "secret": self = .secret
        case "text": self = .text
        case "boolean": self = .boolean
        case "select": self = .select
        case "number": self = .number
        default: self = .unknown(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .url: "url"
        case .secret: "secret"
        case .text: "text"
        case .boolean: "boolean"
        case .select: "select"
        case .number: "number"
        case .unknown(let value): value
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.init(rawValue: raw)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

// MARK: - Scalar Config Value

enum ProviderConfigValue: Codable, Equatable, Hashable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var intValue: Int? {
        switch self {
        case .int(let value): value
        case .double(let value) where value.rounded() == value && value.isFinite: Int(value)
        default: nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .double(let value): value
        case .int(let value): Double(value)
        default: nil
        }
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    var textRepresentation: String {
        switch self {
        case .string(let value): value
        case .int(let value): String(value)
        case .double(let value):
            value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(value)
        case .bool(let value): value ? "true" : "false"
        case .null: ""
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolVal = try? container.decode(Bool.self) {
            self = .bool(boolVal)
        } else if let intVal = try? container.decode(Int.self) {
            self = .int(intVal)
        } else if let doubleVal = try? container.decode(Double.self) {
            self = .double(doubleVal)
        } else if let stringVal = try? container.decode(String.self) {
            self = .string(stringVal)
        } else {
            self = .null
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

// MARK: - Provider Schema & Descriptor DTOs

struct ProviderConfigFieldOptionDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let value: String
    let label: String
    let description: String?

    var id: String { value }

    init(value: String, label: String, description: String? = nil) {
        self.value = value
        self.label = label
        self.description = description
    }
}

struct ProviderConfigFieldDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let key: String
    let label: String
    let type: ProviderConfigFieldType
    let required: Bool
    let requiredWhenEnabled: Bool
    let requiredForTest: Bool
    let sensitive: Bool
    let maxLength: Int?
    let placeholder: String?
    let helpText: String?
    let defaultValue: ProviderConfigValue?
    let options: [ProviderConfigFieldOptionDTO]?

    var id: String { key }

    /// Matches backend `isFieldSensitive`: `sensitive === true || type === 'secret'`.
    var isSensitive: Bool {
        sensitive || type == .secret
    }

    init(
        key: String,
        label: String,
        type: ProviderConfigFieldType,
        required: Bool = false,
        requiredWhenEnabled: Bool = false,
        requiredForTest: Bool = false,
        sensitive: Bool = false,
        maxLength: Int? = nil,
        placeholder: String? = nil,
        helpText: String? = nil,
        defaultValue: ProviderConfigValue? = nil,
        options: [ProviderConfigFieldOptionDTO]? = nil
    ) {
        self.key = key
        self.label = label
        self.type = type
        self.required = required
        self.requiredWhenEnabled = requiredWhenEnabled
        self.requiredForTest = requiredForTest
        self.sensitive = sensitive
        self.maxLength = maxLength
        self.placeholder = placeholder
        self.helpText = helpText
        self.defaultValue = defaultValue
        self.options = options
    }

    private enum CodingKeys: String, CodingKey {
        case key, label, type, required, requiredWhenEnabled, requiredForTest
        case sensitive, maxLength, placeholder, helpText, defaultValue, options
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? key
        type = (try? c.decodeIfPresent(ProviderConfigFieldType.self, forKey: .type)) ?? .text
        required = (try? c.decodeIfPresent(Bool.self, forKey: .required)) ?? false
        requiredWhenEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .requiredWhenEnabled)) ?? false
        requiredForTest = (try? c.decodeIfPresent(Bool.self, forKey: .requiredForTest)) ?? false
        sensitive = (try? c.decodeIfPresent(Bool.self, forKey: .sensitive)) ?? false
        maxLength = try? c.decodeIfPresent(Int.self, forKey: .maxLength)
        placeholder = try? c.decodeIfPresent(String.self, forKey: .placeholder)
        helpText = try? c.decodeIfPresent(String.self, forKey: .helpText)
        defaultValue = try? c.decodeIfPresent(ProviderConfigValue.self, forKey: .defaultValue)
        options = try? c.decodeIfPresent([ProviderConfigFieldOptionDTO].self, forKey: .options)
    }
}

struct ProviderDownloadLimitsDTO: Codable, Equatable, Hashable, Sendable {
    let maxConcurrentDownloads: Int?
    let maxSpeedLimit: String?
    let perFileSpeedLimit: String?
    let split: Int?

    static let empty = ProviderDownloadLimitsDTO(
        maxConcurrentDownloads: nil,
        maxSpeedLimit: nil,
        perFileSpeedLimit: nil,
        split: nil
    )

    init(
        maxConcurrentDownloads: Int? = nil,
        maxSpeedLimit: String? = nil,
        perFileSpeedLimit: String? = nil,
        split: Int? = nil
    ) {
        self.maxConcurrentDownloads = maxConcurrentDownloads
        self.maxSpeedLimit = maxSpeedLimit
        self.perFileSpeedLimit = perFileSpeedLimit
        self.split = split
    }

    private enum CodingKeys: String, CodingKey {
        case maxConcurrentDownloads, maxSpeedLimit, perFileSpeedLimit, split
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maxConcurrentDownloads = try? c.decodeIfPresent(Int.self, forKey: .maxConcurrentDownloads)
        maxSpeedLimit = try? c.decodeIfPresent(String.self, forKey: .maxSpeedLimit)
        perFileSpeedLimit = try? c.decodeIfPresent(String.self, forKey: .perFileSpeedLimit)
        split = try? c.decodeIfPresent(Int.self, forKey: .split)
    }

    var hasCustomOverrides: Bool {
        if maxConcurrentDownloads != nil { return true }
        if let speed = maxSpeedLimit?.trimmingCharacters(in: .whitespacesAndNewlines),
           !speed.isEmpty && speed != "0" {
            return true
        }
        if perFileSpeedLimit != nil { return true }
        if split != nil { return true }
        return false
    }

    var summaryTokens: [String] {
        var tokens: [String] = []
        if let maxConcurrent = maxConcurrentDownloads {
            tokens.append("Max \(maxConcurrent) concurrent")
        }
        if let speed = maxSpeedLimit?.trimmingCharacters(in: .whitespacesAndNewlines),
           !speed.isEmpty && speed != "0" {
            tokens.append("Total \(speed)")
        }
        if let perFile = perFileSpeedLimit?.trimmingCharacters(in: .whitespacesAndNewlines),
           !perFile.isEmpty {
            tokens.append(perFile == "0" ? "Per-file unlimited" : "Per-file \(perFile)")
        }
        if let split {
            tokens.append("\(split) connections")
        }
        return tokens
    }

    var summaryText: String {
        summaryTokens.isEmpty ? "Inherits global limits" : summaryTokens.joined(separator: " · ")
    }
}

struct ProviderDownloadLimitsPatch: Encodable, Equatable, Sendable {
    var maxConcurrentDownloads: NullablePatch<Int> = .unchanged
    var maxSpeedLimit: NullablePatch<String> = .unchanged
    var perFileSpeedLimit: NullablePatch<String> = .unchanged
    var split: NullablePatch<Int> = .unchanged

    init(
        maxConcurrentDownloads: NullablePatch<Int> = .unchanged,
        maxSpeedLimit: NullablePatch<String> = .unchanged,
        perFileSpeedLimit: NullablePatch<String> = .unchanged,
        split: NullablePatch<Int> = .unchanged
    ) {
        self.maxConcurrentDownloads = maxConcurrentDownloads
        self.maxSpeedLimit = maxSpeedLimit
        self.perFileSpeedLimit = perFileSpeedLimit
        self.split = split
    }

    init(replacingWith limits: ProviderDownloadLimitsDTO) {
        self.maxConcurrentDownloads = limits.maxConcurrentDownloads.map { .value($0) } ?? .clear
        self.maxSpeedLimit = limits.maxSpeedLimit.map { .value($0) } ?? .clear
        self.perFileSpeedLimit = limits.perFileSpeedLimit.map { .value($0) } ?? .clear
        self.split = limits.split.map { .value($0) } ?? .clear
    }

    private enum CodingKeys: String, CodingKey {
        case maxConcurrentDownloads, maxSpeedLimit, perFileSpeedLimit, split
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch maxConcurrentDownloads {
        case .unchanged: break
        case .clear: try c.encodeNil(forKey: .maxConcurrentDownloads)
        case .value(let val): try c.encode(val, forKey: .maxConcurrentDownloads)
        }
        switch maxSpeedLimit {
        case .unchanged: break
        case .clear: try c.encodeNil(forKey: .maxSpeedLimit)
        case .value(let val): try c.encode(val, forKey: .maxSpeedLimit)
        }
        switch perFileSpeedLimit {
        case .unchanged: break
        case .clear: try c.encodeNil(forKey: .perFileSpeedLimit)
        case .value(let val): try c.encode(val, forKey: .perFileSpeedLimit)
        }
        switch split {
        case .unchanged: break
        case .clear: try c.encodeNil(forKey: .split)
        case .value(let val): try c.encode(val, forKey: .split)
        }
    }
}

struct ProviderSecretFieldStateDTO: Codable, Equatable, Hashable, Sendable {
    let hasValue: Bool
    let hint: String?

    init(hasValue: Bool = false, hint: String? = nil) {
        self.hasValue = hasValue
        self.hint = hint
    }

    private enum CodingKeys: String, CodingKey {
        case hasValue, hint
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hasValue = (try? c.decodeIfPresent(Bool.self, forKey: .hasValue)) ?? false
        hint = try? c.decodeIfPresent(String.self, forKey: .hint)
    }
}

struct ProviderEndpointsDTO: Codable, Equatable, Hashable, Sendable {
    let browse: String?
    let probe: String?
    let test: String?

    static let empty = ProviderEndpointsDTO(browse: nil, probe: nil, test: nil)

    init(browse: String? = nil, probe: String? = nil, test: String? = nil) {
        self.browse = browse
        self.probe = probe
        self.test = test
    }

    private enum CodingKeys: String, CodingKey {
        case browse, probe, test
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        browse = try? c.decodeIfPresent(String.self, forKey: .browse)
        probe = try? c.decodeIfPresent(String.self, forKey: .probe)
        test = try? c.decodeIfPresent(String.self, forKey: .test)
    }
}

struct ProviderGlobalLimitsDTO: Codable, Equatable, Hashable, Sendable {
    let maxConcurrentDownloads: Int
    let downloadSpeedLimit: String
    let downloadPerFileSpeedLimit: String
    let downloadSplit: Int

    init(
        maxConcurrentDownloads: Int = 3,
        downloadSpeedLimit: String = "0",
        downloadPerFileSpeedLimit: String = "0",
        downloadSplit: Int = 16
    ) {
        self.maxConcurrentDownloads = maxConcurrentDownloads
        self.downloadSpeedLimit = downloadSpeedLimit
        self.downloadPerFileSpeedLimit = downloadPerFileSpeedLimit
        self.downloadSplit = downloadSplit
    }

    init(from settings: PublicSettings) {
        self.maxConcurrentDownloads = settings.maxConcurrentDownloads
        self.downloadSpeedLimit = settings.downloadSpeedLimit
        self.downloadPerFileSpeedLimit = settings.downloadPerFileSpeedLimit
        self.downloadSplit = settings.downloadSplit
    }

    private enum CodingKeys: String, CodingKey {
        case maxConcurrentDownloads, downloadSpeedLimit, downloadPerFileSpeedLimit, downloadSplit
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maxConcurrentDownloads = (try? c.decodeIfPresent(Int.self, forKey: .maxConcurrentDownloads)) ?? 3
        downloadSpeedLimit = (try? c.decodeIfPresent(String.self, forKey: .downloadSpeedLimit)) ?? "0"
        downloadPerFileSpeedLimit = (try? c.decodeIfPresent(String.self, forKey: .downloadPerFileSpeedLimit)) ?? "0"
        downloadSplit = (try? c.decodeIfPresent(Int.self, forKey: .downloadSplit)) ?? 16
    }
}

struct FulfillmentProviderDTO: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let displayName: String
    let shortLabel: String
    let description: String
    let icon: String
    let accentToken: String
    let showBadge: Bool
    let order: Int
    let enabled: Bool
    let configured: Bool
    let uiKind: ProviderUiKind
    let retryStrategy: ProviderRetryStrategy
    let supportsTest: Bool
    let endpoints: ProviderEndpointsDTO
    let configSchema: [ProviderConfigFieldDTO]
    let config: [String: ProviderConfigValue]
    let secretFields: [String: ProviderSecretFieldStateDTO]
    let downloadLimits: ProviderDownloadLimitsDTO

    init(
        id: String,
        displayName: String,
        shortLabel: String,
        description: String,
        icon: String,
        accentToken: String,
        showBadge: Bool = true,
        order: Int,
        enabled: Bool,
        configured: Bool,
        uiKind: ProviderUiKind,
        retryStrategy: ProviderRetryStrategy,
        supportsTest: Bool,
        endpoints: ProviderEndpointsDTO = .empty,
        configSchema: [ProviderConfigFieldDTO] = [],
        config: [String: ProviderConfigValue] = [:],
        secretFields: [String: ProviderSecretFieldStateDTO] = [:],
        downloadLimits: ProviderDownloadLimitsDTO = .empty
    ) {
        self.id = id
        self.displayName = displayName
        self.shortLabel = shortLabel
        self.description = description
        self.icon = icon
        self.accentToken = accentToken
        self.showBadge = showBadge
        self.order = order
        self.enabled = enabled
        self.configured = configured
        self.uiKind = uiKind
        self.retryStrategy = retryStrategy
        self.supportsTest = supportsTest
        self.endpoints = endpoints
        self.configSchema = configSchema
        self.config = config
        self.secretFields = secretFields
        self.downloadLimits = downloadLimits
    }

    private enum CodingKeys: String, CodingKey {
        case id, displayName, shortLabel, description, icon, accentToken, showBadge
        case order, enabled, configured, uiKind, retryStrategy, supportsTest
        case endpoints, configSchema, config, secretFields, downloadLimits
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        displayName = (try? c.decodeIfPresent(String.self, forKey: .displayName))
            ?? id.replacingOccurrences(of: "_", with: " ").capitalized
        shortLabel = (try? c.decodeIfPresent(String.self, forKey: .shortLabel)) ?? displayName
        description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? ""
        icon = (try? c.decodeIfPresent(String.self, forKey: .icon)) ?? "globe"
        accentToken = (try? c.decodeIfPresent(String.self, forKey: .accentToken)) ?? "cyan"
        showBadge = (try? c.decodeIfPresent(Bool.self, forKey: .showBadge)) ?? true
        order = (try? c.decodeIfPresent(Int.self, forKey: .order)) ?? 100
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        configured = (try? c.decodeIfPresent(Bool.self, forKey: .configured)) ?? false
        uiKind = (try? c.decodeIfPresent(ProviderUiKind.self, forKey: .uiKind)) ?? .unknown("unknown")
        retryStrategy = (try? c.decodeIfPresent(ProviderRetryStrategy.self, forKey: .retryStrategy))
            ?? .freshUrlRequired
        supportsTest = (try? c.decodeIfPresent(Bool.self, forKey: .supportsTest)) ?? false
        endpoints = (try? c.decodeIfPresent(ProviderEndpointsDTO.self, forKey: .endpoints)) ?? .empty
        configSchema = (try? c.decodeIfPresent([ProviderConfigFieldDTO].self, forKey: .configSchema)) ?? []
        config = (try? c.decodeIfPresent([String: ProviderConfigValue].self, forKey: .config)) ?? [:]
        secretFields = (try? c.decodeIfPresent([String: ProviderSecretFieldStateDTO].self, forKey: .secretFields)) ?? [:]
        downloadLimits = (try? c.decodeIfPresent(ProviderDownloadLimitsDTO.self, forKey: .downloadLimits)) ?? .empty
    }

    var statusLabel: String {
        if !enabled { return "Disabled" }
        return configured ? "Active" : "Needs Setup"
    }

    var sfSymbolName: String {
        switch icon.lowercased() {
        case "sparkles": "sparkles"
        case "cloud": "cloud.fill"
        case "link": "link"
        case "folder": "folder.fill"
        case "globe": "globe"
        case "tv": "sparkles.tv"
        case "bolt": "bolt.fill"
        case "server": "server.rack"
        default:
            switch uiKind {
            case .streamSearch: "sparkles"
            case .remoteBrowser: "externaldrive.connected.to.line.below"
            case .urlPaste: "link"
            case .unknown: "shippingbox.fill"
            }
        }
    }
}

// MARK: - Provider API Responses & Payloads

struct ProvidersListResponse: Codable, Equatable, Sendable {
    let providers: [FulfillmentProviderDTO]
    let globalLimits: ProviderGlobalLimitsDTO?

    init(
        providers: [FulfillmentProviderDTO],
        globalLimits: ProviderGlobalLimitsDTO? = nil
    ) {
        self.providers = providers
        self.globalLimits = globalLimits
    }

    private enum CodingKeys: String, CodingKey {
        case providers, globalLimits
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        providers = (try? c.decodeIfPresent([FulfillmentProviderDTO].self, forKey: .providers)) ?? []
        globalLimits = try? c.decodeIfPresent(ProviderGlobalLimitsDTO.self, forKey: .globalLimits)
    }
}

struct ProviderResponse: Codable, Equatable, Sendable {
    let provider: FulfillmentProviderDTO
}

struct UpdateProviderPayload: Encodable, Equatable, Sendable {
    var enabled: Bool?
    var config: [String: ProviderConfigValue]?
    var clearSecrets: [String]?
    var downloadLimits: ProviderDownloadLimitsPatch?

    init(
        enabled: Bool? = nil,
        config: [String: ProviderConfigValue]? = nil,
        clearSecrets: [String]? = nil,
        downloadLimits: ProviderDownloadLimitsPatch? = nil
    ) {
        self.enabled = enabled
        self.config = config
        self.clearSecrets = clearSecrets
        self.downloadLimits = downloadLimits
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, config, clearSecrets, downloadLimits
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let enabled { try c.encode(enabled, forKey: .enabled) }
        if let config, !config.isEmpty { try c.encode(config, forKey: .config) }
        if let clearSecrets, !clearSecrets.isEmpty { try c.encode(clearSecrets, forKey: .clearSecrets) }
        if let downloadLimits { try c.encode(downloadLimits, forKey: .downloadLimits) }
    }
}

struct TestProviderPayload: Encodable, Equatable, Sendable {
    var config: [String: ProviderConfigValue]?
    var clearSecrets: [String]?

    init(
        config: [String: ProviderConfigValue]? = nil,
        clearSecrets: [String]? = nil
    ) {
        self.config = config
        self.clearSecrets = clearSecrets
    }

    private enum CodingKeys: String, CodingKey {
        case config, clearSecrets
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let config, !config.isEmpty { try c.encode(config, forKey: .config) }
        if let clearSecrets, !clearSecrets.isEmpty { try c.encode(clearSecrets, forKey: .clearSecrets) }
    }
}

struct ProviderTestDetailDTO: Codable, Equatable, Hashable, Sendable {
    let label: String
    let value: String
}

struct ProviderTestItemDTO: Codable, Equatable, Hashable, Sendable {
    let name: String
    let path: String
}

struct ProviderTestResultDTO: Codable, Equatable, Sendable {
    let ok: Bool
    let message: String?
    let details: [ProviderTestDetailDTO]?
    let items: [ProviderTestItemDTO]?
    let error: String?

    init(
        ok: Bool,
        message: String? = nil,
        details: [ProviderTestDetailDTO]? = nil,
        items: [ProviderTestItemDTO]? = nil,
        error: String? = nil
    ) {
        self.ok = ok
        self.message = message
        self.details = details
        self.items = items
        self.error = error
    }

    static func fromLegacyManifestTest(_ result: ManifestTestResult) -> ProviderTestResultDTO {
        guard result.ok else {
            return ProviderTestResultDTO(
                ok: false,
                error: result.error ?? "AIOStreams connection test failed."
            )
        }
        var details: [ProviderTestDetailDTO] = []
        if let addonName = result.addonName, !addonName.isEmpty {
            details.append(ProviderTestDetailDTO(label: "Addon Name", value: addonName))
        }
        if let version = result.version, !version.isEmpty {
            details.append(ProviderTestDetailDTO(label: "Version", value: version))
        }
        if let hostHint = result.hostHint, !hostHint.isEmpty {
            details.append(ProviderTestDetailDTO(label: "Host", value: hostHint))
        }
        if let resources = result.resources, !resources.isEmpty {
            details.append(ProviderTestDetailDTO(label: "Resources", value: resources.joined(separator: ", ")))
        }
        let message = result.addonName.map { "Connected to \($0)" } ?? "Connected to AIOStreams addon"
        return ProviderTestResultDTO(
            ok: true,
            message: message,
            details: details.isEmpty ? nil : details,
            items: nil,
            error: nil
        )
    }

    static func fromLegacyOpenListTest(_ result: OpenListTestResult) -> ProviderTestResultDTO {
        guard result.ok else {
            return ProviderTestResultDTO(
                ok: false,
                error: result.error ?? "OpenList connection test failed."
            )
        }
        let items = (result.drives ?? []).map { ProviderTestItemDTO(name: $0.name, path: $0.path) }
        let message = items.count == 1
            ? "Connected to OpenList (1 mounted drive)"
            : "Connected to OpenList (\(items.count) mounted drives)"
        return ProviderTestResultDTO(
            ok: true,
            message: message,
            details: nil,
            items: items,
            error: nil
        )
    }
}

// MARK: - Provider Draft, Validation & Payload Builder

enum PerFileSpeedLimitMode: String, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case inheritGlobal
    case unlimited
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .inheritGlobal: "Inherit Global"
        case .unlimited: "Unlimited"
        case .custom: "Custom"
        }
    }
}

struct ProviderDownloadLimitsDraft: Equatable, Sendable {
    var useCustomConcurrency: Bool = false
    var maxConcurrentDownloads: Int = 2
    var useCustomMaxSpeed: Bool = false
    var maxSpeedValue: String = "20"
    var maxSpeedUnit: SpeedLimitUnit = .megabytesPerSecond
    var perFileSpeedMode: PerFileSpeedLimitMode = .inheritGlobal
    var perFileSpeedValue: String = "10"
    var perFileSpeedUnit: SpeedLimitUnit = .megabytesPerSecond
    var useCustomSplit: Bool = false
    var split: Int = 8

    static func hydrate(from limits: ProviderDownloadLimitsDTO) -> ProviderDownloadLimitsDraft {
        var draft = ProviderDownloadLimitsDraft()
        if let maxConcurrent = limits.maxConcurrentDownloads {
            draft.useCustomConcurrency = true
            draft.maxConcurrentDownloads = max(
                SettingsPayloadBuilder.minConcurrentDownloads,
                min(SettingsPayloadBuilder.maxConcurrentDownloads, maxConcurrent)
            )
        }
        if let maxSpeed = limits.maxSpeedLimit?.trimmingCharacters(in: .whitespacesAndNewlines),
           !maxSpeed.isEmpty && maxSpeed != "0" {
            let parsed = SettingsPayloadBuilder.parseSpeedLimit(maxSpeed)
            if parsed.value > 0 {
                draft.useCustomMaxSpeed = true
                draft.maxSpeedValue = String(parsed.value)
                draft.maxSpeedUnit = parsed.unit
            }
        }
        if let perFile = limits.perFileSpeedLimit?.trimmingCharacters(in: .whitespacesAndNewlines),
           !perFile.isEmpty {
            if perFile == "0" {
                draft.perFileSpeedMode = .unlimited
            } else {
                let parsed = SettingsPayloadBuilder.parseSpeedLimit(perFile)
                if parsed.value > 0 {
                    draft.perFileSpeedMode = .custom
                    draft.perFileSpeedValue = String(parsed.value)
                    draft.perFileSpeedUnit = parsed.unit
                } else {
                    draft.perFileSpeedMode = .unlimited
                }
            }
        } else {
            draft.perFileSpeedMode = .inheritGlobal
        }
        if let split = limits.split {
            draft.useCustomSplit = true
            draft.split = max(
                SettingsPayloadBuilder.minDownloadSplit,
                min(SettingsPayloadBuilder.maxDownloadSplit, split)
            )
        }
        return draft
    }
}

struct ProviderDraft: Equatable, Sendable {
    var enabled: Bool
    var stringValues: [String: String]
    var boolValues: [String: Bool]
    var clearSecrets: Set<String>
    var limits: ProviderDownloadLimitsDraft

    static func hydrate(from provider: FulfillmentProviderDTO) -> ProviderDraft {
        var stringValues: [String: String] = [:]
        var boolValues: [String: Bool] = [:]

        for field in provider.configSchema {
            if field.isSensitive {
                stringValues[field.key] = ""
                continue
            }
            let currentVal = provider.config[field.key] ?? field.defaultValue
            switch field.type {
            case .boolean:
                boolValues[field.key] = currentVal?.boolValue ?? field.defaultValue?.boolValue ?? false
            case .select:
                let fallback = field.defaultValue?.stringValue ?? field.options?.first?.value ?? ""
                stringValues[field.key] = currentVal?.stringValue ?? fallback
            default:
                stringValues[field.key] = currentVal?.textRepresentation ?? ""
            }
        }

        return ProviderDraft(
            enabled: provider.enabled,
            stringValues: stringValues,
            boolValues: boolValues,
            clearSecrets: [],
            limits: .hydrate(from: provider.downloadLimits)
        )
    }
}

enum ProviderSettingsPayloadBuilder: Sendable {
    static func canTest(provider: FulfillmentProviderDTO, draft: ProviderDraft) -> Bool {
        guard provider.supportsTest else { return false }
        for field in provider.configSchema where field.requiredForTest {
            if field.isSensitive {
                let typed = (draft.stringValues[field.key] ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let hasStored = provider.secretFields[field.key]?.hasValue == true
                let isClearing = draft.clearSecrets.contains(field.key)
                if typed.isEmpty && (!hasStored || isClearing) {
                    return false
                }
            } else {
                switch field.type {
                case .boolean:
                    break
                default:
                    let typed = (draft.stringValues[field.key] ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if typed.isEmpty {
                        return false
                    }
                }
            }
        }
        return true
    }

    static func validate(
        provider: FulfillmentProviderDTO,
        draft: ProviderDraft,
        includeLimits: Bool = true
    ) -> String? {
        for field in provider.configSchema {
            let isClearing = draft.clearSecrets.contains(field.key)
            let rawText = draft.stringValues[field.key] ?? ""
            let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)

            if field.isSensitive {
                if isClearing && !trimmed.isEmpty {
                    return "Cannot set a new \(field.label) and clear the stored value at the same time."
                }
                if !isClearing && !trimmed.isEmpty {
                    if let maxLen = field.maxLength, trimmed.count > maxLen {
                        return "\(field.label) must be at most \(maxLen) characters."
                    }
                    if field.type == .url && !SettingsPayloadBuilder.isValidHTTPURL(trimmed) {
                        return "\(field.label) must be a valid http:// or https:// address."
                    }
                }
                continue
            }

            switch field.type {
            case .url:
                if !trimmed.isEmpty {
                    if let maxLen = field.maxLength, trimmed.count > maxLen {
                        return "\(field.label) must be at most \(maxLen) characters."
                    }
                    if !SettingsPayloadBuilder.isValidHTTPURL(trimmed) {
                        return "\(field.label) must be a valid http:// or https:// address."
                    }
                }
            case .text, .secret, .unknown:
                if !trimmed.isEmpty {
                    if let maxLen = field.maxLength, trimmed.count > maxLen {
                        return "\(field.label) must be at most \(maxLen) characters."
                    }
                    if trimmed.range(of: #"[\r\n\0]"#, options: .regularExpression) != nil {
                        return "\(field.label) contains invalid control characters."
                    }
                }
            case .select:
                if let options = field.options, !options.isEmpty,
                   !trimmed.isEmpty,
                   !options.contains(where: { $0.value == trimmed }) {
                    return "\(field.label) has an unsupported value."
                }
            case .number:
                if !trimmed.isEmpty {
                    guard let parsed = Double(trimmed), parsed.isFinite else {
                        return "\(field.label) must be a valid number."
                    }
                }
            case .boolean:
                break
            }
        }

        if includeLimits {
            if let limitsError = validateLimits(draft.limits) {
                return limitsError
            }
        }

        return nil
    }

    static func validateLimits(_ limits: ProviderDownloadLimitsDraft) -> String? {
        if limits.useCustomConcurrency {
            if limits.maxConcurrentDownloads < SettingsPayloadBuilder.minConcurrentDownloads
                || limits.maxConcurrentDownloads > SettingsPayloadBuilder.maxConcurrentDownloads {
                return "Max concurrent downloads must be between \(SettingsPayloadBuilder.minConcurrentDownloads) and \(SettingsPayloadBuilder.maxConcurrentDownloads)."
            }
        }
        if limits.useCustomMaxSpeed {
            let trimmed = limits.maxSpeedValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let num = Int(trimmed), num > 0 else {
                return "Provider total speed limit must be a positive whole number."
            }
            let formatted = SettingsPayloadBuilder.formatSpeedLimitSetting(value: num, unit: limits.maxSpeedUnit)
            guard SettingsPayloadBuilder.isValidSpeedLimit(formatted) else {
                return "Provider total speed limit must be a valid rate such as 20M or 500K."
            }
        }
        if limits.perFileSpeedMode == .custom {
            let trimmed = limits.perFileSpeedValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let num = Int(trimmed), num > 0 else {
                return "Per-file speed limit must be a positive whole number when set to Custom."
            }
            let formatted = SettingsPayloadBuilder.formatSpeedLimitSetting(value: num, unit: limits.perFileSpeedUnit)
            guard SettingsPayloadBuilder.isValidSpeedLimit(formatted) else {
                return "Per-file speed limit must be a valid rate such as 10M or 500K."
            }
        }
        if limits.useCustomSplit {
            if limits.split < SettingsPayloadBuilder.minDownloadSplit
                || limits.split > SettingsPayloadBuilder.maxDownloadSplit {
                return "Connection split must be between \(SettingsPayloadBuilder.minDownloadSplit) and \(SettingsPayloadBuilder.maxDownloadSplit)."
            }
        }
        return nil
    }

    static func buildLimitsPatch(from limits: ProviderDownloadLimitsDraft) -> ProviderDownloadLimitsPatch {
        let maxConcurrent: NullablePatch<Int> = limits.useCustomConcurrency
            ? .value(limits.maxConcurrentDownloads)
            : .clear

        let maxSpeed: NullablePatch<String> = {
            guard limits.useCustomMaxSpeed else { return .clear }
            let trimmed = limits.maxSpeedValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let num = Int(trimmed), num > 0 else { return .clear }
            return .value(SettingsPayloadBuilder.formatSpeedLimitSetting(value: num, unit: limits.maxSpeedUnit))
        }()

        let perFileSpeed: NullablePatch<String> = {
            switch limits.perFileSpeedMode {
            case .inheritGlobal:
                return .clear
            case .unlimited:
                return .value("0")
            case .custom:
                let trimmed = limits.perFileSpeedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let num = Int(trimmed), num > 0 else { return .clear }
                return .value(SettingsPayloadBuilder.formatSpeedLimitSetting(value: num, unit: limits.perFileSpeedUnit))
            }
        }()

        let split: NullablePatch<Int> = limits.useCustomSplit
            ? .value(limits.split)
            : .clear

        return ProviderDownloadLimitsPatch(
            maxConcurrentDownloads: maxConcurrent,
            maxSpeedLimit: maxSpeed,
            perFileSpeedLimit: perFileSpeed,
            split: split
        )
    }

    static func buildConfigAndClears(
        provider: FulfillmentProviderDTO,
        draft: ProviderDraft
    ) -> (config: [String: ProviderConfigValue], clearSecrets: [String]) {
        var config: [String: ProviderConfigValue] = [:]
        var clearSecrets: [String] = []

        for field in provider.configSchema {
            if field.isSensitive {
                if draft.clearSecrets.contains(field.key) {
                    clearSecrets.append(field.key)
                } else {
                    let trimmed = (draft.stringValues[field.key] ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        config[field.key] = .string(trimmed)
                    }
                }
                continue
            }

            switch field.type {
            case .boolean:
                config[field.key] = .bool(draft.boolValues[field.key] ?? false)
            case .select:
                let value = (draft.stringValues[field.key] ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty {
                    config[field.key] = .string(value)
                }
            case .number:
                let trimmed = (draft.stringValues[field.key] ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    config[field.key] = .null
                } else if let intVal = Int(trimmed) {
                    config[field.key] = .int(intVal)
                } else if let doubleVal = Double(trimmed), doubleVal.isFinite {
                    config[field.key] = .double(doubleVal)
                }
            case .url, .text, .secret, .unknown:
                let trimmed = (draft.stringValues[field.key] ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                config[field.key] = trimmed.isEmpty ? .null : .string(trimmed)
            }
        }

        return (config, clearSecrets)
    }

    static func buildUpdatePayload(
        provider: FulfillmentProviderDTO,
        draft: ProviderDraft,
        includeLimits: Bool = true
    ) -> UpdateProviderPayload {
        let (config, clearSecrets) = buildConfigAndClears(provider: provider, draft: draft)
        return UpdateProviderPayload(
            enabled: draft.enabled,
            config: config.isEmpty ? nil : config,
            clearSecrets: clearSecrets.isEmpty ? nil : clearSecrets,
            downloadLimits: includeLimits ? buildLimitsPatch(from: draft.limits) : nil
        )
    }

    static func buildTestPayload(
        provider: FulfillmentProviderDTO,
        draft: ProviderDraft
    ) -> TestProviderPayload {
        let (config, clearSecrets) = buildConfigAndClears(provider: provider, draft: draft)
        return TestProviderPayload(
            config: config.isEmpty ? nil : config,
            clearSecrets: clearSecrets.isEmpty ? nil : clearSecrets
        )
    }

    // MARK: - v0.4.0 Legacy Fallback Payloads (V11)

    static func buildLegacySettingsPayload(
        provider: FulfillmentProviderDTO,
        draft: ProviderDraft
    ) -> UpdateSettingsPayload? {
        switch provider.id {
        case "aiostreams":
            return SettingsPayloadBuilder.buildStreamAddonUpdatePayload(
                StreamAddonDraft(
                    manifestUrlInput: draft.stringValues["manifestUrl"] ?? "",
                    clearManifestUrl: draft.clearSecrets.contains("manifestUrl"),
                    cachedOnlyDefault: draft.boolValues["cachedOnlyDefault"] ?? true
                )
            )
        case "openlist":
            let modeRaw = draft.stringValues["downloadMode"] ?? OpenListDownloadMode.proxy.rawValue
            let mode = OpenListDownloadMode(rawValue: modeRaw) ?? .proxy
            return SettingsPayloadBuilder.buildOpenListUpdatePayload(
                OpenListDraft(
                    openlistEnabled: draft.enabled,
                    openlistUrl: draft.stringValues["url"] ?? "",
                    tokenInput: draft.stringValues["token"] ?? "",
                    clearToken: draft.clearSecrets.contains("token"),
                    openlistDownloadMode: mode
                )
            )
        default:
            return nil
        }
    }

    static func buildLegacyTestManifestPayload(draft: ProviderDraft) -> TestManifestPayload {
        if draft.clearSecrets.contains("manifestUrl") {
            return TestManifestPayload(manifestUrl: nil)
        }
        return SettingsPayloadBuilder.buildTestManifestPayload(draft.stringValues["manifestUrl"] ?? "")
    }

    static func buildLegacyTestOpenListPayload(draft: ProviderDraft) -> TestOpenListPayload {
        SettingsPayloadBuilder.buildTestOpenListPayload(
            TestOpenListDraft(
                openlistUrl: draft.stringValues["url"] ?? "",
                tokenInput: draft.stringValues["token"] ?? "",
                clearToken: draft.clearSecrets.contains("token")
            )
        )
    }
}

// MARK: - v0.4.0 Server Fallback Synthesizer (V11)

enum FulfillmentProviderFallback: Sendable {
    static let aiostreamsConfigSchema: [ProviderConfigFieldDTO] = [
        ProviderConfigFieldDTO(
            key: "manifestUrl",
            label: "Manifest URL",
            type: .url,
            required: false,
            requiredWhenEnabled: true,
            requiredForTest: true,
            sensitive: true,
            maxLength: 2048,
            placeholder: "https://addon.example.com/.../manifest.json",
            helpText: "Write-only AIOStreams manifest URL. Stored privately and never returned over HTTP."
        ),
        ProviderConfigFieldDTO(
            key: "cachedOnlyDefault",
            label: "Prefer Cached Streams by Default",
            type: .boolean,
            helpText: "Default preference for cached debrid streams in Source Picker and automatic retries.",
            defaultValue: .bool(true)
        ),
    ]

    static let openlistConfigSchema: [ProviderConfigFieldDTO] = [
        ProviderConfigFieldDTO(
            key: "url",
            label: "Server URL",
            type: .url,
            required: false,
            requiredWhenEnabled: true,
            requiredForTest: true,
            sensitive: false,
            maxLength: 512,
            placeholder: "http://192.168.1.10:5244",
            helpText: "Base HTTP(S) URL of your OpenList instance."
        ),
        ProviderConfigFieldDTO(
            key: "token",
            label: "API Token",
            type: .secret,
            required: false,
            requiredWhenEnabled: false,
            requiredForTest: false,
            sensitive: true,
            maxLength: 512,
            placeholder: "Optional static admin token",
            helpText: "Optional OpenList API token sent in the Authorization header."
        ),
        ProviderConfigFieldDTO(
            key: "downloadMode",
            label: "Download Mode",
            type: .select,
            helpText: "Choose whether aria2 fetches through OpenList proxy or directly from upstream.",
            defaultValue: .string("proxy"),
            options: [
                ProviderConfigFieldOptionDTO(
                    value: "proxy",
                    label: "Proxy (/p/)",
                    description: "Stream through OpenList /p/ proxy (recommended for Baidu and QuarkTV drives)."
                ),
                ProviderConfigFieldOptionDTO(
                    value: "direct",
                    label: "Direct (raw_url)",
                    description: "Pass upstream raw_url and storage headers directly to aria2."
                ),
            ]
        ),
    ]

    static func synthesize(from settings: PublicSettings) -> [FulfillmentProviderDTO] {
        synthesize(
            hasAIOStreamsUrl: settings.hasAIOStreamsUrl,
            aiostreamsHostHint: settings.aiostreamsHostHint,
            cachedOnlyDefault: settings.cachedOnlyDefault,
            openlistEnabled: settings.openlistEnabled,
            openlistUrl: settings.openlistUrl,
            hasOpenlistToken: settings.hasOpenlistToken,
            openlistDownloadMode: settings.openlistDownloadMode
        )
    }

    static func synthesize(from settings: DownloadDefaultsSettings) -> [FulfillmentProviderDTO] {
        synthesize(
            hasAIOStreamsUrl: settings.hasAIOStreamsUrl,
            aiostreamsHostHint: nil,
            cachedOnlyDefault: settings.cachedOnlyDefault,
            openlistEnabled: settings.openlistEnabled,
            openlistUrl: settings.openlistUrl,
            hasOpenlistToken: false,
            openlistDownloadMode: settings.openlistDownloadMode
        )
    }

    private static func synthesize(
        hasAIOStreamsUrl: Bool,
        aiostreamsHostHint: String?,
        cachedOnlyDefault: Bool,
        openlistEnabled: Bool,
        openlistUrl: String?,
        hasOpenlistToken: Bool,
        openlistDownloadMode: OpenListDownloadMode
    ) -> [FulfillmentProviderDTO] {
        let trimmedOpenlistUrl = openlistUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasOpenlistUrl = !(trimmedOpenlistUrl?.isEmpty ?? true)

        let aiostreams = FulfillmentProviderDTO(
            id: "aiostreams",
            displayName: "AIOStreams",
            shortLabel: "AIOStreams",
            description: "Search cached debrid streams through a configured AIOStreams Stremio addon manifest.",
            icon: "sparkles",
            accentToken: "cyan",
            showBadge: true,
            order: 10,
            enabled: true,
            configured: hasAIOStreamsUrl,
            uiKind: .streamSearch,
            retryStrategy: .autoRefetchStream,
            supportsTest: true,
            endpoints: ProviderEndpointsDTO(
                browse: nil,
                probe: nil,
                test: "/api/settings/test-aiostreams"
            ),
            configSchema: aiostreamsConfigSchema,
            config: [
                "cachedOnlyDefault": .bool(cachedOnlyDefault),
            ],
            secretFields: [
                "manifestUrl": ProviderSecretFieldStateDTO(
                    hasValue: hasAIOStreamsUrl,
                    hint: aiostreamsHostHint
                ),
            ],
            downloadLimits: .empty
        )

        let openlist = FulfillmentProviderDTO(
            id: "openlist",
            displayName: "OpenList",
            shortLabel: "OpenList",
            description: "Browse mounted cloud drives (Baidu, QuarkTV, and more) through a local or remote OpenList server.",
            icon: "cloud",
            accentToken: "teal",
            showBadge: true,
            order: 20,
            enabled: openlistEnabled,
            configured: openlistEnabled && hasOpenlistUrl,
            uiKind: .remoteBrowser,
            retryStrategy: .autoResolveRef,
            supportsTest: true,
            endpoints: ProviderEndpointsDTO(
                browse: "/api/openlist/list",
                probe: nil,
                test: "/api/settings/test-openlist"
            ),
            configSchema: openlistConfigSchema,
            config: [
                "url": trimmedOpenlistUrl.flatMap { $0.isEmpty ? nil : .string($0) } ?? .null,
                "downloadMode": .string(openlistDownloadMode.rawValue),
            ],
            secretFields: [
                "token": ProviderSecretFieldStateDTO(
                    hasValue: hasOpenlistToken,
                    hint: nil
                ),
            ],
            downloadLimits: .empty
        )

        let directUrl = FulfillmentProviderDTO(
            id: "direct_url",
            displayName: "Direct URLs",
            shortLabel: "Direct URL",
            description: "Paste direct HTTP(S) media or subtitle links with optional custom headers and URL probing.",
            icon: "link",
            accentToken: "amber",
            showBadge: true,
            order: 30,
            enabled: true,
            configured: true,
            uiKind: .urlPaste,
            retryStrategy: .freshUrlRequired,
            supportsTest: false,
            endpoints: ProviderEndpointsDTO(
                browse: nil,
                probe: "/api/external/probe-urls",
                test: nil
            ),
            configSchema: [],
            config: [:],
            secretFields: [:],
            downloadLimits: .empty
        )

        return [aiostreams, openlist, directUrl]
    }
}
