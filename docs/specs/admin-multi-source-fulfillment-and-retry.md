# Spec: Admin Multi-Source Fulfillment, Episode Mapper, and Direct URL Retry (iOS)

- **Issue:** https://github.com/LTY526/bro-watch-ios/issues/31
- **Depends on:**
  - `docs/specs/admin-openlist-settings-and-models.md` (T04 / PR #30)
  - `bro-watch` `docs/specs/t24-backend-openlist-direct-urls-and-episode-mapper.md` (T01)
  - `bro-watch` `docs/specs/t26-web-multi-source-fulfillment-and-retry.md` (T03)

## Goal

Deliver modular, iPhone-ergonomic multi-source fulfillment (`AIOStreams` | `OpenList` | `Direct URLs`) inside `SourcePickerSheet` for both Title direct downloads and Admin Request fulfillment, a shared Episode Mapper supporting `Video`, paired/standalone `Subtitle`, and `Uncategorized` extras, and Downloads provider/extra badges plus a **Retry with Fresh URL** sheet for `direct_url` downloads.

## Implemented Components

### 1. API Client, Models, and Mock Transport
- `src/App/Core/Models/FilesystemModels.swift`:
  - Added defensive `openlistUrl: String?` (`decodeIfPresent`, default `nil`) to `DownloadDefaultsSettings` so `OpenListBrowserView` checks both `openlistEnabled` and non-empty `openlistUrl`.
- `src/App/Core/Networking/BroWatchAPIClient+Downloads.swift`:
  - Added `listOpenListDirectory` (`POST /api/openlist/list`), `mapExternalEpisodes` (`POST /api/external/map-episodes`), `probeDirectUrls` (`POST /api/external/probe-urls`), and `installExternalSubtitles` (`POST /api/external/subtitles`).
- `src/App/Core/Networking/DebugMockTransport.swift`:
  - Added mock handlers for `/api/openlist/list` (paginated `/baidu` and `/quark` drives), `/api/external/map-episodes`, `/api/external/probe-urls`, `/api/external/subtitles`, `fileRole: "uncategorized"` path preview in `/api/files/preview-path`, and `FRESH_URL_REQUIRED` validation on `/api/downloads/:id/retry` for `.directUrl` downloads.
  - Seeded mock history records `#604` (failed `.directUrl`) and `#605` (completed `.openlist` + `.uncategorized`) without altering existing `#601`–`#603` fixtures.

### 2. Pure External Fulfillment Utilities (`src/App/Pages/Title/ExternalFulfillmentUtils.swift`)
- `parseDirectURLLines`: parses `https://...` and `filename | https://...` lines, extracts dot extensions, and flags extensionless links (`directURLNeedsVideoExtensionWarning`).
- `parseHeaderLines`: validates RFC 7230 header names and merges `User-Agent`, `Cookie`, `Referer`, and custom `Header-Name: value` lines.
- Positive `expectedBytes` guard (`toPositiveExpectedBytes`): omits `expectedBytes` whenever `<= 0` or `nil` to satisfy backend `z.number().int().positive()`.
- Backend batch caps: chunks `POST /api/external/probe-urls` (`<= 50`), `POST /api/downloads` (`<= 100`), `POST /api/external/subtitles` (`<= 100`), and `POST /api/external/map-episodes` (`<= 500`, clamping movie `targetEpisodes` coordinates to `0/0`).
- `partitionExternalMapperSubmission`:
  - Routes matched request-item videos to `POST /api/requests/:id/fulfill` with paired `externalSubtitles` on `FulfillDispositionPayload` (`V11`).
  - Enforces the `V13` zero-actionable-disposition guard: omits `fulfillPayload` when zero actionable request-item dispositions exist and restricts `.pending` dispositions strictly to remaining eligible request items.
  - Routes direct videos and kept uncategorized extras (`fileRole: .uncategorized`, `season: nil`, `episode: nil`, never attaching subtitles per `D14`) to `POST /api/downloads`.
  - Routes unpaired subtitles to `POST /api/external/subtitles` (`D15`).
  - Drops removed rows completely while keeping OpenList strictly read-only (`D13`).
- `buildDirectURLRetryPayload`: validates replacement HTTP(S) URLs and headers into `RetryDownloadPayload`.

### 3. Modular External Fulfillment Views (`src/App/Pages/Title/`)
- `OpenListBrowserView.swift`: unconfigured callout when disabled/missing URL, breadcrumb navigation, refresh button, folder drill-down, role badges (`VIDEO`, `SUBTITLE`, `EXTRA`), quick-select helpers, cross-folder multi-select, and paginated load-more with clean `browseSeq`/`loadMoreSeq` + `isLoadingMore = false` reset.
- `DirectURLInputView.swift`: multiline URL paste editor, collapsible optional headers (`User-Agent`, `Cookie`, `Referer`, custom lines), `skipRedirectResolve` toggle (default ON), explicit-only **Probe URLs** (`D10`), and missing-extension warning with per-row container selector.
- `ExternalEpisodeMapperView.swift`: calls `POST /api/external/map-episodes`, renders per-row role selector (`Video`, `Subtitle`, `Uncategorized`), `Season Hint` and `Episode Offset` steppers with **Re-map**, per-row episode picker/steppers, subtitle language selector + `PAIRED WITH VIDEO` / `STANDALONE INSTALL` badges, `Download` vs `Remove` toggle for uncategorized rows, Jellyfin/existing-download badges, movie single-file mode, and `FolderBrowserSheet` + `preview-path` passing `fileRole` (`V10`).
- `SourcePickerSheet.swift`, `FolderBrowserSheet.swift`, `TitleDetailView.swift`, `RequestDetailView.swift`, `RequestsStore.swift`:
  - Added segmented `AIOStreams` | `OpenList` | `Direct URLs` switcher preserving all existing AIOStreams flows, preferences, accessibility identifiers, and zero-source fallback.
  - Preserved `DownloadsStore.isSubmittingEnqueue` zero-auto-retry direct-enqueue lock, `FulfillDownloadIdempotencyTracker`, `expectedVersion`, and 409 `FulfillConflictKind` handling (including reactive `DESTINATION_EXISTS` collision retry across remaining external plan steps).
  - Added `SourcePickerCompletionResult.externalFulfillment(ExternalFulfillmentSummary)` for clean feedback/warning reporting across direct, fulfilled, and subtitle-only submissions.

### 4. Downloads Provider Badges & Direct URL Retry
- `src/App/Pages/Downloads/DownloadsStore.swift`: extended `retryDownload(id:payload:)` with default empty `RetryDownloadPayload()` and provider-specific feedback copy.
- `src/App/Pages/Downloads/DownloadsView.swift`: added `OPENLIST`, `DIRECT URL`, and `EXTRA` pills; preserved one-click retry for AIOStreams and OpenList; added **Retry with Fresh URL** sheet (`DirectURLRetrySheet`) for failed/cancelled `.directUrl` downloads.

## Verification

- `xcodegen generate && ./scripts/check.sh` across `BroWatchTests` (including `ExternalFulfillmentTests` and expanded `DownloadsTests`) and `BroWatchUITests` (including `testAdminMultiSourceOpenListDirectURLsAndDirectURLRetryFlow`).
