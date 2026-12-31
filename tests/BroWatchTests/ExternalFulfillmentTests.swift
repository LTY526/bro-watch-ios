import Foundation
import XCTest
@testable import BroWatch

final class ExternalFulfillmentTests: XCTestCase {
    // MARK: - Direct URL Line & Header Parsing

    func testParseDirectURLLinesSupportsPlainURLsPipeLabelsAndReportsInvalidLines() {
        let raw = """
        https://cdn.example.com/Show.S01E01.1080p.mp4
        Episode 02.mkv | https://dl.example.com/download/928374?token=abc
        https://dl.example.com/no-extension?sig=xyz
        ftp://unsupported.example.com/file.mp4
        not a url at all
        """

        let result = ExternalFulfillmentUtils.parseDirectURLLines(raw)
        XCTAssertEqual(result.entries.count, 3)
        XCTAssertEqual(result.errors.count, 2)

        XCTAssertEqual(result.entries[0].filename, "Show.S01E01.1080p.mp4")
        XCTAssertEqual(result.entries[0].extension, ".mp4")
        XCTAssertFalse(ExternalFulfillmentUtils.directURLNeedsVideoExtensionWarning(result.entries[0]))

        XCTAssertEqual(result.entries[1].explicitLabel, "Episode 02.mkv")
        XCTAssertEqual(result.entries[1].filename, "Episode 02.mkv")
        XCTAssertEqual(result.entries[1].extension, ".mkv")
        XCTAssertFalse(ExternalFulfillmentUtils.directURLNeedsVideoExtensionWarning(result.entries[1]))

        XCTAssertEqual(result.entries[2].filename, "no-extension")
        XCTAssertNil(result.entries[2].extension)
        XCTAssertTrue(ExternalFulfillmentUtils.directURLNeedsVideoExtensionWarning(result.entries[2]))

        var overridden = result.entries[2]
        overridden.extensionOverride = ".mp4"
        XCTAssertFalse(ExternalFulfillmentUtils.directURLNeedsVideoExtensionWarning(overridden))
        XCTAssertEqual(ExternalFulfillmentUtils.getEffectiveDirectURLExtension(overridden), ".mp4")
    }

    func testParseHeaderLinesValidatesHeaderNamesAndMergesFields() {
        let valid = ExternalFulfillmentUtils.parseHeaderLines(
            userAgent: "Mozilla/5.0",
            cookie: "sid=abc",
            referer: "https://pan.example.com/",
            customLines: "X-Custom-Token: 12345\nAuthorization: Bearer xyz"
        )
        XCTAssertTrue(valid.errors.isEmpty)
        XCTAssertEqual(valid.headers?["User-Agent"], "Mozilla/5.0")
        XCTAssertEqual(valid.headers?["Cookie"], "sid=abc")
        XCTAssertEqual(valid.headers?["Referer"], "https://pan.example.com/")
        XCTAssertEqual(valid.headers?["X-Custom-Token"], "12345")
        XCTAssertEqual(valid.headers?["Authorization"], "Bearer xyz")

        let invalid = ExternalFulfillmentUtils.parseHeaderLines(
            userAgent: "Line1\nLine2",
            customLines: "Bad Header Name: val\nNoColonLine\nEmptyVal:"
        )
        XCTAssertEqual(invalid.errors.count, 4)
    }

    func testProbeChunkingAndApplyingProbeResultsGuardsZeroSizeBytes() {
        let entries = (1...55).map { idx in
            DirectURLDraftEntry(
                id: "u-\(idx)",
                lineNumber: idx,
                url: "https://cdn.example.com/item/\(idx)",
                filename: "item-\(idx)"
            )
        }
        let chunks = ExternalFulfillmentUtils.chunkProbeURLItems(entries: entries, headers: ["Referer": "https://ref"])
        XCTAssertEqual(chunks.count, 2)
        XCTAssertEqual(chunks[0].count, 50)
        XCTAssertEqual(chunks[1].count, 5)
        XCTAssertEqual(chunks[0][0].headers?["Referer"], "https://ref")

        let updated = ExternalFulfillmentUtils.applyProbeResults(
            to: Array(entries.prefix(2)),
            results: [
                ProbeURLItemResultDTO(
                    id: "u-1",
                    ok: true,
                    filename: "Detected.S01E01.mp4",
                    extension: ".mp4",
                    sizeBytes: 0, // Must NOT leak zero into expectedBytes
                    contentType: "video/mp4",
                    error: nil
                ),
                ProbeURLItemResultDTO(
                    id: "u-2",
                    ok: false,
                    filename: nil,
                    extension: nil,
                    sizeBytes: nil,
                    contentType: nil,
                    error: "HTTP 403"
                ),
            ]
        )
        XCTAssertEqual(updated[0].filename, "Detected.S01E01.mp4")
        XCTAssertEqual(updated[0].extension, ".mp4")
        XCTAssertNil(updated[0].sizeBytes)
        XCTAssertEqual(updated[0].probeStatus, .ok)
        XCTAssertEqual(updated[1].probeStatus, .error)
        XCTAssertEqual(updated[1].probeError, "HTTP 403")
    }

