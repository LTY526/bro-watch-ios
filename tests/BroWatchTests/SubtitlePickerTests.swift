import Foundation
import XCTest
@testable import BroWatch

@MainActor
final class SubtitlePickerTests: XCTestCase {
    private let server = ServerProfile(name: "Home", baseURL: "https://watch.example.com")

    override func setUp() {
        super.setUp()
        SubtitleTestURLProtocol.reset()
    }

    // MARK: - DTO Decoding & Backward Compatibility

    func testSubtitleTargetsAndCandidatesDecoding() throws {
        let targetsJSON = """
        {
          "mediaType": "series",
          "imdbId": "tt11280740",
          "hasConfiguredProvider": true,
          "preferredLanguages": ["en", "zh-cn", "zh-tw"],
          "jellyfinWarning": "Jellyfin temporarily unreachable",
          "targets": [
            {
              "targetKey": "series:1:1:path:/media/tv/Severance/S01E01.mkv",
              "mediaType": "series",
              "imdbId": "tt11280740",
              "season": 1,
              "episode": 1,
              "multiEpisodeRange": { "start": 1, "end": 2 },
              "source": "jellyfin",
              "downloadId": null,
              "downloadStatus": null,
              "videoPath": "/media/tv/Severance/S01E01.mkv",
              "videoFilename": "S01E01.mkv",
              "pathResolved": true,
              "existingSubtitles": [
                { "filename": "S01E01.en.srt", "language": "en", "extension": ".srt" }
              ],
              "stagedSubtitles": []
            },
            {
              "targetKey": "series:1:3:download:42",
              "mediaType": "series",
              "imdbId": "tt11280740",
              "season": 1,
              "episode": 3,
              "source": "downloading",
              "downloadId": 42,
              "downloadStatus": "downloading",
              "videoPath": "/media/tv/Severance/S01E03.mkv",
              "videoFilename": "S01E03.mkv",
              "pathResolved": true,
              "existingSubtitles": [],
              "stagedSubtitles": [
                {
                  "id": 9,
                  "provider": "opensubtitles",
                  "providerFileId": 888123,
                  "language": "zh-cn",
                  "extension": ".srt",
                  "releaseName": "Severance.S01E03.WEB-DL",
                  "status": "staged",
                  "finalPath": null,
                  "errorMessage": null
                }
              ]
            },
            {
              "targetKey": "series:0:1:unmapped",
              "mediaType": "series",
              "imdbId": "tt11280740",
              "season": 0,
              "episode": 1,
              "source": "future_source",
              "pathResolved": false,
              "pathResolutionReason": "UNMAPPED_JELLYFIN_PATH"
            }
          ]
        }
        """

        let decoded = try JSONDecoder().decode(SubtitleTargetsResponse.self, from: Data(targetsJSON.utf8))
        XCTAssertEqual(decoded.mediaType, .series)
        XCTAssertTrue(decoded.hasConfiguredProvider)
        XCTAssertEqual(decoded.preferredLanguages, ["en", "zh-cn", "zh-tw"])
        XCTAssertEqual(decoded.jellyfinWarning, "Jellyfin temporarily unreachable")
        XCTAssertEqual(decoded.targets.count, 3)
        XCTAssertEqual(SubtitlePickerUtils.formatTargetLabel(decoded.targets[0]), "S01E01-E02")
        XCTAssertEqual(decoded.targets[1].stagedSubtitles.first?.providerFileId, "888123")
        XCTAssertEqual(decoded.targets[0].sourceBadgeLabel, "IN JELLYFIN")
        XCTAssertEqual(decoded.targets[1].sourceBadgeLabel, "DOWNLOADING")
        let queuedTarget = SubtitleTargetDTO(
            targetKey: "series:1:4:download:43",
            mediaType: .series,
            imdbId: "tt11280740",
            season: 1,
            episode: 4,
            source: .downloading,
            downloadId: 43,
            downloadStatus: .queued,
            videoPath: nil,
            videoFilename: "S01E04.mkv",
            pathResolved: true
        )
        XCTAssertEqual(queuedTarget.sourceBadgeLabel, "QUEUING")
        let pausedTarget = SubtitleTargetDTO(
            targetKey: "series:1:5:download:44",
            mediaType: .series,
            imdbId: "tt11280740",
            season: 1,
            episode: 5,
            source: .downloading,
            downloadId: 44,
            downloadStatus: .paused,
            videoPath: nil,
            videoFilename: "S01E05.mkv",
            pathResolved: true
        )
        XCTAssertEqual(pausedTarget.sourceBadgeLabel, "PAUSED")
        XCTAssertEqual(decoded.targets[2].source, .unknown("future_source"))
        XCTAssertFalse(SubtitlePickerUtils.isTargetActionable(decoded.targets[2]))

        let summary = SubtitlePickerUtils.summarizeTargetsEligibility(response: decoded, mediaType: .series)
        XCTAssertTrue(summary.canOpen)
        XCTAssertEqual(summary.actionableCount, 2)
        XCTAssertEqual(summary.unmappedCount, 1)
        XCTAssertEqual(summary.downloadingCount, 1)
        XCTAssertEqual(summary.onDiskCount, 2)
        XCTAssertNil(summary.disabledHint)

        let groups = SubtitlePickerUtils.groupTargetsBySeason(decoded.targets)
        XCTAssertEqual(groups.map(\.season), [1, 0])
        XCTAssertEqual(groups[0].label, "Season 1")
        XCTAssertEqual(groups[1].label, "Season 00 · Specials")
        XCTAssertTrue(groups[1].isSpecials)
    }

