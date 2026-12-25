import Foundation

enum URLNormalizationError: Error, Equatable, LocalizedError, Sendable {
    case empty
    case missingOrInvalidScheme
    case missingHost
    case credentialsNotAllowed
    case nonRootPathNotAllowed
    case queryOrFragmentNotAllowed
    case invalidPort
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .empty:
            "Enter your bro-watch server URL (for example, https://watch.example.com or http://192.168.1.50:8080)."
        case .missingOrInvalidScheme:
            "Server URL must start with http:// or https://."
        case .missingHost:
            "Server URL must include a valid hostname or IP address."
        case .credentialsNotAllowed:
            "Do not include a username or password in the server URL."
        case .nonRootPathNotAllowed:
            "Enter only the root server origin without a sub-path (for example, https://watch.example.com)."
        case .queryOrFragmentNotAllowed:
            "Server URL cannot include query parameters or fragments."
        case .invalidPort:
            "Server URL port must be between 1 and 65535."
        case .invalidURL:
            "Enter a valid http:// or https:// server URL."
        }
    }
}

enum URLNormalizer: Sendable {
    static func normalize(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw URLNormalizationError.empty
        }
        guard trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            throw URLNormalizationError.invalidURL
        }
        if trimmed.contains("?") || trimmed.contains("#") {
            throw URLNormalizationError.queryOrFragmentNotAllowed
        }
        guard let components = URLComponents(string: trimmed) else {
            throw URLNormalizationError.invalidURL
        }
        guard let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw URLNormalizationError.missingOrInvalidScheme
        }
        if components.user != nil || components.password != nil || trimmed.contains("@") {
            throw URLNormalizationError.credentialsNotAllowed
        }
        guard let host = components.host?.lowercased(), !host.isEmpty else {
            throw URLNormalizationError.missingHost
        }
        let path = components.path
        guard path.isEmpty || path == "/" else {
            throw URLNormalizationError.nonRootPathNotAllowed
        }
        if components.query != nil || components.fragment != nil {
            throw URLNormalizationError.queryOrFragmentNotAllowed
        }
        if let port = components.port, !(1...65535).contains(port) {
            throw URLNormalizationError.invalidPort
        }
        return formatOrigin(scheme: scheme, host: host, port: components.port)
    }

    static func resolvedOrigin(from url: URL) throws -> String {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            throw URLNormalizationError.invalidURL
        }
        guard let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw URLNormalizationError.missingOrInvalidScheme
        }
        guard let host = components.host?.lowercased(), !host.isEmpty else {
            throw URLNormalizationError.missingHost
        }
        if let port = components.port, !(1...65535).contains(port) {
            throw URLNormalizationError.invalidPort
        }
        return formatOrigin(scheme: scheme, host: host, port: components.port)
    }

    static func defaultDisplayName(forNormalizedBaseURL baseURL: String) -> String {
        guard let components = URLComponents(string: baseURL),
              let host = components.host, !host.isEmpty else {
            return baseURL
        }
        let formattedHost = host.contains(":") ? "[\(host)]" : host
        if let port = components.port {
            return "\(formattedHost):\(port)"
        }
        return formattedHost
    }

    static func isLocalNetworkHost(_ host: String) -> Bool {
        let lower = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if lower.hasSuffix(".local") {
            return true
        }
        if lower.contains(":"),
           lower.hasPrefix("fe80:") || lower.hasPrefix("fc") || lower.hasPrefix("fd") {
            return true
        }
        let octets = lower.split(separator: ".").compactMap { UInt8($0) }
        guard octets.count == 4 else { return false }
        let a = octets[0]
        let b = octets[1]
        if a == 10 { return true }
        if a == 192 && b == 168 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 169 && b == 254 { return true }
        return false
    }

    private static func formatOrigin(scheme: String, host: String, port: Int?) -> String {
        let formattedHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        let normalizedPort: Int? = switch (scheme, port) {
        case ("http", 80), ("https", 443): nil
        default: port
        }
        if let normalizedPort {
            return "\(scheme)://\(formattedHost):\(normalizedPort)"
        }
        return "\(scheme)://\(formattedHost)"
    }
}