    // MARK: - OpenList Candidates, Breadcrumbs & Episode Map Chunking

    func testOpenListCandidatesBreadcrumbsAndPositiveSizeGuard() {
        let crumbs = ExternalFulfillmentUtils.buildOpenListBreadcrumbs("/quark/JDrama/Season 01")
        XCTAssertEqual(crumbs.map(\.path), ["/", "/quark", "/quark/JDrama", "/quark/JDrama/Season 01"])
        XCTAssertEqual(crumbs.map(\.label), ["/", "quark", "JDrama", "Season 01"])

        let entries = [
            OpenListEntryDTO(name: "SubDir", path: "/quark/SubDir", isDir: true, sizeBytes: 0, detectedRole: .directory),
            OpenListEntryDTO(name: "EP01.mp4", path: "/quark/EP01.mp4", isDir: false, sizeBytes: 0, extension: ".mp4", detectedRole: .video),
            OpenListEntryDTO(name: "EP01.chs.ass", path: "/quark/EP01.chs.ass", isDir: false, sizeBytes: 94_210, extension: ".ass", detectedRole: .subtitle),
        ]

        let candidates = ExternalFulfillmentUtils.buildOpenListCandidates(entries: entries)
        XCTAssertEqual(candidates.count, 2)
        XCTAssertNil(candidates[0].sizeBytes, "Zero sizeBytes must be normalized to nil")
        XCTAssertEqual(candidates[0].sourceRef, .openlist(path: "/quark/EP01.mp4"))
        XCTAssertEqual(candidates[1].sizeBytes, 94_210)
    }

    func testBuildEpisodeMapRequestsChunksAt500AndClampsMovieRequestItemToZeroZero() {
        let movieContext = SourcePickerContext(
            mediaType: .movie,
            imdbId: "tt15239678",
            title: "Dune: Part Two",
            year: "2024",
            posterUrl: nil,
            episodes: [BatchEpisodeSelection(season: -1, episode: -1, episodeTitle: nil, requestItemId: 4201)],
            requestId: 42,
            expectedVersion: 2
        )
        let candidates = (1...505).map { idx in
            ExternalSourceCandidate(
                id: "c-\(idx)",
                sourceProvider: .openlist,
                filename: "file-\(idx).mp4",
                sizeBytes: 0,
                extension: ".mp4",
                sourceRef: .openlist(path: "/quark/file-\(idx).mp4")
            )
        }
        let payloads = ExternalFulfillmentUtils.buildEpisodeMapRequests(
            context: movieContext,
            candidates: candidates
        )
        XCTAssertEqual(payloads.count, 2)
        XCTAssertEqual(payloads[0].files.count, 500)
        XCTAssertEqual(payloads[1].files.count, 5)
        XCTAssertEqual(payloads[0].targetEpisodes?.count, 1)
        XCTAssertEqual(payloads[0].targetEpisodes?.first?.season, 0)
        XCTAssertEqual(payloads[0].targetEpisodes?.first?.episode, 0)
        XCTAssertEqual(payloads[0].targetEpisodes?.first?.requestItemId, 4201)
        XCTAssertNil(payloads[0].files[0].sizeBytes)
    }

    // MARK: - Partitioning: Paired vs Standalone Subtitles, Uncategorized Keep/Remove, V11 & V13