    func testOlderServerSettingsDecodeDefaults() throws {
        let olderPublicSettingsJSON = """
        {
          "hasAIOStreamsUrl": true,
          "aiostreamsHostHint": "addon.example.com",
          "jellyfinEnabled": false,
          "jellyfinUrl": null,
          "hasJellyfinApiKey": false,
          "jellyfinNamingEnabled": true,
          "maxConcurrentDownloads": 3,
          "downloadSplit": 16,
          "cachedOnlyDefault": true,
          "creditsEnabled": true,
          "defaultDailyCredits": 5,
          "serverTimezone": "UTC",
          "emailEnabled": false,
          "emailProvider": "resend",
          "emailFromAddress": null,
          "emailFromName": "bro-watch",
          "hasResendApiKey": false,
          "smtpHost": null,
          "smtpPort": 587,
          "smtpSecure": false,
          "smtpUser": null,
          "hasSmtpPassword": false,
          "adminDigest": { "mode": "debounce", "debounceMinutes": 10, "maxWaitMinutes": 60, "intervalHours": 4, "dailyTime": "09:00" },
          "userDigest": { "mode": "debounce", "debounceMinutes": 5, "maxWaitMinutes": 30, "intervalHours": 4, "dailyTime": "09:00" },
          "suppressEmailIfReadInApp": true,
          "notifyAdminOnDownloadFailed": false
        }
        """

        let decodedSettings = try JSONDecoder().decode(PublicSettings.self, from: Data(olderPublicSettingsJSON.utf8))
        XCTAssertFalse(decodedSettings.hasOpensubtitlesApiKey)
        XCTAssertNil(decodedSettings.opensubtitlesUsername)
        XCTAssertFalse(decodedSettings.hasOpensubtitlesPassword)
        XCTAssertEqual(decodedSettings.subtitlePreferredLanguages, ["en", "zh-cn", "zh-tw"])

        let olderDownloadDefaultsJSON = """
        {
          "cachedOnlyDefault": false,
          "jellyfinNamingEnabled": true,
          "jellyfinEnabled": true,
          "libraryRoots": []
        }
        """
        let decodedDefaults = try JSONDecoder().decode(DownloadDefaultsSettings.self, from: Data(olderDownloadDefaultsJSON.utf8))
        XCTAssertFalse(decodedDefaults.hasOpensubtitlesApiKey)
        XCTAssertEqual(decodedDefaults.subtitlePreferredLanguages, ["en", "zh-cn", "zh-tw"])
    }

