import Foundation
import XCTest
@testable import BroWatch

final class FormattingTests: XCTestCase {
    func testByteSizeHandlesEmptyAndNonPositiveValues() {
        XCTAssertEqual(WatchFormatting.byteSize(nil as Int64?), "—")
        XCTAssertEqual(WatchFormatting.byteSize(Int64(0)), "—")
        XCTAssertEqual(WatchFormatting.byteSize(Int64(-512)), "—")
        XCTAssertEqual(WatchFormatting.byteSize(Double.nan), "—")
        XCTAssertEqual(WatchFormatting.byteSize(Double.infinity), "—")
    }

    func testByteSizeFormatsBinaryUnitsMatchingWeb() {
        XCTAssertEqual(WatchFormatting.byteSize(Int64(800)), "800 B")
        XCTAssertEqual(WatchFormatting.byteSize(Int64(1024)), "1 KB")
        XCTAssertEqual(WatchFormatting.byteSize(Int64(512 * 1024)), "512 KB")
        XCTAssertEqual(WatchFormatting.byteSize(Int64(1024 * 1024)), "1.0 MB")
        XCTAssertEqual(WatchFormatting.byteSize(Int64(256 * 1024 * 1024)), "256.0 MB")
        XCTAssertEqual(WatchFormatting.byteSize(Double(1.5 * 1024 * 1024 * 1024)), "1.50 GB")
        XCTAssertEqual(WatchFormatting.byteSize(Double(2.25 * 1024 * 1024 * 1024 * 1024)), "2.25 TB")
    }

    func testSpeedFormatsKilobytesAndMegabytesPerSecond() {
        XCTAssertNil(WatchFormatting.speed(nil))
        XCTAssertNil(WatchFormatting.speed(0))
        XCTAssertNil(WatchFormatting.speed(-10))
        XCTAssertNil(WatchFormatting.speed(.nan))

        XCTAssertEqual(WatchFormatting.speed(100), "1 KB/s")
        XCTAssertEqual(WatchFormatting.speed(512 * 1024), "512 KB/s")
        XCTAssertEqual(WatchFormatting.speed(1024 * 1024), "1.0 MB/s")
        XCTAssertEqual(WatchFormatting.speed(12.5 * 1024 * 1024), "12.5 MB/s")
    }

    func testETAFormatsSecondsMinutesAndHours() {
        XCTAssertNil(WatchFormatting.eta(nil))
        XCTAssertNil(WatchFormatting.eta(0))
        XCTAssertNil(WatchFormatting.eta(-5))
        XCTAssertNil(WatchFormatting.eta(.infinity))
        XCTAssertNil(WatchFormatting.eta(0.2))

        XCTAssertEqual(WatchFormatting.eta(42), "42s left")
        XCTAssertEqual(WatchFormatting.eta(60), "1m 0s left")
        XCTAssertEqual(WatchFormatting.eta(125), "2m 5s left")
        XCTAssertEqual(WatchFormatting.eta(3660), "1h 1m left")
        XCTAssertEqual(WatchFormatting.eta(7380), "2h 3m left")
    }

    func testEpisodeCodeFormatsStandardAndMovieFallback() {
        XCTAssertEqual(WatchFormatting.episodeCode(season: 1, episode: 1), "S01E01")
        XCTAssertEqual(WatchFormatting.episodeCode(season: 12, episode: 4), "S12E04")
        XCTAssertEqual(WatchFormatting.episodeCode(season: 0, episode: 3), "S00E03")
        XCTAssertEqual(WatchFormatting.episodeCode(season: -1, episode: 1), "Movie")
        XCTAssertEqual(WatchFormatting.episodeCode(season: 1, episode: -1), "Movie")
    }

    func testRelativeTimestampFormatsRecentAndOlderDates() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let locale = Locale(identifier: "en_US_POSIX")

        XCTAssertEqual(
            WatchFormatting.relativeTimestamp(now.addingTimeInterval(-10), relativeTo: now, locale: locale),
            "Just now"
        )
        XCTAssertEqual(
            WatchFormatting.relativeTimestamp(now.addingTimeInterval(-300), relativeTo: now, locale: locale),
            "5m ago"
        )
        XCTAssertEqual(
            WatchFormatting.relativeTimestamp(now.addingTimeInterval(-7200), relativeTo: now, locale: locale),
            "2h ago"
        )
    }
}
