# admin-source-picker-folder-browser-and-downloads

- **ADR:** `docs/decisions/0007-admin-source-picker-folder-browser-and-downloads.md`
- **Source masterplan pack:** `/Users/user/Documents/bro-watch-ios-plan` — Task `T07` (`tasks/T07-admin-source-picker-folder-browser-and-downloads.md`), Decisions `D01`, `D05`, `D06`, `D10`, Requirements `R07`, `R11`
- **Depends on:** `bro-watch` (`origin/main` @ `028459a55cc791a44790be404863f77ad6142cf1`), `bro-watch-ios` `T05` & `T06` (`origin/main` @ `6b7aa64`)

## Goal
Complete the native Admin media acquisition workflow in `bro-watch-ios`: parsed AIOStreams source picking with multi-episode batch season matching, remote server folder browsing/creation with live Jellyfin & smart-naming path previews, direct single/batch downloads from `TitleDetailView`, atomic download fulfillment from `RequestDetailView`, and a live SSE-driven **Downloads** tab with a global active count badge.

## Acceptance criteria

- [ ] **Streams, Filesystem, Path Preview, and Downloads `Codable` DTOs (`R11`):**
  - `src/App/Core/Models/StreamModels.swift` defines `Codable` DTOs matching `/Users/user/Documents/bro-watch/server/src/routes/aiostreams.ts` and `web/src/app/core/models.ts`: `CacheStatus`, `UnsupportedReason`, `BatchConfidence`, `SourceFingerprint`, `ParsedStreamDTO`, `StreamsResponse`, `BatchMatchRequestPayload`, `BatchMatchEpisodeResult`, `BatchMatchResponse`, `FulfillAction`, `FulfillStreamPayload`, `FulfillDestinationPayload`, `FulfillDispositionPayload`, `FulfillRequestPayload`, and `FulfillRequestResponse`. Unknown future enum values decode safely without throwing.
  - `src/App/Core/Models/FilesystemModels.swift` defines `CollisionPolicy`, `MediaRootInfo`, `MediaRootsResponse`, `MediaDirEntry`, `BrowseMediaResult`, `CreateMediaDirPayload`, `CreatedMediaDirResult`, `DetectedSeriesNamingSummary`, `PreviewPathPayload`, `PreviewPathResponse`, `LastDestinationInfo`, `LastDestinationResponse`, and T07-scoped read-only `DownloadDefaultsSettings` / `DownloadLibraryRootPreset` / `DownloadDefaultsSettingsResponse` (for optional default loading from `GET /api/settings`).
  - `src/App/Core/Models/DownloadModels.swift` defines `DownloadStatus` (with `.unknown(String)` fallback), `DownloadDTO`, `DownloadsListResponse`, `DownloadResponse`, `BatchDownloadResponse`, `EnqueueDownloadPayload`, `BatchEnqueueDownloadPayload`, `RetryDownloadPayload`, `DownloadProgressSSEPayload`, and `DownloadsSegment`.
  - Pure utilities match `bro-watch/web/src/app/features/title/source-picker.utils.ts` and `downloads-store.service.ts`:
    - `SourcePickerUtils`: resolution normalization (`4k`/`uhd`/`2160p` -> `2160p`, `fhd`/`1080p` -> `1080p`, `hd`/`720p` -> `720p`, `sd`/`480p` -> `480p`), stream filtering (`cachedOnly`, `playableOnly`, `resolution`, `query` across filename/releaseGroup/rawName/rawDescription/addonName/resolution/codec/hdr/audio/audioChannels/languages/subtitles) and sorting (`addon`, `size_desc`, `size_asc` keeping playable entries ahead of unsupported entries), uncached confirmation check, file extension extraction, season grouping (Season 00 Specials last), batch review row assembly (`createBatchReviewRows`), alternative selection (`applyAlternativeSelection`), direct download payload builder (`buildDirectDownloadPayloads`), and fulfillment disposition payload builder (`buildFulfillRequestPayload`).
    - `DownloadUtils`: active vs terminal status sets, progress percentage calculation (`100` when `completed`, fallback from `totalBytes` to `expectedBytes`, clamped `0...100`), speed/ETA/status telemetry formatting via `WatchFormatting`, ID-deduped history pagination merge, and SSE `download.progress` patching.