    func testPartitionRequestModeRoutesMatchedVideosPairedSubsStandaloneSubsAndUncategorizedExtras() throws {
        let context = SourcePickerContext(
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            year: "2022",
            posterUrl: "https://img.example.com/poster.jpg",
            episodes: [
                BatchEpisodeSelection(season: 1, episode: 1, episodeTitle: "Good News About Hell", requestItemId: 101),
                BatchEpisodeSelection(season: 1, episode: 2, episodeTitle: "Half Loop", requestItemId: 102),
            ],
            requestId: 77,
            expectedVersion: 4
        )

        let rows: [EditableExternalMapperRow] = [
            // Matched request item 101 (S01E01) from OpenList with zero sizeBytes (must omit expectedBytes)
            EditableExternalMapperRow(
                id: "v1",
                sourceProvider: .openlist,
                sourceRef: .openlist(path: "/quark/JDrama/EP01.mp4"),
                filename: "EP01.mp4",
                sizeBytes: 0,
                extension: ".mp4",
                role: .video,
                season: 1,
                episode: 1,
                action: .download
            ),
            // Paired subtitle for S01E01 -> attaches to FulfillDispositionPayload.externalSubtitles (V11)
            EditableExternalMapperRow(
                id: "s1",
                sourceProvider: .openlist,
                sourceRef: .openlist(path: "/quark/JDrama/EP01.chs.ass"),
                filename: "EP01.chs.ass",
                sizeBytes: 94_000,
                extension: ".ass",
                role: .subtitle,
                season: 1,
                episode: 1,
                subtitleLanguage: "zh-cn",
                action: .download
            ),
            // Standalone subtitle for S01E02 (no video kept for E02) -> routes to POST /api/external/subtitles (D15)
            EditableExternalMapperRow(
                id: "s2",
                sourceProvider: .directUrl,
                sourceUrl: "https://cdn.example.com/EP02.zh-tw.srt",
                sourceHeaders: ["Referer": "https://cdn.example.com"],
                filename: "EP02.zh-tw.srt",
                sizeBytes: 82_000,
                extension: ".srt",
                role: .subtitle,
                season: 1,
                episode: 2,
                subtitleLanguage: "zh-tw",
                action: .download
            ),
            // Uncategorized extra set to Download to directory -> routes to POST /api/downloads with fileRole: .uncategorized (D14)
            EditableExternalMapperRow(
                id: "u1",
                sourceProvider: .openlist,
                sourceRef: .openlist(path: "/quark/JDrama/README.txt"),
                filename: "README.txt",
                sizeBytes: 2_048,
                extension: ".txt",
                role: .uncategorized,
                action: .download
            ),
            // Removed extra -> omitted completely (D13)
            EditableExternalMapperRow(
                id: "u2",
                sourceProvider: .openlist,
                sourceRef: .openlist(path: "/quark/JDrama/ignore.nfo"),
                filename: "ignore.nfo",
                sizeBytes: 512,
                extension: ".nfo",
                role: .uncategorized,
                action: .remove
            ),
        ]

        let pairing = ExternalFulfillmentUtils.resolveSubtitlePairingStatus(rows: rows, mediaType: .series)
        XCTAssertEqual(pairing["s1"], .paired)
        XCTAssertEqual(pairing["s2"], .standalone)

        let plan = ExternalFulfillmentUtils.partitionExternalMapperSubmission(
            rows: rows,
            context: context,
            options: ExternalMapperSubmissionOptions(
                destinationDir: "/media/tv",
                useJellyfinNaming: true,
                smartNaming: true,
                collisionPolicy: .error
            )
        )

        XCTAssertTrue(plan.errors.isEmpty, "Unexpected errors: \(plan.errors)")
        XCTAssertEqual(plan.counts.keptVideos, 1)
        XCTAssertEqual(plan.counts.pairedSubtitles, 1)
        XCTAssertEqual(plan.counts.standaloneSubtitles, 1)
        XCTAssertEqual(plan.counts.keptUncategorized, 1)
        XCTAssertEqual(plan.counts.removed, 1)

        // Fulfill payload has 1 download disposition (101) + 1 pending disposition (102)
        let fulfill = try XCTUnwrap(plan.fulfillPayload)
        XCTAssertEqual(fulfill.expectedVersion, 4)
        XCTAssertEqual(fulfill.dispositions.count, 2)
        let dlDisposition = try XCTUnwrap(fulfill.dispositions.first(where: { $0.requestItemId == 101 }))
        XCTAssertEqual(dlDisposition.action, .download)
        XCTAssertNil(dlDisposition.stream?.url)
        XCTAssertEqual(dlDisposition.stream?.sourceRef, .openlist(path: "/quark/JDrama/EP01.mp4"))
        XCTAssertEqual(dlDisposition.stream?.sourceProvider, .openlist)
        XCTAssertNil(dlDisposition.stream?.expectedBytes)
        XCTAssertEqual(dlDisposition.externalSubtitles?.count, 1)
        XCTAssertEqual(dlDisposition.externalSubtitles?.first?.language, "zh-cn")

        let pendingDisposition = try XCTUnwrap(fulfill.dispositions.first(where: { $0.requestItemId == 102 }))
        XCTAssertEqual(pendingDisposition.action, .pending)

        // Direct downloads has only the kept uncategorized extra (fileRole: .uncategorized, season/episode nil)
        XCTAssertEqual(plan.directDownloads.count, 1)
        XCTAssertEqual(plan.directDownloads[0].fileRole, .uncategorized)
        XCTAssertNil(plan.directDownloads[0].season)
        XCTAssertNil(plan.directDownloads[0].episode)
        XCTAssertEqual(plan.directDownloads[0].sourceRef, .openlist(path: "/quark/JDrama/README.txt"))

        // Standalone subtitle request has S01E02 subtitle with episode title
        let standalone = try XCTUnwrap(plan.standaloneSubtitlesRequest)
        XCTAssertEqual(standalone.items.count, 1)
        XCTAssertEqual(standalone.items[0].season, 1)
        XCTAssertEqual(standalone.items[0].episode, 2)
        XCTAssertEqual(standalone.items[0].episodeTitle, "Half Loop")
        XCTAssertEqual(standalone.items[0].language, "zh-tw")
        XCTAssertEqual(standalone.items[0].sourceUrl, "https://cdn.example.com/EP02.zh-tw.srt")
    }