    // MARK: - Pure Subtitle Picker Utils

    func testLanguageToggleAlwaysKeepsAtLeastOne() {
        let initial = ["en", "zh-cn"]
        let removedZh = SubtitlePickerUtils.toggleLanguageSelection(current: initial, code: "ZH-CN")
        XCTAssertEqual(removedZh, ["en"])

        // Attempting to remove the last remaining language keeps it
        let cannotRemoveLast = SubtitlePickerUtils.toggleLanguageSelection(current: removedZh, code: "en")
        XCTAssertEqual(cannotRemoveLast, ["en"])

        let addedTw = SubtitlePickerUtils.toggleLanguageSelection(current: cannotRemoveLast, code: "zh-tw")
        XCTAssertEqual(addedTw, ["en", "zh-tw"])
    }

    func testEligibilityDisabledHintsForMovieAndSeries() {
        let emptyMovie = SubtitleTargetsResponse(mediaType: .movie, imdbId: "tt15239678", hasConfiguredProvider: true, targets: [])
        let movieSummary = SubtitlePickerUtils.summarizeTargetsEligibility(response: emptyMovie, mediaType: .movie)
        XCTAssertFalse(movieSummary.canOpen)
        XCTAssertEqual(movieSummary.disabledHint, "Download this movie or add it to Jellyfin first to find subtitles.")

        let emptySeries = SubtitleTargetsResponse(mediaType: .series, imdbId: "tt11280740", hasConfiguredProvider: true, targets: [])
        let seriesSummary = SubtitlePickerUtils.summarizeTargetsEligibility(response: emptySeries, mediaType: .series)
        XCTAssertFalse(seriesSummary.canOpen)
        XCTAssertEqual(seriesSummary.disabledHint, "Download at least one episode or add it to Jellyfin first to find subtitles.")

        let loadingSummary = SubtitlePickerUtils.summarizeTargetsEligibility(response: nil, mediaType: .movie, loading: true)
        XCTAssertFalse(loadingSummary.canOpen)
        XCTAssertEqual(loadingSummary.disabledHint, "Checking library and active downloads…")
    }

    func testExistingAndStagedSubtitleBadgesAndHasAnyLanguage() {
        let target = SubtitleTargetDTO(
            targetKey: "movie:download:1",
            mediaType: .movie,
            imdbId: "tt15239678",
            source: .downloading,
            downloadId: 1,
            pathResolved: true,
            existingSubtitles: [
                ExistingSidecarSubtitleDTO(filename: "Dune (2024).en.srt", language: "en", extension: ".srt"),
            ],
            stagedSubtitles: [
                StagedSubtitleDTO(id: 1, provider: "opensubtitles", providerFileId: "10", language: "zh-cn", extension: ".srt", status: .staged),
                StagedSubtitleDTO(id: 2, provider: "opensubtitles", providerFileId: "11", language: "fr", extension: ".srt", status: .failed, errorMessage: "Quota exceeded"),
                StagedSubtitleDTO(id: 3, provider: "opensubtitles", providerFileId: "12", language: "es", extension: ".srt", status: .moved),
            ]
        )

        let badges = SubtitlePickerUtils.targetSubtitleBadges(target)
        XCTAssertEqual(badges.map(\.label), ["EN", "ZH-CN STAGED", "FR FAILED"])
        XCTAssertTrue(SubtitlePickerUtils.targetHasAnyLanguage(target, languages: ["zh-cn"]))
        XCTAssertFalse(SubtitlePickerUtils.targetHasAnyLanguage(target, languages: ["fr"]))
        XCTAssertFalse(SubtitlePickerUtils.targetHasAnyLanguage(target, languages: ["ja"]))
    }

