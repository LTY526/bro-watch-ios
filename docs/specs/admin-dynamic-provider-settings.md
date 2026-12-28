# Spec: Admin Dynamic Provider Settings & Provider Registry Models (iOS)

- **Issue:** https://github.com/LTY526/bro-watch-ios/issues/33
- **ADR:** [0012-extensible-provider-registry-and-limits.md](../decisions/0012-extensible-provider-registry-and-limits.md)

## Implemented Components

### Forward- and Backward-Safe Provider Models (`apiVersion: 1`)
- `src/App/Core/Models/FulfillmentProviderModels.swift`:
  - Open `Sendable` enums: `ProviderUiKind`, `ProviderRetryStrategy`, `ProviderConfigFieldType` (all with `.unknown(String)`).
  - Strict scalar config union `ProviderConfigValue` (`.string`, `.int`, `.double`, `.bool`, `.null`).
  - Schema and descriptor DTOs: `ProviderConfigFieldOptionDTO`, `ProviderConfigFieldDTO` (supporting orthogonal `sensitive`, `requiredWhenEnabled`, `requiredForTest`, `maxLength`), `ProviderDownloadLimitsDTO`, `ProviderDownloadLimitsPatch` (with `NullablePatch` for explicit JSON `null` clearing), `ProviderSecretFieldStateDTO`, `ProviderEndpointsDTO`, `ProviderGlobalLimitsDTO`, `FulfillmentProviderDTO` (including `showBadge` and safe SF Symbol fallback), `ProvidersListResponse`, `ProviderResponse`, `UpdateProviderPayload`, `TestProviderPayload`, `ProviderTestDetailDTO`, `ProviderTestItemDTO`, and `ProviderTestResultDTO` (with legacy `ManifestTestResult` / `OpenListTestResult` normalizers).
  - `ProviderSettingsPayloadBuilder`: schema-driven draft hydration, `canTest` (`requiredForTest` allowing stored non-cleared secrets), field & limit validation, `UpdateProviderPayload` / `TestProviderPayload` builders, and `v0.4.0` legacy settings/test payload builders.
  - `FulfillmentProviderFallback`: synthesizes `aiostreams`, `openlist` (`endpoints.browse = "/api/openlist/list"`), and `direct_url` from `PublicSettings` or `DownloadDefaultsSettings` when connected to a `v0.4.0` server.
- `src/App/Core/Models/DownloadModels.swift`:
  - Widened `DownloadSourceRefKind` to an open enum (`case openlist`, `case unknown(String)`).
- `src/App/Core/Models/SettingsModels.swift`:
  - Hardened `PublicSettings.init(from:)` with defensive `decodeIfPresent` defaults for every flat key.

### API Client & Mock Transport
- `src/App/Core/Networking/BroWatchAPIClient+Admin.swift`:
  - Added `fetchProviders`, `updateProvider`, and `testProvider`.
- `src/App/Core/Networking/BroWatchAPIClient+Downloads.swift`:
  - Added optional `sourceProvider: String?` query parameter to `fetchDownloads`.
  - Added `listProviderDirectory(baseURL:token:serverID:endpoint:payload:)` (with `listOpenListDirectory` delegating to `"/api/openlist/list"`).
- `src/App/Core/Networking/DebugMockTransport.swift`:
  - Added mock routes for `GET /api/providers`, `PUT /api/providers/:id`, `POST /api/providers/:id/test`, `POST /api/providers/:id/list` (enforcing `400 PROVIDER_DISABLED`), `?sourceProvider=` filtering on `GET /api/downloads`, bidirectional sync with `PUT /api/settings`, and `legacy-v040` scenario `404` responses.

### Dynamic Providers Settings UI & Downloader Summary
- `src/App/Pages/Admin/Settings/AdminSettingsStore.swift`:
  - Tracks `providers`, `globalLimits`, `isLegacyFallbackMode`, `loadProviders`, `saveProvider`, and `saveLegacyProviderFallback`.
  - Replaced separate `Stream Addon` and `OpenList Cloud Drive` links in `ServerSettingsView` with a single **Fulfillment Providers** entry (`admin.settings.providersLink`), removing obsolete `StreamAddonSettingsView.swift` and `OpenListSettingsView.swift`.
- `src/App/Pages/Admin/Settings/ProvidersSettingsView.swift`:
  - Lists all registered providers with icon, status pill (`Active` / `Needs Setup` / `Disabled`), custom limits summary, inline enable toggle, and navigation to `ProviderDetailSettingsView`.
- `src/App/Pages/Admin/Settings/ProviderDetailSettingsView.swift`:
  - Schema-driven editor rendering enable toggle, `configSchema` fields (`url`, `secret`, `text`, `boolean`, `select`, `number`, unknown fallback; `field.isSensitive` drives write-only `SecureField` + masked hint + destructive clear confirmation alert), live **Test Connection** card (`details[]` + `items[]`), and **Download Limits** section (`Max Concurrent`, `Provider Total Speed`, `Per-File Speed` with `Inherit Global | Unlimited | Custom`, and `Connections / Split`).
  - Routes saves/tests to legacy `/api/settings` endpoints and disables unsupported controls with an upgrade banner when `isLegacyFallbackMode == true`.
- `src/App/Pages/Admin/Settings/DownloaderSettingsView.swift`:
  - Keeps **Global Totals** editing and adds a read-only **Per-Provider Overrides** card (`admin.settings.downloader.providerOverridesCard`) with direct navigation links to each overridden provider.

## Verification

- `xcodegen generate && ./scripts/check.sh` across `BroWatchTests` (including dynamic provider decoding, synthetic 4th provider, `DownloadSourceRefKind`, `PublicSettings` defensive decoding, `v0.4.0` fallback synthesis, payload/limit validation, and mock API/store tests) and `BroWatchUITests` (including `testAdminHubUsersCreditsSettingsAndOutbox`, `testCaptureDocumentationScreenshots`, and `testAdminOpenListSettingsFlow`).