    func testV13SkipsFulfillCompletelyWhenZeroActionableRequestDispositionsExist() {
        let context = SourcePickerContext(
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            year: "2022",
            posterUrl: nil,
            episodes: [
                BatchEpisodeSelection(season: 1, episode: 1, episodeTitle: "Ep 1", requestItemId: 101),
            ],
            requestId: 77,
            expectedVersion: 4
        )

        // Only a standalone subtitle and an uncategorized extra — zero request-item video dispositions!
        let rows: [EditableExternalMapperRow] = [
            EditableExternalMapperRow(
                id: "s1",
                sourceProvider: .openlist,
                sourceRef: .openlist(path: "/quark/EP01.chs.ass"),
                filename: "EP01.chs.ass",
                extension: ".ass",
                role: .subtitle,
                season: 1,
                episode: 1,
                subtitleLanguage: "zh-cn",
                action: .download
            ),
            EditableExternalMapperRow(
                id: "u1",
                sourceProvider: .openlist,
                sourceRef: .openlist(path: "/quark/NOTES.txt"),
                filename: "NOTES.txt",
                extension: ".txt",
                role: .uncategorized,
                action: .download
            ),
        ]

        let plan = ExternalFulfillmentUtils.partitionExternalMapperSubmission(
            rows: rows,
            context: context,
            options: ExternalMapperSubmissionOptions(
                destinationDir: "/media/tv",
                useJellyfinNaming: true,
                smartNaming: true,
                collisionPolicy: .error
            )
        )

        XCTAssertTrue(plan.errors.isEmpty)
        XCTAssertNil(plan.fulfillPayload, "V13: Must skip POST /api/requests/:id/fulfill when zero actionable dispositions exist")
        XCTAssertEqual(plan.directDownloads.count, 1)
        XCTAssertNotNil(plan.standaloneSubtitlesRequest)
    }

    func testChunkingRespectsBackendBatchCapsOf100() {
        let downloads = (1...125).map { (idx: Int) in
            EnqueueDownloadPayload(
                requestId: nil,
                requestItemId: nil,
                mediaType: .series,
                imdbId: "tt11280740",
                title: "Show",
                year: "2024",
                season: 1,
                episode: idx,
                episodeTitle: nil,
                sourceUrl: "https://cdn.example.com/e\(idx).mp4",
                sourceHeaders: nil,
                sourceFingerprint: nil,
                destinationBaseDir: "/media/tv",
                originalFilename: "e\(idx).mp4",
                extension: ".mp4",
                useJellyfinNaming: true,
                smartNaming: true,
                collisionPolicy: .error,
                expectedBytes: 1_000,
                sourceProvider: .directUrl,
                fileRole: .video
            )
        }
        let dlChunks = ExternalFulfillmentUtils.chunkDirectDownloads(downloads)
        XCTAssertEqual(dlChunks.map(\.count), [100, 25])

        let subItems = (1...110).map { (idx: Int) in
            StandaloneExternalSubtitleItemPayload(
                season: 1,
                episode: idx,
                language: "zh-cn",
                extension: ".srt",
                sourceUrl: "https://cdn.example.com/e\(idx).srt"
            )
        }
        let subReq = InstallExternalSubtitlesPayload(
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Show",
            destinationBaseDir: "/media/tv",
            items: subItems
        )
        let subChunks = ExternalFulfillmentUtils.chunkStandaloneSubtitles(subReq)
        XCTAssertEqual(subChunks.map(\.items.count), [100, 10])
    }

    // MARK: - Direct URL Retry Payload & Provider Badges