    func testSearchValidationAndPayloadBuilder() {
        XCTAssertNotNil(
            SubtitlePickerUtils.validateSearchInput(matchImdb: false, imdbId: "tt15239678", query: "   ", languages: ["en"])
        )
        XCTAssertNil(
            SubtitlePickerUtils.validateSearchInput(matchImdb: false, imdbId: "tt15239678", query: "Dune 2024", languages: ["en"])
        )
        XCTAssertNil(
            SubtitlePickerUtils.validateSearchInput(matchImdb: true, imdbId: "tt15239678", query: "", languages: ["en", "zh-cn"])
        )

        let imdbPayload = SubtitlePickerUtils.buildSearchPayload(
            mediaType: .movie,
            imdbId: "tt15239678",
            season: 1,
            episode: 1,
            query: "",
            matchImdb: true,
            languages: ["en", "zh-cn"],
            videoFilename: "Dune.Part.Two.2024.2160p.mkv"
        )
        XCTAssertEqual(imdbPayload.imdbId, "tt15239678")
        XCTAssertNil(imdbPayload.season)
        XCTAssertNil(imdbPayload.episode)
        XCTAssertNil(imdbPayload.query)
        XCTAssertEqual(imdbPayload.matchImdb, true)

        let textOnlyPayload = SubtitlePickerUtils.buildSearchPayload(
            mediaType: .series,
            imdbId: "tt11280740",
            season: 2,
            episode: 1,
            query: "Severance FLUX",
            matchImdb: false,
            languages: ["en"],
            videoFilename: nil
        )
        XCTAssertNil(textOnlyPayload.imdbId)
        XCTAssertEqual(textOnlyPayload.season, 2)
        XCTAssertEqual(textOnlyPayload.episode, 1)
        XCTAssertEqual(textOnlyPayload.query, "Severance FLUX")
        XCTAssertEqual(textOnlyPayload.matchImdb, false)
    }

