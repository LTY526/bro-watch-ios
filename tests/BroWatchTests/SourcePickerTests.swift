import Foundation
import XCTest
@testable import BroWatch

@MainActor
final class SourcePickerTests: XCTestCase {
    private let server = ServerProfile(name: "Home", baseURL: "https://watch.example.com")

    override func setUp() {
        super.setUp()
        SourcePickerTestURLProtocol.reset()
    }

    // MARK: - DTO Decoding & Unknown Enum Tolerance

    func testStreamAndBatchMatchDTODecodingAndUnknownEnums() throws {
        let streamsJSON = """
        {
          "type": "series",
          "id": "tt11280740:2:1",
          "streams": [
            {
              "id": "s1",
              "playable": true,
              "unsupportedReason": null,
              "url": "https://cdn.example.com/severance-s02e01.mkv",
              "proxyHeaders": { "User-Agent": "BroWatch/1.0" },
              "rejectedHeaders": [],
              "filename": "Severance.S02E01.2160p.DV.HEVC.DDP5.1-FLUX.mkv",
              "sizeBytes": 4294967296,
              "resolution": "4K",
              "codec": "HEVC",
              "hdr": ["DV", "HDR10"],
              "audio": ["DDP", "Atmos"],
              "audioChannels": ["5.1"],
              "languages": ["English"],
              "subtitles": ["English", "Spanish"],
              "releaseGroup": "FLUX",
              "bingeGroup": "flux-2160p",
              "cacheStatus": "cached",
              "addonName": "Torrentio",
              "rawName": "4K DV FLUX",
              "rawDescription": "Severance S02E01 4GB",
              "sourceFingerprint": {
                "releaseGroup": "FLUX",
                "resolution": "2160p",
                "codec": "HEVC",
                "hdr": ["DV", "HDR10"],
                "audio": ["DDP", "Atmos"],
                "sizeBytes": 4294967296,
                "bingeGroup": "flux-2160p",
                "filename": "Severance.S02E01.2160p.DV.HEVC.DDP5.1-FLUX.mkv",
                "cacheStatus": "cached"
              }
            },
            {
              "id": "s2",
              "playable": false,
              "unsupportedReason": "future_reason",
              "url": null,
              "proxyHeaders": null,
              "rejectedHeaders": ["Cookie"],
              "filename": null,
              "sizeBytes": null,
              "resolution": null,
              "codec": null,
              "hdr": [],
              "audio": [],
              "releaseGroup": null,
              "bingeGroup": null,
              "cacheStatus": "future_cache",
              "addonName": "AddonX",
              "rawName": "Info row",
              "rawDescription": "Rate limited",
              "sourceFingerprint": {
                "releaseGroup": null,
                "resolution": null,
                "codec": null,
                "hdr": [],
                "audio": [],
                "sizeBytes": null,
                "bingeGroup": null,
                "filename": null
              }
            }
          ]
        }
        """

        let decoded = try JSONDecoder().decode(StreamsResponse.self, from: Data(streamsJSON.utf8))
        XCTAssertEqual(decoded.type, .series)
        XCTAssertEqual(decoded.id, "tt11280740:2:1")
        XCTAssertEqual(decoded.streams.count, 2)
        XCTAssertEqual(decoded.streams[0].cacheStatus, .cached)
        XCTAssertEqual(decoded.streams[0].audioChannels, ["5.1"])
        XCTAssertEqual(decoded.streams[0].languages, ["English"])
        XCTAssertEqual(decoded.streams[0].subtitles, ["English", "Spanish"])
        XCTAssertEqual(decoded.streams[1].unsupportedReason, .unknown("future_reason"))
        XCTAssertEqual(decoded.streams[1].cacheStatus, .other("future_cache"))

        let batchJSON = """
        {
          "results": [
            {
              "episode": 2,
              "confidence": "high",
              "matchedStream": null,
              "alternatives": []
            },
            {
              "episode": 3,
              "confidence": "future_level",
              "matchedStream": null,
              "alternatives": [],
              "error": "Timeout"
            }
          ]
        }
        """
        let batchDecoded = try JSONDecoder().decode(BatchMatchResponse.self, from: Data(batchJSON.utf8))
        XCTAssertEqual(batchDecoded.results.count, 2)
        XCTAssertEqual(batchDecoded.results[0].confidence, .high)
        XCTAssertEqual(batchDecoded.results[1].confidence, .unknown("future_level"))
        XCTAssertEqual(batchDecoded.results[1].error, "Timeout")
    }