    func testBuildDirectURLRetryPayloadValidationAndEncoding() throws {
        let invalid = ExternalFulfillmentUtils.buildDirectURLRetryPayload(
            DirectURLRetryDraft(url: "not-a-url", skipRedirectResolve: true)
        )
        XCTAssertNil(invalid.payload)
        XCTAssertFalse(invalid.errors.isEmpty)

        let valid = ExternalFulfillmentUtils.buildDirectURLRetryPayload(
            DirectURLRetryDraft(
                url: "https://fresh.example.com/video.mp4?token=new",
                userAgent: "CustomAgent/1.0",
                cookie: "session=xyz",
                referer: "https://origin.example.com",
                customHeaders: "X-Auth: secret",
                skipRedirectResolve: true
            )
        )
        XCTAssertTrue(valid.errors.isEmpty)
        let payload = try XCTUnwrap(valid.payload)
        XCTAssertEqual(payload.url, "https://fresh.example.com/video.mp4?token=new")
        XCTAssertEqual(payload.skipRedirectResolve, true)
        XCTAssertEqual(payload.headers?["User-Agent"], "CustomAgent/1.0")
        XCTAssertEqual(payload.headers?["Cookie"], "session=xyz")
        XCTAssertEqual(payload.headers?["Referer"], "https://origin.example.com")
        XCTAssertEqual(payload.headers?["X-Auth"], "secret")

        XCTAssertEqual(ExternalFulfillmentUtils.providerBadgeLabel(for: .openlist), "OpenList")
        XCTAssertEqual(ExternalFulfillmentUtils.providerBadgeLabel(for: .directUrl), "Direct URL")
        XCTAssertEqual(ExternalFulfillmentUtils.providerBadgeLabel(for: .aiostreams), "AIOStreams")
        XCTAssertEqual(ExternalFulfillmentUtils.providerBadgeLabel(for: .unknown("webdav_nas")), "Webdav Nas")
    }

    // MARK: - Dynamic Providers, Synthetic 4th Remote Browser & Metadata-Driven Badges/Retry (T05)

    func testAvailableSourceProvidersHidesDisabledAndUnconfiguredAndDefaultsToFirst() {
        let disabledAIO = FulfillmentProviderDTO(
            id: "aiostreams",
            displayName: "AIOStreams",
            shortLabel: "AIOStreams",
            description: "Streams",
            icon: "sparkles",
            accentToken: "cyan",
            showBadge: true,
            order: 10,
            enabled: false,
            configured: true,
            uiKind: .streamSearch,
            retryStrategy: .autoRefetchStream,
            supportsTest: true
        )
        let unconfiguredOpenList = FulfillmentProviderDTO(
            id: "openlist",
            displayName: "OpenList",
            shortLabel: "OpenList",
            description: "Cloud",
            icon: "cloud",
            accentToken: "teal",
            showBadge: true,
            order: 20,
            enabled: true,
            configured: false,
            uiKind: .remoteBrowser,
            retryStrategy: .autoResolveRef,
            supportsTest: true
        )
        let webdav = FulfillmentProviderDTO(
            id: "webdav",
            displayName: "WebDAV NAS",
            shortLabel: "WebDAV",
            description: "LAN WebDAV",
            icon: "folder",
            accentToken: "indigo",
            showBadge: true,
            order: 25,
            enabled: true,
            configured: true,
            uiKind: .remoteBrowser,
            retryStrategy: .autoResolveRef,
            supportsTest: true,
            endpoints: ProviderEndpointsDTO(browse: "/api/providers/webdav/list", probe: nil, test: "/api/providers/webdav/test")
        )
        let direct = FulfillmentProviderDTO(
            id: "direct_url",
            displayName: "Direct URLs",
            shortLabel: "Direct URL",
            description: "URLs",
            icon: "link",
            accentToken: "amber",
            showBadge: true,
            order: 30,
            enabled: true,
            configured: true,
            uiKind: .urlPaste,
            retryStrategy: .freshUrlRequired,
            supportsTest: false
        )

        let available = ExternalFulfillmentUtils.availableSourceProviders(
            from: [direct, unconfiguredOpenList, webdav, disabledAIO]
        )
        XCTAssertEqual(available.map(\.id), ["webdav", "direct_url"])

        // Defaults to first available ("webdav"), never hardcoding "aiostreams" (V14)
        let initialSelected = ExternalFulfillmentUtils.resolveSelectedProviderID(current: nil, available: available)
        XCTAssertEqual(initialSelected, "webdav")

        // Preserves current selection if still available
        XCTAssertEqual(
            ExternalFulfillmentUtils.resolveSelectedProviderID(current: "direct_url", available: available),
            "direct_url"
        )

        // Falls back to first available if previous selection disappeared
        XCTAssertEqual(
            ExternalFulfillmentUtils.resolveSelectedProviderID(current: "aiostreams", available: available),
            "webdav"
        )

        // 0-provider empty state returns nil
        XCTAssertNil(ExternalFulfillmentUtils.resolveSelectedProviderID(current: "webdav", available: []))
    }