    func testBatchSubtitleRowsSwapSkipAndQuotaGuard() {
        let cEn1 = SubtitleCandidateDTO(providerFileId: "101", fileName: "ep1.en.srt", release: "FLUX.EN", language: "en", bestMatch: true)
        let cEn2 = SubtitleCandidateDTO(providerFileId: "102", fileName: "ep1.alt.en.srt", release: "SPARKS.EN", language: "en")
        let cZh1 = SubtitleCandidateDTO(providerFileId: "201", fileName: "ep1.zh-cn.srt", release: "FLUX.ZH", language: "zh-cn")

        let descriptors = [
            BatchSubtitleEpisodeDescriptor(season: 1, episode: 1, episodeTitle: "Pilot", targetKey: "k1", videoPath: "/media/tv/S01E01.mkv"),
            BatchSubtitleEpisodeDescriptor(season: 1, episode: 2, episodeTitle: "Second", targetKey: "k2", downloadId: 77),
        ]

        let response = BatchSubtitleMatchResponse(
            imdbId: "tt11280740",
            season: 1,
            languages: ["en", "zh-cn"],
            results: [
                BatchSubtitleEpisodeResult(
                    episode: 1,
                    targetKey: "k1",
                    matchedSubtitle: cEn1,
                    matchedByLanguage: ["en": cEn1, "zh-cn": cZh1],
                    alternatives: [cEn1, cEn2, cZh1]
                ),
                BatchSubtitleEpisodeResult(
                    episode: 2,
                    targetKey: "k2",
                    matchedSubtitle: cEn2,
                    matchedByLanguage: ["en": cEn2, "zh-cn": nil],
                    alternatives: [cEn2]
                ),
            ],
            totalMatched: 2,
            quota: SubtitleQuotaInfo(remaining: 2, resetTimeUtc: "2026-12-26T00:00:00Z")
        )

        var rows = SubtitlePickerUtils.createBatchSubtitleRows(descriptors: descriptors, response: response)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(SubtitlePickerUtils.countBatchSelectedSubtitles(rows: rows, languages: ["en", "zh-cn"]), 3)

        // 3 selected > 2 remaining -> danger quota guard
        let dangerGuard = SubtitlePickerUtils.evaluateQuotaGuard(selectedCount: 3, quota: response.quota)
        XCTAssertTrue(dangerGuard.exceedsQuota)
        XCTAssertEqual(dangerGuard.severity, .danger)

        // Swap S01E01 en -> cEn2, skip zh-cn -> 2 selected == 2 remaining (low warning)
        rows = SubtitlePickerUtils.swapBatchSelection(rows: rows, rowKey: rows[0].rowKey, language: "en", providerFileId: "102")
        rows = SubtitlePickerUtils.swapBatchSelection(rows: rows, rowKey: rows[0].rowKey, language: "zh-cn", providerFileId: nil)
        XCTAssertEqual(rows[0].selectedByLanguage["en"]?.providerFileId, "102")
        XCTAssertNil(rows[0].selectedByLanguage["zh-cn"])
        XCTAssertEqual(SubtitlePickerUtils.countBatchSelectedSubtitles(rows: rows, languages: ["en", "zh-cn"]), 2)

        let lowGuard = SubtitlePickerUtils.evaluateQuotaGuard(selectedCount: 2, quota: response.quota)
        XCTAssertFalse(lowGuard.exceedsQuota)
        XCTAssertTrue(lowGuard.isLow)
        XCTAssertEqual(lowGuard.severity, .warning)

        let downloadItems = SubtitlePickerUtils.buildBatchDownloadItems(rows: rows, languages: ["en", "zh-cn"])
        XCTAssertEqual(downloadItems.count, 2)
        XCTAssertEqual(downloadItems[0].videoPath, "/media/tv/S01E01.mkv")
        XCTAssertNil(downloadItems[0].downloadId)
        XCTAssertEqual(downloadItems[1].downloadId, 77)
        XCTAssertNil(downloadItems[1].videoPath)

        let selectionMap = SubtitlePickerUtils.buildBatchSelectionsMap(rows: rows, languages: ["en", "zh-cn"])
        XCTAssertEqual(selectionMap["1:1"]?.map(\.providerFileId), ["102"])
        XCTAssertEqual(selectionMap["1:2"]?.map(\.providerFileId), ["102"])
    }

    func testWarningsFormattingAndChunking() {
        XCTAssertNil(SubtitlePickerUtils.formatWarningsSummary(nil))
        XCTAssertNil(SubtitlePickerUtils.formatWarningsSummary([]))

        let w1 = SubtitleWarningDTO(providerFileId: "10", language: "zh-cn", code: "QUOTA_EXCEEDED", message: "Daily quota reached")
        let w2 = SubtitleWarningDTO(providerFileId: "11", language: "en", code: "UPSTREAM_502", message: "Timeout")
        XCTAssertEqual(
            SubtitlePickerUtils.formatWarningsSummary([w1]),
            "Subtitle (ZH-CN) failed: Daily quota reached"
        )
        XCTAssertTrue(
            SubtitlePickerUtils.formatWarningsSummary([w1, w2])?.contains("2 subtitles failed to stage") == true
        )

        let items = (1...55).map { idx in
            DownloadSubtitleItemPayload(providerFileId: "\(idx)", language: "en", videoPath: "/media/movies/m.mkv")
        }
        let chunks = SubtitlePickerUtils.chunkDownloadItems(items, chunkSize: 50)
        XCTAssertEqual(chunks.map(\.count), [50, 5])
    }

    // MARK: - API Client Integration

