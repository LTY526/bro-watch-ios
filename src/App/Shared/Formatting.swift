import Foundation

enum WatchFormatting: Sendable {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let byteUnits = ["B", "KB", "MB", "GB", "TB"]

    static func byteSize(_ bytes: Int64?) -> String {
        guard let bytes else { return "—" }
        return byteSize(Double(bytes))
    }

    static func byteSize(_ bytes: Double?) -> String {
        guard let bytes, bytes.isFinite, bytes > 0 else { return "—" }
        var value = bytes
        var unitIndex = 0
        while value >= 1024, unitIndex < byteUnits.count - 1 {
            value /= 1024
            unitIndex += 1
        }
        let decimals = unitIndex >= 3 ? 2 : unitIndex >= 2 ? 1 : 0
        let formatted = String(format: "%.\(decimals)f", locale: posixLocale, value)
        return "\(formatted) \(byteUnits[unitIndex])"
    }

    static func speed(_ bytesPerSecond: Double?) -> String? {
        guard let bytesPerSecond, bytesPerSecond.isFinite, bytesPerSecond > 0 else {
            return nil
        }
        let megabytesPerSecond = bytesPerSecond / (1024 * 1024)
        if megabytesPerSecond >= 1 {
            let formatted = String(format: "%.1f", locale: posixLocale, megabytesPerSecond)
            return "\(formatted) MB/s"
        }
        let kilobytesPerSecond = max(1, Int((bytesPerSecond / 1024).rounded()))
        return "\(kilobytesPerSecond) KB/s"
    }

    static func eta(_ etaSeconds: Double?) -> String? {
        guard let etaSeconds, etaSeconds.isFinite, etaSeconds > 0 else {
            return nil
        }
        let total = Int(etaSeconds.rounded())
        guard total > 0 else { return nil }
        if total < 60 {
            return "\(total)s left"
        }
        let minutes = total / 60
        let seconds = total % 60
        if minutes < 60 {
            return "\(minutes)m \(seconds)s left"
        }
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        return "\(hours)h \(remainingMinutes)m left"
    }

    static func episodeCode(season: Int, episode: Int) -> String {
        guard season >= 0, episode >= 0 else {
            return "Movie"
        }
        return String(format: "S%02dE%02d", locale: posixLocale, season, episode)
    }

    static func relativeTimestamp(
        _ date: Date,
        relativeTo now: Date = Date(),
        locale: Locale = .current
    ) -> String {
        let delta = abs(now.timeIntervalSince(date))
        if delta < 45 {
            return "Just now"
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