    func testSyntheticFourthRemoteBrowserProviderWorksEndToEndThroughCandidatesMappingAndSubmission() throws {
        let webdavProvider = FulfillmentProviderDTO(
            id: "webdav",
            displayName: "WebDAV NAS",
            shortLabel: "WebDAV",
            description: "Browse NAS files over WebDAV",
            icon: "folder",
            accentToken: "indigo",
            showBadge: true,
            order: 25,
            enabled: true,
            configured: true,
            uiKind: .remoteBrowser,
            retryStrategy: .autoResolveRef,
            supportsTest: true,
            endpoints: ProviderEndpointsDTO(browse: "/api/providers/webdav/list", probe: nil, test: nil)
        )

        let available = ExternalFulfillmentUtils.availableSourceProviders(from: [webdavProvider])
        XCTAssertEqual(available.map(\.id), ["webdav"])
        XCTAssertEqual(available.first?.endpoints.browse, "/api/providers/webdav/list")

        let entries: [OpenListEntryDTO] = [
            OpenListEntryDTO(name: "Season 01", path: "/nas/Season 01", isDir: true, sizeBytes: 0, detectedRole: .directory),
            OpenListEntryDTO(name: "Show.S01E01.mkv", path: "/nas/Show.S01E01.mkv", isDir: false, sizeBytes: 2_400_000_000, extension: ".mkv", detectedRole: .video),
            OpenListEntryDTO(name: "Show.S01E01.en.srt", path: "/nas/Show.S01E01.en.srt", isDir: false, sizeBytes: 42_000, extension: ".srt", detectedRole: .subtitle),
            OpenListEntryDTO(name: "Show.S01E02.zh-cn.ass", path: "/nas/Show.S01E02.zh-cn.ass", isDir: false, sizeBytes: 51_000, extension: ".ass", detectedRole: .subtitle),
            OpenListEntryDTO(name: "Extras.nfo", path: "/nas/Extras.nfo", isDir: false, sizeBytes: 512, extension: ".nfo", detectedRole: .uncategorized),
        ]

        let candidates = ExternalFulfillmentUtils.buildRemoteBrowserCandidates(
            entries: entries,
            providerID: webdavProvider.id
        )
        XCTAssertEqual(candidates.count, 4)
        XCTAssertTrue(candidates.allSatisfy { $0.sourceProvider == .unknown("webdav") })
        XCTAssertEqual(candidates[0].sourceRef, DownloadSourceRef(kind: .unknown("webdav"), path: "/nas/Show.S01E01.mkv"))
        XCTAssertNil(candidates[0].sourceUrl)

        let context = SourcePickerContext(
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            year: "2022",
            posterUrl: nil,
            episodes: [
                BatchEpisodeSelection(season: 1, episode: 1, episodeTitle: "Pilot", requestItemId: 501),
                BatchEpisodeSelection(season: 1, episode: 2, episodeTitle: "Half Loop", requestItemId: 502),
            ],
            requestId: 88,
            expectedVersion: 3
        )

        let mapRequests = ExternalFulfillmentUtils.buildEpisodeMapRequests(context: context, candidates: candidates)
        XCTAssertEqual(mapRequests.count, 1)
        XCTAssertEqual(mapRequests[0].files.count, 4)

        let mappedResponse = MapEpisodesResponse(
            mediaType: .series,
            imdbId: "tt11280740",
            seasonHint: 1,
            episodeOffset: 0,
            items: [
                MappedEpisodeItemDTO(
                    id: candidates[0].id,
                    filename: "Show.S01E01.mkv",
                    sizeBytes: 2_400_000_000,
                    extension: ".mkv",
                    role: .video,
                    season: 1,
                    episode: 1,
                    rawParsedEpisode: 1,
                    subtitleLanguage: nil,
                    requestItemId: 501,
                    confidence: .high,
                    inLibrary: false,
                    alreadyDownloaded: false,
                    skipReason: nil,
                    action: .download
                ),
                MappedEpisodeItemDTO(
                    id: candidates[1].id,
                    filename: "Show.S01E01.en.srt",
                    sizeBytes: 42_000,
                    extension: ".srt",
                    role: .subtitle,
                    season: 1,
                    episode: 1,
                    rawParsedEpisode: 1,
                    subtitleLanguage: "en",
                    requestItemId: nil,
                    confidence: .high,
                    inLibrary: false,
                    alreadyDownloaded: false,
                    skipReason: nil,
                    action: .download
                ),
                MappedEpisodeItemDTO(
                    id: candidates[2].id,
                    filename: "Show.S01E02.zh-cn.ass",
                    sizeBytes: 51_000,
                    extension: ".ass",
                    role: .subtitle,
                    season: 1,
                    episode: 2,
                    rawParsedEpisode: 2,
                    subtitleLanguage: "zh-cn",
                    requestItemId: nil,
                    confidence: .high,
                    inLibrary: false,
                    alreadyDownloaded: false,
                    skipReason: nil,
                    action: .download
                ),
                MappedEpisodeItemDTO(
                    id: candidates[3].id,
                    filename: "Extras.nfo",
                    sizeBytes: 512,
                    extension: ".nfo",
                    role: .uncategorized,
                    season: nil,
                    episode: nil,
                    rawParsedEpisode: nil,
                    subtitleLanguage: nil,
                    requestItemId: nil,
                    confidence: .none,
                    inLibrary: false,
                    alreadyDownloaded: false,
                    skipReason: nil,
                    action: .download
                ),
            ]
        )

        let editableRows = ExternalFulfillmentUtils.mergeMappedEpisodeRows(
            candidates: candidates,
            responses: [mappedResponse]
        )
        let plan = ExternalFulfillmentUtils.partitionExternalMapperSubmission(
            rows: editableRows,
            context: context,
            options: ExternalMapperSubmissionOptions(
                destinationDir: "/media/tv",
                useJellyfinNaming: true,
                smartNaming: true,
                collisionPolicy: .error
            )
        )

        XCTAssertTrue(plan.errors.isEmpty, "Unexpected errors: \(plan.errors)")
        let fulfill = try XCTUnwrap(plan.fulfillPayload)
        let dlDisposition = try XCTUnwrap(fulfill.dispositions.first(where: { $0.requestItemId == 501 }))
        XCTAssertEqual(dlDisposition.stream?.sourceProvider, .unknown("webdav"))
        XCTAssertEqual(dlDisposition.stream?.sourceRef, DownloadSourceRef(kind: .unknown("webdav"), path: "/nas/Show.S01E01.mkv"))
        XCTAssertNil(dlDisposition.stream?.url)
        XCTAssertEqual(
            dlDisposition.externalSubtitles?.first?.sourceRef,
            DownloadSourceRef(kind: .unknown("webdav"), path: "/nas/Show.S01E01.en.srt")
        )

        XCTAssertEqual(plan.directDownloads.count, 1)
        XCTAssertEqual(plan.directDownloads[0].sourceProvider, .unknown("webdav"))
        XCTAssertEqual(
            plan.directDownloads[0].sourceRef,
            DownloadSourceRef(kind: .unknown("webdav"), path: "/nas/Extras.nfo")
        )
        XCTAssertNil(plan.directDownloads[0].sourceUrl)

        let standalone = try XCTUnwrap(plan.standaloneSubtitlesRequest)
        XCTAssertEqual(standalone.items.count, 1)
        XCTAssertEqual(
            standalone.items[0].sourceRef,
            DownloadSourceRef(kind: .unknown("webdav"), path: "/nas/Show.S01E02.zh-cn.ass")
        )
        XCTAssertNil(standalone.items[0].sourceUrl)
    }