    func testSubtitleAPIClientRoutesAndPayloads() async throws {
        let client = BroWatchAPIClient(protocolClasses: [SubtitleTestURLProtocol.self])

        SubtitleTestURLProtocol.handler = { req in
            let url = req.url!
            let path = url.path
            SubtitleTestURLProtocol.record("\(req.httpMethod ?? "GET") \(path)")
            let ok200 = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!

            switch (req.httpMethod ?? "GET", path) {
            case ("POST", "/api/settings/test-opensubtitles"):
                return (ok200, Data(#"{"ok":true,"authenticated":true,"remaining":19,"allowedDownloads":20,"userLevel":"VIP"}"#.utf8))
            case ("GET", "/api/subtitles/targets"):
                return (ok200, Data(#"{"mediaType":"movie","imdbId":"tt0133093","hasConfiguredProvider":true,"preferredLanguages":["en"],"targets":[]}"#.utf8))
            case ("POST", "/api/subtitles/search"):
                return (ok200, Data(#"{"provider":"opensubtitles","languages":["en"],"matchImdb":true,"queryUsed":null,"results":[{"provider":"opensubtitles","providerFileId":"999","fileName":"m.en.srt","release":"Matrix.FLUX","language":"en","extension":".srt","downloadCount":500,"rating":9.0,"fromTrusted":true,"hearingImpaired":false,"foreignPartsOnly":false,"aiTranslated":false,"machineTranslated":false,"fps":23.976,"uploader":"u","matchScore":90,"bestMatch":true}]}"#.utf8))
            case ("POST", "/api/subtitles/batch-match"):
                return (ok200, Data(#"{"provider":"opensubtitles","imdbId":"tt11280740","season":1,"languages":["en"],"results":[{"episode":1,"matchedSubtitle":null,"matchedByLanguage":{"en":null},"alternatives":[]}],"totalMatched":0,"quota":{"remaining":15,"resetTimeUtc":"2026-12-26T00:00:00Z"}}"#.utf8))
            case ("POST", "/api/subtitles/download"):
                return (ok200, Data(#"{"result":{"status":"saved","provider":"opensubtitles","providerFileId":"999","language":"en","filename":"Matrix.en.srt"},"quota":{"remaining":14,"resetTimeUtc":"2026-12-26T00:00:00Z"}}"#.utf8))
            default:
                return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data(#"{"error":"Not found"}"#.utf8))
            }
        }

        let testRes = try await client.testOpenSubtitles(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: TestOpenSubtitlesPayload(opensubtitlesApiKey: "k123")
        )
        XCTAssertTrue(testRes.ok)
        XCTAssertEqual(testRes.remaining, 19)

        let targets = try await client.fetchSubtitleTargets(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            mediaType: .movie,
            imdbId: "tt0133093"
        )
        XCTAssertTrue(targets.hasConfiguredProvider)

        let search = try await client.searchSubtitles(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: SubtitleSearchRequestPayload(mediaType: .movie, imdbId: "tt0133093", matchImdb: true, languages: ["en"])
        )
        XCTAssertEqual(search.results.first?.providerFileId, "999")

        let batch = try await client.batchMatchSubtitles(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: BatchSubtitleMatchRequestPayload(
                imdbId: "tt11280740",
                season: 1,
                languages: ["en"],
                episodes: [BatchSubtitleEpisodeInput(episode: 1)]
            )
        )
        XCTAssertEqual(batch.quota.remaining, 15)

        let dl = try await client.downloadSubtitleSingle(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: DownloadSubtitleItemPayload(providerFileId: "999", language: "en", videoPath: "/media/movies/Matrix.mkv")
        )
        XCTAssertEqual(dl.result.status, .saved)
        XCTAssertEqual(dl.quota.remaining, 14)

        XCTAssertEqual(SubtitleTestURLProtocol.recordedPaths, [
            "POST /api/settings/test-opensubtitles",
            "GET /api/subtitles/targets",
            "POST /api/subtitles/search",
            "POST /api/subtitles/batch-match",
            "POST /api/subtitles/download",
        ])
    }
}

private final class SubtitleTestURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) private static var _recordedPaths: [String] = []

    static var recordedPaths: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _recordedPaths
    }

    static func record(_ entry: String) {
        lock.lock()
        _recordedPaths.append(entry)
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        _recordedPaths = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
