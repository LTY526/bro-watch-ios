# Spec: Admin Dynamic Source Picker & Downloads Provider Filter (iOS)

- **Issue:** https://github.com/LTY526/bro-watch-ios/issues/35
- **ADR:** [0012-extensible-provider-registry-and-limits.md](../decisions/0012-extensible-provider-registry-and-limits.md)

## Implemented Components

### Generalized External Fulfillment Utilities & Views
- `src/App/Core/Networking/BroWatchAPIClient+Downloads.swift`:
  - Parameterized `probeDirectUrls(..., endpoint: String = "/api/external/probe-urls", ...)` so URL-paste providers can route probes to `provider.endpoints.probe` while preserving backward compatibility.
- `src/App/Pages/Title/ExternalFulfillmentUtils.swift`:
  - Removed the hardcoded 3-tab `FulfillmentSourceTab` enum.
  - Added provider ordering and visibility helpers: `sortProviders(_:)`, `availableSourceProviders(from:)` (`enabled && configured`), and `resolveSelectedProviderID(current:available:)` (defaults to `available.first?.id`, never hardcoding `aiostreams`).
  - Generalized `buildRemoteBrowserCandidates(entries:providerID:)` (with `buildOpenListCandidates` delegating to `"openlist"`), `buildDirectURLCandidates(..., sourceProvider:)`, `hasValidSourceRef(_:)`, `buildExternalSubtitleInput(_:)`, and `partitionExternalMapperSubmission(...)` so any registered `remoteBrowser` or `urlPaste` provider (including synthetic 4th providers such as `webdav`) preserves its `sourceProvider` and `DownloadSourceRef(kind:path:)` across videos, paired subtitles, standalone subtitles, and uncategorized extras.
  - Added metadata-driven badge, filter, and retry helpers (`DownloadProviderBadgeInfo`, `DownloadsProviderFilterOption`, `providerBadgeInfo`, `providerBadgeLabel`, `resolveRetryStrategy`, `requiresFreshURLRetry`, `retryButtonLabel`, `retryFeedbackMessage`, and `buildDownloadsProviderFilterOptions`), showing provider badges uniformly whenever `showBadge == true` and formatting `.unknown(String)` IDs cleanly.
- `src/App/Pages/Title/OpenListBrowserView.swift` & `src/App/Pages/Title/DirectURLInputView.swift`:
  - Parameterized both views by `provider: FulfillmentProviderDTO`, using `provider.displayName`, `provider.endpoints.browse` (`listProviderDirectory`), `provider.endpoints.probe` (`probeDirectUrls`), and `provider.id` for candidate provenance.

### Dynamic `SourcePickerSheet` (`R15`, `V14`, `V15`)
- `src/App/Pages/Title/SourcePickerSheet.swift`:
  - Loads providers via `GET /api/providers` (falling back to `FulfillmentProviderFallback.synthesize(from: settings)` on `v0.4.0` HTTP `404`), filters to `enabled && configured`, and renders a horizontally scrollable `EditorialFilterChip` bar (`sourcePicker.providerBar`, chips `sourcePicker.providerChip.<id>`).
  - Defaults `selectedProviderID` to `availableProviders.first?.id` and calls `loadAnchorStreams()` lazily only when a `.streamSearch` provider is selected and streams have not yet been loaded for the current context, season, or anchor episode (`V14`).
  - Keys `OpenListBrowserView` and `DirectURLInputView` with `.id(provider.id)` so switching between two `remoteBrowser` or `urlPaste` providers resets directory/input state cleanly (`V14`).
  - Renders a dedicated 0-provider empty state (`sourcePicker.noProvidersCard`) guiding admins to **Admin → Server Settings → Fulfillment Providers** while keeping in-picker **Mark Fulfilled Externally** and **Reject with Reason** actions available whenever `context.requestId != nil` (`V15`).
  - Handles unknown `ProviderUiKind` values gracefully (`sourcePicker.unsupportedProviderCard`).
  - **OpenSubtitles scope (`V15`):** In-picker OpenSubtitles search and batch-match attachment (`singleSubtitleAttachmentCard` / `batchSubtitleAttachmentCard`) remains intentionally scoped to `.streamSearch` providers; `remoteBrowser` and `urlPaste` providers continue to attach paired and standalone external subtitle files through `ExternalEpisodeMapperView`.

### Dynamic `DownloadsStore` & `DownloadsView` Provider Filter (`R16`, `V12`, `V13`, `V16`)
- `src/App/Pages/Downloads/DownloadsStore.swift`:
  - Loads registered providers via `GET /api/providers` (setting `isLegacyFallbackMode = true` and synthesizing from `/api/settings` on `v0.4.0` HTTP `404`) and tracks `selectedProviderFilter: String?` (`nil` = All).
  - Filters Active downloads client-side (`filteredActiveDownloads`) while keeping `liveStore.setActiveDownloadCount(activeDownloads.count)` strictly bound to the **unfiltered** active total (`D11`, `V13`).
  - Passes `sourceProvider: effectiveHistoryProviderFilter` on History page fetches; on filter change, cancels in-flight `historyRefreshTask`, resets `historyPage = 1`, and refreshes History with `replace: true` so `History (M)` updates immediately (`V13`).
  - Guards `applyUpsertedDownload` so terminal updates only merge into `historyDownloads` when they match `effectiveHistoryProviderFilter`, and schedules History refresh on `download.queued` when History has already loaded (`V13`).
  - In `v0.4.0` fallback mode (`isLegacyFallbackMode == true`), leaves `effectiveHistoryProviderFilter` as `nil` so History pagination is never client-filtered behind `emptyStateCard` (`V12`).
  - Drives retry toast text from `ExternalFulfillmentUtils.retryFeedbackMessage(for:providerMap:)` (`V16`).
- `src/App/Pages/Downloads/DownloadsView.swift`:
  - Preserves the 2-segment `Active (N) | History (M)` segmented control with both counts reflecting the selected provider filter (`V13`).
  - Adds a horizontally scrollable `EditorialFilterChip` provider bar (`downloads.providerFilterBar`, `downloads.providerFilter.all`, `downloads.providerFilter.<id>`) with live per-provider active counts on Active; hides History provider filtering with an upgrade banner (`downloads.historyLegacyFilterNote`) in `v0.4.0` fallback mode (`V12`).
  - Drives uniform provider badges (`showBadge`, `shortLabel`, `accentToken`, `.unknown(String)` fallback), retry button labels, `DirectURLRetrySheet` gating (`provider.retryStrategy == .freshUrlRequired`, fallback `dl.sourceProvider == .directUrl`), and the retry sheet header badge from provider metadata (`V16`).

## Verification

- `xcodegen generate && ./scripts/check.sh` across `BroWatchTests` (including dynamic provider filtering, synthetic 4th `remoteBrowser` flow, `DownloadsStore` unfiltered badge invariant, History `sourceProvider` pagination reset, cross-provider `applyUpsertedDownload` guard, `v0.4.0` fallback behavior, and metadata-driven badge/retry gating) and `BroWatchUITests` (including dynamic `SourcePickerSheet` provider chips and `DownloadsView` Active/History provider filter bar coverage).