- [ ] **Dedicated Downloads, Streams, Filesystem, and Fulfill API extension (`R11`):**
  - `src/App/Core/Networking/BroWatchAPIClient+Downloads.swift` implements authenticated methods without modifying `BroWatchAPIClient.swift`:
    - `GET /api/streams/:type/:id` (percent-encoding `:type` and `:id`)
    - `POST /api/streams/batch-match`
    - `GET /api/files/roots`
    - `GET /api/files/browse` (optional `path` query parameter)
    - `POST /api/files/mkdir` (`parentPath`, `name`)
    - `POST /api/files/preview-path`
    - `GET /api/downloads/last-destination` (`mediaType`, `imdbId` query parameters)
    - `GET /api/downloads` (optional CSV `status`, `page`, `pageSize`)
    - `POST /api/downloads` supporting **both** single `EnqueueDownloadPayload -> DownloadResponse ({ download })` and batch `BatchEnqueueDownloadPayload ({ items }) -> BatchDownloadResponse ({ downloads })`, explicitly sending **no** `Idempotency-Key`
    - `POST /api/downloads/:id/pause`, `POST /api/downloads/:id/resume`, `POST /api/downloads/:id/cancel`, `POST /api/downloads/:id/retry` (accepting optional `RetryDownloadPayload`, defaulting to `{}`)
    - `DELETE /api/downloads/:id` (`OkResponse`)
    - `POST /api/requests/:id/fulfill` (attaching `Idempotency-Key` header and decoding `FulfillRequestResponse { request, queuedDownloads }`)
    - `GET /api/settings` (decoding `DownloadDefaultsSettingsResponse` for Source Picker defaults)
- [ ] **`FolderBrowserSheet` remote directory browser, naming controls, and live path preview (`R11`, `D05`):**
  - Loads configured library root presets and `/api/files/roots`, allows switching between mounted media roots, drills into subdirectories via `/api/files/browse` (hiding `.incomplete` staging directories), supports parent/breadcrumb navigation, and creates new subfolders inline via `POST /api/files/mkdir` (browsing into the created folder on success).
  - Pre-fills the remembered destination and naming preferences from `GET /api/downloads/last-destination` when available (falling back to matching library root preset or first writable media root).
  - Exposes toggles for **Jellyfin Naming** and (for series) **Smart Naming**, plus a **Collision Policy** selector (`error` / No-Clobber, `suffix` / Keep Both, `overwrite` / Overwrite).
  - Calls `POST /api/files/preview-path` whenever directory, naming toggles, or collision policy change (using a monotonic request sequence so stale previews never overwrite newer state) and renders the resolved full path, any `detectedNaming` summary (`sampleCount` + `sampleFilename` / `summary`), and a collision warning banner when `collision == true && collisionPolicy == .error`.