    func testFilesystemBrowsePreviewAndLastDestinationDecoding() throws {
        let browseJSON = """
        {
          "path": "/media/tv/Severance",
          "mountRoot": "/media/tv",
          "parentPath": "/media/tv",
          "directories": [
            { "name": ".incomplete", "path": "/media/tv/Severance/.incomplete", "type": "directory" },
            { "name": "Season 01", "path": "/media/tv/Severance/Season 01", "type": "directory" }
          ],
          "files": []
        }
        """
        let browse = try JSONDecoder().decode(BrowseMediaResult.self, from: Data(browseJSON.utf8))
        XCTAssertEqual(browse.visibleDirectories.map(\.name), ["Season 01"])
        XCTAssertEqual(browse.breadcrumbs.map(\.label), ["/media/tv", "Severance"])
        XCTAssertEqual(browse.breadcrumbs.map(\.path), ["/media/tv", "/media/tv/Severance"])

        let previewJSON = """
        {
          "mountRoot": "/media/tv",
          "baseDir": "/media/tv",
          "directoryPath": "/media/tv/Severance (2022)/Season 02",
          "filename": "Severance S02E01.mkv",
          "fullPath": "/media/tv/Severance (2022)/Season 02/Severance S02E01.mkv",
          "relativePath": "Severance (2022)/Season 02/Severance S02E01.mkv",
          "exists": true,
          "collision": true,
          "resolvedPath": "/media/tv/Severance (2022)/Season 02/Severance S02E01 (1).mkv",
          "detectedNaming": {
            "style": "sxe_token",
            "seasonFolderPattern": "season_pad2",
            "sampleFilename": "Severance S01E01.mkv",
            "sampleCount": 9,
            "summary": "Season 01 / S01E01"
          }
        }
        """
        let preview = try JSONDecoder().decode(PreviewPathResponse.self, from: Data(previewJSON.utf8))
        XCTAssertTrue(preview.collision)
        XCTAssertEqual(preview.detectedNaming?.sampleCount, 9)
        XCTAssertEqual(preview.detectedNaming?.sampleFilename, "Severance S01E01.mkv")

        let lastDestJSON = """
        {
          "lastDestination": {
            "destinationBaseDir": "/media/tv",
            "useJellyfinNaming": true,
            "smartNaming": true,
            "updatedAt": 1700000000000
          }
        }
        """
        let lastDest = try JSONDecoder().decode(LastDestinationResponse.self, from: Data(lastDestJSON.utf8))
        XCTAssertEqual(lastDest.lastDestination?.destinationBaseDir, "/media/tv")
        XCTAssertEqual(lastDest.lastDestination?.useJellyfinNaming, true)
        XCTAssertEqual(lastDest.lastDestination?.smartNaming, true)
    }

    // MARK: - Stream Filtering, Sorting, Normalization & Uncached Gate

    func testStreamFilteringSortingResolutionNormalizationAndPlayableOnly() {
        let s4kCached = makeStream(
            id: "1",
            playable: true,
            resolution: "4K",
            sizeBytes: 8_000_000_000,
            cacheStatus: .cached,
            releaseGroup: "FLUX",
            languages: ["English"]
        )
        let s1080Uncached = makeStream(
            id: "2",
            playable: true,
            resolution: "FHD",
            sizeBytes: 2_000_000_000,
            cacheStatus: .uncached,
            releaseGroup: "NTb",
            languages: ["French"]
        )
        let s1080Cached = makeStream(
            id: "3",
            playable: true,
            resolution: "1080p",
            sizeBytes: 3_500_000_000,
            cacheStatus: .cached,
            releaseGroup: "SPARKS",
            languages: ["English"]
        )
        let unsupported = makeStream(
            id: "4",
            playable: false,
            unsupportedReason: .infoHash,
            url: nil,
            resolution: "2160p",
            sizeBytes: 9_000_000_000,
            cacheStatus: .unknown,
            releaseGroup: "TORRENT"
        )

        let streams = [s4kCached, s1080Uncached, s1080Cached, unsupported]

        XCTAssertEqual(SourcePickerUtils.normalizeResolutionTag("4K"), "2160p")
        XCTAssertEqual(SourcePickerUtils.normalizeResolutionTag("UHD"), "2160p")
        XCTAssertEqual(SourcePickerUtils.normalizeResolutionTag("FHD"), "1080p")
        XCTAssertEqual(SourcePickerUtils.normalizeResolutionTag("HD"), "720p")
        XCTAssertEqual(SourcePickerUtils.normalizeResolutionTag("SD"), "480p")

        // Cached-only hides uncached playable streams, keeps unsupported when playableOnly is false
        let cachedFiltered = SourcePickerUtils.filterAndSortStreams(
            streams,
            criteria: StreamFilterCriteria(
                resolution: "all",
                cachedOnly: true,
                playableOnly: false,
                query: "",
                sort: .addon
            )
        )
        XCTAssertEqual(cachedFiltered.map(\.id), ["1", "3", "4"])

        // Playable-only hides unsupported streams
        let playableOnly = SourcePickerUtils.filterAndSortStreams(
            streams,
            criteria: StreamFilterCriteria(
                resolution: "all",
                cachedOnly: false,
                playableOnly: true,
                query: "",
                sort: .sizeDesc
            )
        )
        XCTAssertEqual(playableOnly.map(\.id), ["1", "3", "2"])

        // Size ascending keeps playable items ahead of unsupported
        let sizeAsc = SourcePickerUtils.filterAndSortStreams(
            streams,
            criteria: StreamFilterCriteria(
                resolution: "all",
                cachedOnly: false,
                playableOnly: false,
                query: "",
                sort: .sizeAsc
            )
        )
        XCTAssertEqual(sizeAsc.map(\.id), ["2", "3", "1", "4"])

        // Resolution filter matches normalized UHD/4K -> 2160p and excludes unsupported
        let res2160 = SourcePickerUtils.filterAndSortStreams(
            streams,
            criteria: StreamFilterCriteria(
                resolution: "2160p",
                cachedOnly: false,
                playableOnly: false,
                query: "",
                sort: .addon
            )
        )
        XCTAssertEqual(res2160.map(\.id), ["1"])

        // Text search matches languages / releaseGroup
        let frenchQuery = SourcePickerUtils.filterAndSortStreams(
            streams,
            criteria: StreamFilterCriteria(
                resolution: "all",
                cachedOnly: false,
                playableOnly: false,
                query: "french",
                sort: .addon
            )
        )
        XCTAssertEqual(frenchQuery.map(\.id), ["2"])

        XCTAssertTrue(SourcePickerUtils.requiresUncachedConfirmation(s1080Uncached))
        XCTAssertFalse(SourcePickerUtils.requiresUncachedConfirmation(s4kCached))
        XCTAssertFalse(SourcePickerUtils.requiresUncachedConfirmation(unsupported))
    }

