# ADR 0012: Extensible Fulfillment Provider Registry and Per-Provider Limits

- **Status:** Accepted
- **Date:** 2026-12-28
- **Issue:** https://github.com/LTY526/bro-watch-ios/issues/33
- **Related Backend Commit:** `bro-watch` `main` (`3fc92e6e2224248ed84bbd60974cfbd581de12bf`)

## Context

`bro-watch` (`T01`) refactored fulfillment sources into a server-driven `FulfillmentProviderRegistry` with dynamic provider endpoints (`GET /api/providers`, `PUT /api/providers/:id`, `POST /api/providers/:id/test`, `POST /api/providers/:id/list`), schema-driven configuration fields, write-only secret redaction, per-provider download limits bounded by global totals, and `?sourceProvider=` filtering on `GET /api/downloads`. All additions stay strictly additive under `apiVersion: 1`.

`bro-watch-ios` splits this rollout into two tasks:
- **T04 (this ADR & PR):** Forward- and backward-safe provider DTOs (`FulfillmentProviderModels.swift`), open `DownloadSourceRefKind`, hardened `PublicSettings` decoding, provider API client methods and `DebugMockTransport` routes, schema-driven **Fulfillment Providers** settings (`ProvidersSettingsView` + `ProviderDetailSettingsView`) with full `v0.4.0` server fallback, and a read-only **Per-Provider Overrides** summary in `DownloaderSettingsView`.
- **T05 (follow-up):** Dynamic `SourcePickerSheet` provider switcher and `DownloadsView` provider filter bar.

## Decisions

1. **Forward-safe open enums and scalar config values:**
   - `ProviderUiKind`, `ProviderRetryStrategy`, `ProviderConfigFieldType`, and `DownloadSourceRefKind` all decode unknown strings into `.unknown(String)` and round-trip cleanly.
   - `ProviderConfigValue` models the backend's strict scalar union (`string | int | double | bool | null`) without non-`Sendable` dictionary types.
   - `FulfillmentProviderDTO` maps backend web icon tokens (`sparkles`, `cloud`, `link`, `folder`, `globe`) to safe SF Symbols with `uiKind`-based fallbacks so unknown future icon tokens never render broken symbols.
   - `PublicSettings.init(from:)` uses defensive `decodeIfPresent` defaults for every legacy flat key.
2. **Strict backend `.strict()` schema alignment and explicit `null` limit clearing:**
   - `ProviderDownloadLimitsPatch` uses `NullablePatch<Int>` and `NullablePatch<String>` so clearing a previously configured per-provider override sends explicit JSON `null` (`"maxConcurrentDownloads": null`) instead of omitting the key.
   - `PerFileSpeedLimitMode` distinguishes `.inheritGlobal` (`null`), `.unlimited` (`"0"`, explicitly overriding a non-zero global per-file cap), and `.custom` (`"10M"` / `"500K"`).
   - `ProviderConfigFieldDTO.isSensitive` treats `sensitive` orthogonally to `type` (`sensitive || type == .secret`) so `aiostreams.manifestUrl` (`type: .url, sensitive: true`) renders as a write-only `SecureField` with HTTP(S) URL validation and `requiredForTest` support for stored non-cleared secrets.
3. **Full `v0.4.0` server fallback (`isLegacyFallbackMode`):**
   - When `GET /api/providers` returns HTTP `404`, `AdminSettingsStore` sets `isLegacyFallbackMode = true` and synthesizes descriptors via `FulfillmentProviderFallback.synthesize(from:)` with `openlist.endpoints.browse = "/api/openlist/list"`.
   - `ProviderDetailSettingsView` routes saves to legacy `PUT /api/settings`, routes tests to legacy `testAIOStreamsManifest` / `testOpenList` (normalized into `ProviderTestResultDTO`), and disables unsupported toggles (`aiostreams` / `direct_url`) and per-provider download limits with an informational upgrade banner.
   - Because `ProviderDetailSettingsView` covers both live `/api/providers/:id` and `v0.4.0` fallback cleanly, the legacy static `StreamAddonSettingsView` and `OpenListSettingsView` views are removed in favor of a single **Fulfillment Providers** entry (`admin.settings.providersLink`).
4. **Per-provider limits ownership:**
   - Each provider's download limits are edited inside `ProviderDetailSettingsView`, while `DownloaderSettingsView` remains focused on **Global Totals** alongside a read-only **Per-Provider Overrides** summary linking directly to each overridden provider.

## Consequences

- Adding a 4th fulfillment provider on `bro-watch` automatically surfaces it in **Admin → Server Settings → Fulfillment Providers** with toggles, schema-driven fields, connection testing, and per-provider limits without requiring an iOS release.
- Older `v0.4.0` servers remain fully configurable for AIOStreams and OpenList without `404` failures.