- [ ] **`SourcePickerSheet` stream filtering, badges, and Batch Season Matcher (`R11`, `D05`):**
  - Fetches parsed streams via `GET /api/streams/:type/:id` and renders parsed metadata badges per stream: resolution, codec, HDR tags, audio/channels, languages/subtitles, formatted file size, cached/uncached/unknown or unsupported/error status, release group, addon name, and expandable raw details (`rawName` / `rawDescription`).
  - Provides working filter & sort controls: `Cached only` toggle (initialized from server `cachedOnlyDefault` or `true`), `Playable only` toggle, resolution filter chips (`All`, `2160p`, `1080p`, `720p`, `480p`), search text filter, sort picker (`Addon Order`, `Largest`, `Smallest`), and manual Refresh.
  - Requires explicit confirmation before submitting an `uncached` stream (`requiresUncachedConfirmation`).
  - Displays the selected destination summary with live `POST /api/files/preview-path` preview and opens `FolderBrowserSheet` to adjust folder, naming toggles, or collision policy.
  - For multi-episode series selections, provides **Batch Season Matcher**:
    - Supports season tabs (when episodes span multiple seasons) and anchor episode selection.
    - Runs `POST /api/streams/batch-match` for the current season's target episodes using the selected anchor stream's `sourceFingerprint` and `bingeGroup`.
    - Displays the per-episode review list with `high` / `medium` / `none` confidence badges, lets the admin swap each episode's stream from returned `alternatives` (or manually fetch streams for an unmatched episode via `GET /api/streams/series/:id`), and in Request Fulfillment mode lets the admin override each episode's disposition (`download`, `external` + optional note, `decline` + required reason, or `pending`) and toggle `triggerJellyfinRefresh`.
- [ ] **Entry-point wiring: `TitleDetailView` direct download & `RequestDetailView` fulfill with download (`R11`):**
  - `TitleDetailView` wires Admin **Find Sources & Download**:
    - For movies, opens `SourcePickerSheet` directly in direct-download mode.
    - For series, lets the admin pick one or more episodes (from a season/episode selection sheet or quick per-episode download action) and opens `SourcePickerSheet` in direct-download mode.
    - Submits single-item downloads via `POST /api/downloads` (`-> { download }`) and multi-item downloads via `POST /api/downloads` (`{ items } -> { downloads }`).
    - Locks/disables the submit action while `isSubmitting == true` and **never** auto-retries `POST /api/downloads` on network/timeout failure. On HTTP `409` `DESTINATION_EXISTS`, prompts the admin to explicitly choose `Keep Both (Suffix)`, `Overwrite Existing`, or `Pick Another Folder`.
  - `RequestDetailView` wires Admin **Fulfill with Download**:
    - Opens `SourcePickerSheet` populated with the request's eligible (`pending` / `failed`) items, `requestId`, and `expectedVersion = request.version`.
    - Submits via `POST /api/requests/:id/fulfill` with `Idempotency-Key` (reused across retries of an identical payload after transport/timeout/5xx failure; regenerated when payload edits or after `IDEMPOTENCY_CONFLICT`), `expectedVersion`, and `triggerJellyfinRefresh`.
    - Handles HTTP `409` distinctly: `IDEMPOTENCY_CONFLICT` resets the key and alerts the admin; `DESTINATION_EXISTS` offers explicit collision resolution; `VERSION_CONFLICT` / `CONFLICTING_TRANSITION` reloads `GET /api/requests/:id` via `RequestsStore` and displays a clear conflict banner.
  - `RequestDetailView` also provides clean navigation to `TitleDetailView` (for `movie` / `series` requests) within `RequestsView`'s `NavigationStack`.