    func testMetadataDrivenBadgesRetryStrategyAndDownloadsFilterOptions() {
        let customFreshUrlProvider = FulfillmentProviderDTO(
            id: "signed_cdn",
            displayName: "Signed CDN",
            shortLabel: "Signed CDN",
            description: "Expiring links",
            icon: "link",
            accentToken: "amber",
            showBadge: true,
            order: 40,
            enabled: true,
            configured: true,
            uiKind: .urlPaste,
            retryStrategy: .freshUrlRequired,
            supportsTest: false
        )
        let hiddenBadgeProvider = FulfillmentProviderDTO(
            id: "aiostreams",
            displayName: "AIOStreams",
            shortLabel: "AIOStreams",
            description: "Streams",
            icon: "sparkles",
            accentToken: "cyan",
            showBadge: false,
            order: 10,
            enabled: true,
            configured: true,
            uiKind: .streamSearch,
            retryStrategy: .autoRefetchStream,
            supportsTest: true
        )
        let webdavProvider = FulfillmentProviderDTO(
            id: "webdav",
            displayName: "WebDAV NAS",
            shortLabel: "WebDAV",
            description: "LAN WebDAV",
            icon: "folder",
            accentToken: "indigo",
            showBadge: true,
            order: 25,
            enabled: true,
            configured: true,
            uiKind: .remoteBrowser,
            retryStrategy: .autoResolveRef,
            supportsTest: true
        )

        let providerMap = Dictionary(
            uniqueKeysWithValues: [hiddenBadgeProvider, webdavProvider, customFreshUrlProvider].map { ($0.id, $0) }
        )

        // Respects showBadge == false
        XCTAssertNil(ExternalFulfillmentUtils.providerBadgeInfo(for: .aiostreams, providerMap: providerMap))
        // Uses metadata label/icon/accent for custom provider
        let webdavBadge = ExternalFulfillmentUtils.providerBadgeInfo(for: .unknown("webdav"), providerMap: providerMap)
        XCTAssertEqual(webdavBadge?.label, "WebDAV")
        XCTAssertEqual(webdavBadge?.sfSymbolName, "folder.fill")
        XCTAssertEqual(webdavBadge?.accentToken, "indigo")
        // Unknown provider not in map falls back gracefully
        let unknownBadge = ExternalFulfillmentUtils.providerBadgeInfo(for: .unknown("s3_archive"), providerMap: providerMap)
        XCTAssertEqual(unknownBadge?.label, "S3 Archive")
        XCTAssertEqual(unknownBadge?.sfSymbolName, "globe")

        let signedDownload = DownloadDTO(
            id: 1,
            requestId: nil,
            requestItemId: nil,
            mediaType: .movie,
            imdbId: "tt15239678",
            title: "Dune",
            seasonKey: -1,
            episodeKey: -1,
            status: .failed,
            aria2Gid: nil,
            sourceUrlRedacted: nil,
            sourceFingerprint: nil,
            destinationRoot: "/media/movies",
            destinationPath: "/media/movies/Dune.mp4",
            stagingDir: "/media/movies/.incomplete",
            collisionPolicy: .error,
            jellyfinNaming: true,
            expectedBytes: nil,
            downloadedBytes: 0,
            totalBytes: 0,
            speedBytes: 0,
            etaSeconds: nil,
            errorMessage: "Expired",
            createdBy: 1,
            createdAt: 1,
            updatedAt: 1,
            completedAt: nil,
            sourceProvider: .unknown("signed_cdn")
        )
        let webdavDownload = DownloadDTO(
            id: 2,
            requestId: nil,
            requestItemId: nil,
            mediaType: .movie,
            imdbId: "tt0133093",
            title: "The Matrix",
            seasonKey: -1,
            episodeKey: -1,
            status: .downloading,
            aria2Gid: "gid-2",
            sourceUrlRedacted: nil,
            sourceFingerprint: nil,
            destinationRoot: "/media/movies",
            destinationPath: "/media/movies/Matrix.mkv",
            stagingDir: "/media/movies/.incomplete",
            collisionPolicy: .error,
            jellyfinNaming: true,
            expectedBytes: nil,
            downloadedBytes: 0,
            totalBytes: 0,
            speedBytes: 0,
            etaSeconds: nil,
            errorMessage: nil,
            createdBy: 1,
            createdAt: 2,
            updatedAt: 2,
            completedAt: nil,
            sourceProvider: .unknown("webdav")
        )
        let legacyUnknownActive = DownloadDTO(
            id: 3,
            requestId: nil,
            requestItemId: nil,
            mediaType: .movie,
            imdbId: "tt2543164",
            title: "Arrival",
            seasonKey: -1,
            episodeKey: -1,
            status: .downloading,
            aria2Gid: "gid-3",
            sourceUrlRedacted: nil,
            sourceFingerprint: nil,
            destinationRoot: "/media/movies",
            destinationPath: "/media/movies/Arrival.mkv",
            stagingDir: "/media/movies/.incomplete",
            collisionPolicy: .error,
            jellyfinNaming: true,
            expectedBytes: nil,
            downloadedBytes: 0,
            totalBytes: 0,
            speedBytes: 0,
            etaSeconds: nil,
            errorMessage: nil,
            createdBy: 1,
            createdAt: 3,
            updatedAt: 3,
            completedAt: nil,
            sourceProvider: .unknown("ftp_mirror")
        )

        // Retry strategy & button label driven by provider metadata
        XCTAssertTrue(ExternalFulfillmentUtils.requiresFreshURLRetry(signedDownload, providerMap: providerMap))
        XCTAssertEqual(ExternalFulfillmentUtils.retryButtonLabel(for: signedDownload, providerMap: providerMap), "Retry URL")
        XCTAssertEqual(
            ExternalFulfillmentUtils.retryFeedbackMessage(for: signedDownload, providerMap: providerMap),
            "Re-queued Dune with fresh URL."
        )

        XCTAssertFalse(ExternalFulfillmentUtils.requiresFreshURLRetry(webdavDownload, providerMap: providerMap))
        XCTAssertEqual(ExternalFulfillmentUtils.retryButtonLabel(for: webdavDownload, providerMap: providerMap), "Retry")
        XCTAssertEqual(
            ExternalFulfillmentUtils.retryFeedbackMessage(for: webdavDownload, providerMap: providerMap),
            "Re-queued The Matrix via WebDAV."
        )

        // Filter options preserve provider order and append unknown active providers
        let options = ExternalFulfillmentUtils.buildDownloadsProviderFilterOptions(
            providers: [customFreshUrlProvider, webdavProvider, hiddenBadgeProvider],
            activeDownloads: [webdavDownload, legacyUnknownActive]
        )
        XCTAssertEqual(options.map(\.id), ["aiostreams", "webdav", "signed_cdn", "ftp_mirror"])
        XCTAssertEqual(options.map(\.activeCount), [0, 1, 0, 1])
        XCTAssertEqual(options.last?.label, "Ftp Mirror")
    }
}