    // MARK: - Season Grouping, Batch Rows & Disposition Payload Assembly

    func testSeasonGroupingPlacesSpecialsLastAndDeduplicatesEpisodes() {
        let selections: [BatchEpisodeSelection] = [
            BatchEpisodeSelection(season: 0, episode: 1, episodeTitle: "Special", requestItemId: 1),
            BatchEpisodeSelection(season: 2, episode: 3, episodeTitle: "Ep 3", requestItemId: 2),
            BatchEpisodeSelection(season: 1, episode: 2, episodeTitle: "Ep 2", requestItemId: 3),
            BatchEpisodeSelection(season: 1, episode: 1, episodeTitle: "Ep 1", requestItemId: 4),
            BatchEpisodeSelection(season: 1, episode: 2, episodeTitle: "Dup", requestItemId: 5),
        ]

        let grouped = SourcePickerUtils.groupSelectionsBySeason(selections)
        XCTAssertEqual(grouped.map(\.season), [1, 2, 0])
        XCTAssertEqual(grouped[0].episodes.map(\.episode), [1, 2])
        XCTAssertEqual(grouped[1].episodes.map(\.episode), [3])
        XCTAssertEqual(grouped[2].episodes.map(\.episode), [1])
    }

    func testBatchReviewRowsAlternativeSelectionAndPayloadBuilders() throws {
        let anchorStream = makeStream(
            id: "ep1-flux",
            playable: true,
            url: "https://cdn.example.com/s02e01.mkv",
            filename: "Severance.S02E01.mkv",
            sizeBytes: 3_000_000_000,
            cacheStatus: .cached,
            releaseGroup: "FLUX"
        )
        let ep2Matched = makeStream(
            id: "ep2-flux",
            playable: true,
            url: "https://cdn.example.com/s02e02.mkv",
            filename: "Severance.S02E02.mkv",
            sizeBytes: 3_100_000_000,
            cacheStatus: .cached,
            releaseGroup: "FLUX"
        )
        let ep2Alt = makeStream(
            id: "ep2-ntb",
            playable: true,
            url: "https://cdn.example.com/s02e02-ntb.mp4",
            filename: "Severance.S02E02.NTb.mp4",
            sizeBytes: 2_500_000_000,
            cacheStatus: .cached,
            releaseGroup: "NTb"
        )

        let episodes = [
            BatchEpisodeSelection(season: 2, episode: 1, episodeTitle: "Hello, Ms. Cobel", requestItemId: 201),
            BatchEpisodeSelection(season: 2, episode: 2, episodeTitle: "Goodbye, Mrs. Selvig", requestItemId: 202),
            BatchEpisodeSelection(season: 2, episode: 3, episodeTitle: "Who Is Alive?", requestItemId: 203),
        ]

        let matchResults = [
            BatchMatchEpisodeResult(
                episode: 2,
                confidence: .high,
                matchedStream: ep2Matched,
                alternatives: [ep2Matched, ep2Alt],
                error: nil
            ),
            BatchMatchEpisodeResult(
                episode: 3,
                confidence: .none,
                matchedStream: nil,
                alternatives: [],
                error: "No match"
            ),
        ]

        var rows = SourcePickerUtils.createBatchReviewRows(
            season: 2,
            episodes: episodes,
            anchorEpisode: 1,
            anchorStream: anchorStream,
            anchorAlternatives: [anchorStream],
            matchResults: matchResults,
            isRequestFulfillment: true
        )

        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0].confidence, .high)
        XCTAssertEqual(rows[0].action, .download)
        XCTAssertEqual(rows[1].confidence, .high)
        XCTAssertTrue(SourcePickerUtils.shouldShowAlternativeSelector(rows[1]))
        XCTAssertEqual(rows[2].confidence, .none)
        XCTAssertEqual(rows[2].action, .pending)

        // Swap ep2 to alternative stream
        rows[1] = SourcePickerUtils.applyAlternativeSelection(row: rows[1], streamID: "ep2-ntb")
        XCTAssertEqual(rows[1].selectedStream?.id, "ep2-ntb")
        XCTAssertEqual(rows[1].action, .download)

        // Set ep3 to decline with blank reason -> must fail validation
        rows[2].action = .decline
        rows[2].reason = "   "
        XCTAssertThrowsError(
            try SourcePickerUtils.buildFulfillRequestPayload(
                rows: rows,
                expectedVersion: 5,
                destinationDir: "/media/tv",
                useJellyfinNaming: true,
                smartNaming: true,
                collisionPolicy: .suffix,
                triggerJellyfinRefresh: true
            )
        )

        // Provide valid decline reason -> builds strict fulfill payload
        rows[2].reason = "Not released yet"
        let fulfillPayload = try SourcePickerUtils.buildFulfillRequestPayload(
            rows: rows,
            expectedVersion: 5,
            destinationDir: "/media/tv",
            useJellyfinNaming: true,
            smartNaming: true,
            collisionPolicy: .suffix,
            triggerJellyfinRefresh: true
        )

        XCTAssertEqual(fulfillPayload.expectedVersion, 5)
        XCTAssertEqual(fulfillPayload.triggerJellyfinRefresh, true)
        XCTAssertEqual(fulfillPayload.dispositions.count, 3)
        XCTAssertEqual(fulfillPayload.dispositions[0].action, .download)
        XCTAssertEqual(fulfillPayload.dispositions[1].stream?.extension, "mp4")
        XCTAssertEqual(fulfillPayload.dispositions[1].destination?.collisionPolicy, .suffix)
        XCTAssertEqual(fulfillPayload.dispositions[2].action, .decline)
        XCTAssertEqual(fulfillPayload.dispositions[2].reason, "Not released yet")

        // Direct download payload assembly skips non-download rows and forwards posterUrl
        let directPayloads = SourcePickerUtils.buildDirectDownloadPayloads(
            rows: rows,
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            year: "2022",
            posterUrl: "https://images.example.com/severance.jpg",
            destinationDir: "/media/tv",
            useJellyfinNaming: true,
            smartNaming: true,
            collisionPolicy: .error
        )
        XCTAssertEqual(directPayloads.count, 2)
        XCTAssertEqual(directPayloads[0].episode, 1)
        XCTAssertEqual(directPayloads[1].episode, 2)
        XCTAssertEqual(directPayloads[1].extension, "mp4")
        XCTAssertEqual(directPayloads[0].posterUrl, "https://images.example.com/severance.jpg")
        XCTAssertEqual(directPayloads[1].posterUrl, "https://images.example.com/severance.jpg")
        let encodedDirect = try JSONEncoder().encode(directPayloads[0])
        let encodedDirectJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedDirect) as? [String: Any])
        XCTAssertEqual(encodedDirectJSON["posterUrl"] as? String, "https://images.example.com/severance.jpg")
    }

    // MARK: - API Client Methods (Streams, Batch Match, Files)

    func testStreamsAndFilesAPIClientEndpoints() async throws {
        let client = BroWatchAPIClient(protocolClasses: [SourcePickerTestURLProtocol.self])
        SourcePickerTestURLProtocol.handler = { request in
            let url = request.url!
            switch (request.httpMethod, url.path) {
            case ("GET", "/api/streams/series/tt11280740:2:1"):
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"type":"series","id":"tt11280740:2:1","streams":[]}"#.utf8)
                )
            case ("POST", "/api/streams/batch-match"):
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"results":[{"episode":2,"confidence":"medium","matchedStream":null,"alternatives":[]}]}"#.utf8)
                )
            case ("GET", "/api/files/roots"):
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"roots":[{"path":"/media/movies","exists":true,"writable":true}]}"#.utf8)
                )
            case ("POST", "/api/files/mkdir"):
                return (
                    HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"path":"/media/movies/SciFi","mountRoot":"/media/movies","name":"SciFi"}"#.utf8)
                )
            default:
                return (
                    HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"error":"Not found"}"#.utf8)
                )
            }
        }

        let streams = try await client.fetchStreams(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            mediaType: .series,
            stremioId: "tt11280740:2:1"
        )
        XCTAssertEqual(streams.id, "tt11280740:2:1")

        let batch = try await client.batchMatchStreams(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            payload: BatchMatchRequestPayload(
                imdbId: "tt11280740",
                season: 2,
                anchorEpisode: 1,
                anchorFingerprint: SourceFingerprint(
                    releaseGroup: "FLUX",
                    resolution: "2160p",
                    codec: "HEVC",
                    hdr: ["DV"],
                    audio: ["DDP"],
                    sizeBytes: 1_000,
                    bingeGroup: nil,
                    filename: "ep1.mkv",
                    cacheStatus: .cached
                ),
                anchorBingeGroup: nil,
                targetEpisodes: [2],
                preferCached: true
            )
        )
        XCTAssertEqual(batch.results.first?.confidence, .medium)

        let roots = try await client.fetchMediaRoots(baseURL: server.baseURL, token: "tok", serverID: server.id)
        XCTAssertEqual(roots.roots.first?.path, "/media/movies")

        let created = try await client.createMediaDirectory(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            parentPath: "/media/movies",
            name: "SciFi"
        )
        XCTAssertEqual(created.path, "/media/movies/SciFi")
    }

    // MARK: - Parity Fixes (H19, M22, L2, L4)

    func testAllowedBatchActionsAndDispositionLabels() {
        let stream = makeStream(id: "s1", playable: true, url: "https://cdn.example.com/s1.mkv")
        let matchedRow = BatchReviewRow(
            season: 1,
            episode: 1,
            episodeTitle: "Pilot",
            requestItemId: 10,
            confidence: .high,
            selectedStream: stream,
            alternatives: [stream],
            action: .download,
            note: "",
            reason: "",
            loadingStreams: false,
            error: nil
        )
        let unmatchedRow = BatchReviewRow(
            season: 1,
            episode: 2,
            episodeTitle: "Second",
            requestItemId: 11,
            confidence: .none,
            selectedStream: nil,
            alternatives: [],
            action: .pending,
            note: "",
            reason: "",
            loadingStreams: false,
            error: nil
        )

        // Direct batch download mode (context.requestId == nil)
        XCTAssertEqual(
            SourcePickerUtils.allowedBatchActions(for: matchedRow, isRequestFulfillment: false),
            [.download, .pending]
        )
        XCTAssertEqual(
            SourcePickerUtils.allowedBatchActions(for: unmatchedRow, isRequestFulfillment: false),
            [.pending]
        )
        XCTAssertEqual(
            SourcePickerUtils.dispositionLabel(for: .pending, isRequestFulfillment: false),
            "Skip"
        )

        // Request fulfillment mode (context.requestId != nil)
        XCTAssertEqual(
            SourcePickerUtils.allowedBatchActions(for: matchedRow, isRequestFulfillment: true),
            [.download, .pending, .external, .decline]
        )
        XCTAssertEqual(
            SourcePickerUtils.allowedBatchActions(for: unmatchedRow, isRequestFulfillment: true),
            [.pending, .external, .decline]
        )
        XCTAssertFalse(
            SourcePickerUtils.allowedBatchActions(for: unmatchedRow, isRequestFulfillment: true).contains(.download)
        )
        XCTAssertEqual(
            SourcePickerUtils.dispositionLabel(for: .pending, isRequestFulfillment: true),
            "Keep Pending"
        )
    }

    func testPlayableStreamCountExcludesUnsupportedAndNullURL() {
        let playable = makeStream(id: "1", playable: true, url: "https://cdn.example.com/1.mkv")
        let missingURL = makeStream(id: "2", playable: true, url: nil)
        let errorRow = makeStream(id: "3", playable: false, unsupportedReason: .errorRow, url: nil)
        let torrent = makeStream(id: "4", playable: false, unsupportedReason: .infoHash, url: nil)

        XCTAssertEqual(SourcePickerUtils.playableStreamCount([playable, missingURL, errorRow, torrent]), 1)
        XCTAssertEqual(SourcePickerUtils.playableStreamCount([missingURL, errorRow, torrent]), 0)
    }

    func testFetchStreamsDoesNotDoublePercentEncode() async throws {
        let client = BroWatchAPIClient(protocolClasses: [SourcePickerTestURLProtocol.self])
        nonisolated(unsafe) var capturedAbsoluteURL: String?

        SourcePickerTestURLProtocol.handler = { request in
            capturedAbsoluteURL = request.url?.absoluteString
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(#"{"type":"series","id":"tt 100%:2:1","streams":[]}"#.utf8)
            )
        }

        _ = try await client.fetchStreams(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            mediaType: .series,
            stremioId: "tt 100%:2:1"
        )

        let urlStr = try XCTUnwrap(capturedAbsoluteURL)
        XCTAssertTrue(urlStr.contains("/api/streams/series/tt%20100%25:2:1"), "Got URL: \(urlStr)")
        XCTAssertFalse(urlStr.contains("%2520"), "Must not double percent-encode space: \(urlStr)")
        XCTAssertFalse(urlStr.contains("%2525"), "Must not double percent-encode percent sign: \(urlStr)")
    }

    func testBuildFulfillRequestPayloadOmitsTriggerRefreshWhenNil() throws {
        let stream = makeStream(id: "s1", playable: true, url: "https://cdn.example.com/s1.mkv")
        let row = BatchReviewRow(
            season: -1,
            episode: -1,
            episodeTitle: "Dune",
            requestItemId: 4201,
            confidence: .high,
            selectedStream: stream,
            alternatives: [stream],
            action: .download,
            note: "",
            reason: "",
            loadingStreams: false,
            error: nil
        )
        let payload = try SourcePickerUtils.buildFulfillRequestPayload(
            rows: [row],
            expectedVersion: 2,
            destinationDir: "/media/movies",
            useJellyfinNaming: true,
            smartNaming: nil,
            collisionPolicy: .error,
            triggerJellyfinRefresh: nil
        )
        let data = try JSONEncoder().encode(payload)
        let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(obj["triggerJellyfinRefresh"])
    }

    func testSourcePickerPreferencesCacheScopingReconciliationAndFallback() throws {
        let suiteName = "bro-watch.test.source-picker-prefs.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let serverA = UUID()
        let serverB = UUID()

        // 1. UserDefaults cache isolates by (server.id, user.id)
        SourcePickerPreferencesCache.save(
            SourcePickerCachedPreferences(resolution: "1080p", sortOrder: .sizeDesc, cachedOnly: false),
            serverID: serverA,
            userID: 1,
            defaults: defaults
        )
        SourcePickerPreferencesCache.save(
            SourcePickerCachedPreferences(resolution: "2160p", sortOrder: .sizeAsc, cachedOnly: true),
            serverID: serverA,
            userID: 2,
            defaults: defaults
        )
        SourcePickerPreferencesCache.save(
            SourcePickerCachedPreferences(resolution: "720p", sortOrder: .addon, cachedOnly: false),
            serverID: serverB,
            userID: 1,
            defaults: defaults
        )

        XCTAssertEqual(
            SourcePickerPreferencesCache.load(serverID: serverA, userID: 1, defaults: defaults),
            SourcePickerCachedPreferences(resolution: "1080p", sortOrder: .sizeDesc, cachedOnly: false)
        )
        XCTAssertEqual(
            SourcePickerPreferencesCache.load(serverID: serverA, userID: 2, defaults: defaults),
            SourcePickerCachedPreferences(resolution: "2160p", sortOrder: .sizeAsc, cachedOnly: true)
        )
        XCTAssertEqual(
            SourcePickerPreferencesCache.load(serverID: serverB, userID: 1, defaults: defaults),
            SourcePickerCachedPreferences(resolution: "720p", sortOrder: .addon, cachedOnly: false)
        )

        // 2. Coordinator seeds from scoped cache; in-flight GET does NOT clobber fresh user tap
        var coordinator = SourcePickerPreferencesCoordinator(serverID: serverA, userID: 1, defaults: defaults)
        XCTAssertTrue(coordinator.hasLocalCache)
        XCTAssertEqual(coordinator.values.resolution, "1080p")
        XCTAssertEqual(coordinator.values.sortOrder, .sizeDesc)
        XCTAssertEqual(coordinator.values.cachedOnly, false)

        // Admin taps 2160p while GET /api/me/source-picker-preferences is still in flight
        let payload = coordinator.recordUserEdit(
            resolution: "2160p",
            serverID: serverA,
            userID: 1,
            defaults: defaults
        )
        XCTAssertEqual(payload, UpdateSourcePickerPreferencesPayload(resolution: "2160p", sortOrder: .sizeDesc, cachedOnly: false))

        // In-flight GET returns stale server prefs -> unedited fields reconcile, edited resolution stays "2160p"
        let serverDTO = SourcePickerPreferencesDTO(
            resolution: "720p",
            sortOrder: .sizeAsc,
            cachedOnly: true,
            isDefault: false,
            updatedAt: 1_700_000_000_000
        )
        coordinator.reconcileServerPreferences(serverDTO, serverID: serverA, userID: 1, defaults: defaults)
        XCTAssertEqual(coordinator.values.resolution, "2160p", "In-flight GET must not clobber fresh user edit")
        XCTAssertEqual(coordinator.values.sortOrder, .sizeAsc, "Unedited field should reconcile from server")
        XCTAssertEqual(coordinator.values.cachedOnly, true, "Unedited field should reconcile from server")

        // settings.cachedOnlyDefault must NEVER clobber reconciled or cached cachedOnly
        coordinator.applySettingsFallback(cachedOnlyDefault: false)
        XCTAssertEqual(coordinator.values.cachedOnly, true)

        // 3. Brand-new admin with no local cache and failed server GET falls back cleanly to settings.cachedOnlyDefault
        var fresh = SourcePickerPreferencesCoordinator(serverID: serverA, userID: 99, defaults: defaults)
        XCTAssertFalse(fresh.hasLocalCache)
        fresh.applySettingsFallback(cachedOnlyDefault: false)
        XCTAssertEqual(fresh.values.cachedOnly, false)

        // 4. Unknown resolution/sortOrder sanitize safely on decode
        let decoded = try JSONDecoder().decode(
            SourcePickerPreferencesResponse.self,
            from: Data(#"{"preferences":{"resolution":"8k","sortOrder":"future_sort","cachedOnly":false,"isDefault":true,"updatedAt":null}}"#.utf8)
        )
        XCTAssertEqual(decoded.preferences.resolution, "all")
        XCTAssertEqual(decoded.preferences.sortOrder, .addon)
        XCTAssertFalse(decoded.preferences.cachedOnly)
        XCTAssertTrue(decoded.preferences.isDefault)
    }

    func testFulfillAndDirectPayloadsAttachSubtitlesOnlyToDownloadRows() throws {
        let s1 = makeStream(id: "s1", playable: true, filename: "Show.S01E01.mkv")
        let downloadRow = BatchReviewRow(
            season: 1,
            episode: 1,
            episodeTitle: "Pilot",
            requestItemId: 101,
            confidence: .high,
            selectedStream: s1,
            alternatives: [s1],
            action: .download,
            note: "",
            reason: "",
            loadingStreams: false,
            error: nil
        )
        let externalRow = BatchReviewRow(
            season: 1,
            episode: 2,
            episodeTitle: "Second",
            requestItemId: 102,
            confidence: .none,
            selectedStream: nil,
            alternatives: [],
            action: .external,
            note: "Already in library",
            reason: "",
            loadingStreams: false,
            error: nil
        )

        let subInput = SubtitleSelectionInput(providerFileId: "55101", language: "en", releaseName: "FLUX")
        let fulfillPayload = try SourcePickerUtils.buildFulfillRequestPayload(
            rows: [downloadRow, externalRow],
            expectedVersion: 3,
            destinationDir: "/media/tv",
            useJellyfinNaming: true,
            smartNaming: true,
            collisionPolicy: .error,
            triggerJellyfinRefresh: true,
            subtitlesByRowKey: [
                downloadRow.id: [subInput],
                externalRow.id: [subInput],
            ]
        )

        let encoded = try JSONEncoder().encode(fulfillPayload)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let dispositions = try XCTUnwrap(json["dispositions"] as? [[String: Any]])
        XCTAssertEqual(dispositions.count, 2)
        let dlSubs = try XCTUnwrap(dispositions[0]["subtitles"] as? [[String: Any]])
        XCTAssertEqual(dlSubs.count, 1)
        XCTAssertEqual(dlSubs[0]["providerFileId"] as? String, "55101")
        // External disposition must never encode `subtitles` (strict Zod schema on backend)
        XCTAssertNil(dispositions[1]["subtitles"])

        let directItems = SourcePickerUtils.buildDirectDownloadPayloads(
            rows: [downloadRow, externalRow],
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            year: "2022",
            destinationDir: "/media/tv",
            useJellyfinNaming: true,
            smartNaming: true,
            collisionPolicy: .error,
            subtitlesByRowKey: [downloadRow.id: [subInput]]
        )
        XCTAssertEqual(directItems.count, 1)
        XCTAssertEqual(directItems[0].subtitles, [subInput])
    }

    func testDynamicProviderSelectionAndCustomEndpointsForRemoteBrowserAndUrlProbe() async throws {
        let client = BroWatchAPIClient(protocolClasses: [SourcePickerTestURLProtocol.self])
        nonisolated(unsafe) var requestedPaths: [String] = []

        SourcePickerTestURLProtocol.handler = { request in
            let url = request.url!
            requestedPaths.append("\(request.httpMethod ?? "") \(url.path)")
            switch (request.httpMethod, url.path) {
            case ("POST", "/api/providers/webdav/list"):
                let res = OpenListListResponse(
                    path: "/movies",
                    parentPath: "/",
                    total: 1,
                    entries: [
                        OpenListEntryDTO(
                            name: "Dune.2024.mkv",
                            path: "/movies/Dune.2024.mkv",
                            isDir: false,
                            sizeBytes: 4_000_000_000,
                            extension: ".mkv",
                            detectedRole: .video
                        )
                    ]
                )
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    try JSONEncoder().encode(res)
                )
            case ("POST", "/api/providers/custom_url/probe"):
                let res = ProbeURLsResponse(results: [
                    ProbeURLItemResultDTO(
                        id: "u1",
                        ok: true,
                        filename: "Clip.mp4",
                        extension: ".mp4",
                        sizeBytes: 1_234_567,
                        contentType: "video/mp4",
                        error: nil
                    )
                ])
                return (
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    try JSONEncoder().encode(res)
                )
            default:
                return (
                    HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"error":"Not found"}"#.utf8)
                )
            }
        }

        // Synthesized v0.4.0 fallback when AIOStreams has no URL and OpenList is disabled leaves only direct_url
        let fallbackSettings = DownloadDefaultsSettings(
            cachedOnlyDefault: true,
            jellyfinNamingEnabled: true,
            jellyfinEnabled: false,
            libraryRoots: [],
            hasAIOStreamsUrl: false,
            openlistEnabled: false,
            openlistUrl: nil,
            openlistDownloadMode: .proxy
        )
        let synthesized = FulfillmentProviderFallback.synthesize(from: fallbackSettings)
        let available = ExternalFulfillmentUtils.availableSourceProviders(from: synthesized)
        XCTAssertEqual(available.map(\.id), ["direct_url"])
        XCTAssertEqual(
            ExternalFulfillmentUtils.resolveSelectedProviderID(current: nil, available: available),
            "direct_url",
            "Must default to first available provider and never trigger stream search when AIOStreams is unconfigured"
        )
        XCTAssertNotEqual(available.first?.uiKind, ProviderUiKind.streamSearch)

        // Custom browse & probe endpoints route to provider-declared paths
        let listRes = try await client.listProviderDirectory(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            endpoint: "/api/providers/webdav/list",
            payload: OpenListListPayload(path: "/movies", refresh: false, page: 1, perPage: 200)
        )
        XCTAssertEqual(listRes.entries.first?.name, "Dune.2024.mkv")

        let probeRes = try await client.probeDirectUrls(
            baseURL: server.baseURL,
            token: "tok",
            serverID: server.id,
            endpoint: "/api/providers/custom_url/probe",
            payload: ProbeURLsPayload(items: [ProbeURLItemInput(id: "u1", url: "https://cdn.example.com/clip")])
        )
        XCTAssertEqual(probeRes.results.first?.filename, "Clip.mp4")
        XCTAssertEqual(requestedPaths, ["POST /api/providers/webdav/list", "POST /api/providers/custom_url/probe"])
    }

    // MARK: - Helpers

    private func makeStream(
        id: String,
        playable: Bool,
        unsupportedReason: UnsupportedReason? = nil,
        url: String? = "https://cdn.example.com/file.mkv",
        filename: String? = "Movie.2024.mkv",
        resolution: String? = "1080p",
        sizeBytes: Int64? = 1_500_000_000,
        cacheStatus: CacheStatus = .cached,
        releaseGroup: String? = "GRP",
        languages: [String] = []
    ) -> ParsedStreamDTO {
        ParsedStreamDTO(
            id: id,
            playable: playable,
            unsupportedReason: unsupportedReason,
            url: url,
            proxyHeaders: nil,
            rejectedHeaders: [],
            filename: filename,
            sizeBytes: sizeBytes,
            resolution: resolution,
            codec: "HEVC",
            hdr: [],
            audio: ["DDP"],
            audioChannels: ["5.1"],
            languages: languages,
            subtitles: [],
            releaseGroup: releaseGroup,
            bingeGroup: nil,
            cacheStatus: cacheStatus,
            addonName: "Torrentio",
            rawName: filename ?? id,
            rawDescription: "",
            sourceFingerprint: SourceFingerprint(
                releaseGroup: releaseGroup,
                resolution: resolution,
                codec: "HEVC",
                hdr: [],
                audio: ["DDP"],
                sizeBytes: sizeBytes,
                bingeGroup: nil,
                filename: filename,
                cacheStatus: cacheStatus
            )
        )
    }
}

private final class SourcePickerTestURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    static func reset() {
        handler = nil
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