- [ ] **`DownloadsStore`, SSE integration, and `DownloadsView` Admin tab (`R07`, `R11`, `D05`, `D10`):**
  - `DownloadsStore` (`@MainActor @Observable`) registers its SSE slice handler and reconnect refresher on `LiveSessionStore` when attached (and unregisters both on detach), initialized for admins at `AppShell` lifecycle so `LiveSessionStore.activeDownloadCount` updates immediately on launch and drives the Admin `Downloads` tab `.badge(liveStore.activeDownloadCount)`.
  - Patches live `download.progress` SSE events in place (`downloadedBytes`, `totalBytes`, `speedBytes`, `etaSeconds`, promoting `queued` -> `downloading`) and refreshes active transfers (and history when terminal) on `download.queued`, `download.completed`, `download.failed`, `download.cancelled`, and SSE reconnects.
  - `DownloadsView` renders Ocean Teal styling with:
    - Live SSE connection status pill and manual Refresh / pull-to-refresh.
    - Segmented `Active` (`queued`, `downloading`, `paused`, `validating`, `moving`) / `History` (`completed`, `failed`, `cancelled`) picker with live counts.
    - Active download cards showing title, episode tag (`S01E01` for series), destination path, status pill, live progress bar, percent, formatted `downloadedBytes / totalBytes`, live speed (`MB/s` / `KB/s`), ETA, and per-item **Pause**, **Resume**, and **Cancel** buttons (disabled while that item's action is in flight).
    - History download cards showing status pill, failure `errorMessage` banner when present, ID-deduped pagination (infinite scroll + Load More button), **Retry** (`POST /api/downloads/:id/retry` with server-side fresh-URL re-resolve), and **Delete** (`DELETE /api/downloads/:id` with clear history-only messaging).
- [ ] **Automated tests and Simulator verification (`R07`, `R11`):**
  - Unit tests in `tests/BroWatchTests/SourcePickerTests.swift` and `tests/BroWatchTests/DownloadsTests.swift` cover:
    - Stream DTO decoding (including unknown enum values), `SourcePickerUtils` filtering (`cachedOnly`, `playableOnly`, resolution normalization, text search) and sorting (`addon`, `size_desc`, `size_asc`), uncached confirmation gating, and season grouping (Specials last).
    - Batch-match row creation (`high` / `medium` / `none`), per-episode alternative swapping, direct download payload assembly, and request fulfillment disposition assembly (including validation errors for missing stream or blank decline reason).
    - Filesystem & path preview DTO decoding (`detectedNaming`, `collision`, `resolvedPath`), `.incomplete` hiding, and `last-destination` decoding.
    - Single `POST /api/downloads -> { download }` vs batch `POST /api/downloads { items } -> { downloads }` encoding/decoding, omission of `Idempotency-Key`, in-flight submit lock preventing duplicate concurrent enqueue calls, and zero auto-retry on transport timeout.
    - `POST /api/requests/:id/fulfill` `Idempotency-Key` reuse on identical timeout retry vs regeneration on payload change, `expectedVersion` + `triggerJellyfinRefresh` encoding, and `409` discrimination (`IDEMPOTENCY_CONFLICT` vs `DESTINATION_EXISTS` vs `VERSION_CONFLICT`).
    - `DownloadsStore` SSE `download.progress` in-place patching, lifecycle event refreshes (`download.queued`/`completed`/`failed`/`cancelled`), `LiveSessionStore.activeDownloadCount` badge synchronization, Pause/Resume/Cancel/Retry/Delete mutations, speed/ETA/percent formatting, and ID-deduped history pagination.
  - `DebugMockURLProtocol` and `BroWatchUITests` cover the Admin Downloads tab (Active/History switching, Pause/Resume/Cancel/Retry/Delete), Admin Direct Download from `TitleDetailView` (Source Picker + Folder Browser), and Admin Fulfill with Download from `RequestDetailView` offline without external network access.
  - `xcodegen generate && git diff --exit-code bro-watch.xcodeproj && SIMULATOR_ID=4D8CE763-2727-4B3B-A434-36DD5F4596D6 ./scripts/check.sh` exits `0` with zero build warnings and all unit and UI tests passing.
- [ ] **Live local-server Simulator check (deferred if no local `bro-watch` runtime is active during unattended execution):** Manual end-to-end Simulator verification against a live local `bro-watch` instance (browsing real media roots, creating a folder, previewing Jellyfin naming, enqueueing a download, watching live SSE progress, pause/resume/cancel, retry/delete, and fulfilling a request with a download) is executed if a local server is available or deferred to `T09`'s integrated live-server & physical-iPhone smoke test.

## Scope-out
- Downloading media files locally onto the iPhone (all transfers execute server-side via `aria2c`).
- Admin Users, User Credits overrides, Server Settings editing, and Notification Outbox views (`T08`).
- Final AppIcon artwork, repository README screenshots, and physical-iPhone LAN/Tailscale smoke test (`T09`).
- SideStore `.ipa` publishing to `bro-apps-repo` (`T10`).
