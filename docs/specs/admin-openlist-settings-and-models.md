# Spec: Admin OpenList Settings & Multi-Source API Models (iOS)

- **Issue:** https://github.com/LTY526/bro-watch-ios/issues/29
- **ADR:** [0011-multi-source-fulfillment-openlist-and-direct-urls.md](../decisions/0011-multi-source-fulfillment-openlist-and-direct-urls.md)

## Implemented Components

### Forward-Safe Models (`apiVersion: 1`)
- `src/App/Core/Models/SettingsModels.swift`:
  - Added `OpenListDownloadMode` (`.proxy` / `.direct`), `TestOpenListPayload`, `OpenListTestDrive`, and `OpenListTestResult`.
  - Extended `PublicSettings` with defensive `decodeIfPresent` fields (`openlistEnabled`, `openlistUrl`, `hasOpenlistToken`, `openlistDownloadMode`) defaulting to `false`, `nil`, `false`, `.proxy`.
  - Extended `UpdateSettingsPayload` with `openlistEnabled`, `openlistUrl` (`NullablePatch<String>`), `openlistToken`, `clearOpenlistToken`, and `openlistDownloadMode`.
- `src/App/Core/Models/FilesystemModels.swift`:
  - Extended `DownloadDefaultsSettings` with defensive `hasAIOStreamsUrl`, `openlistEnabled`, and `openlistDownloadMode`.
  - Extended `PreviewPathPayload` with optional `fileRole: DownloadFileRole?` (omitted when `nil`).
- `src/App/Core/Models/DownloadModels.swift`:
  - Added `DownloadSourceProvider` (`.aiostreams`, `.openlist`, `.directUrl`, `.unknown(String)`), `DownloadFileRole` (`.video`, `.uncategorized`, `.unknown(String)`), `DownloadSourceRef`, and `ExternalSubtitleInputPayload`.
  - Extended `DownloadDTO` with defensive `sourceProvider` and `fileRole`.
  - Made `EnqueueDownloadPayload.sourceUrl` optional (`String?`, omitted when `nil`/blank) and added `sourceRef`, `sourceProvider`, `fileRole`, `skipRedirectResolve`, `splitOverride`, and `externalSubtitles` (subtitles omitted when `fileRole == .uncategorized`).
  - Extended `RetryDownloadPayload` with optional `skipRedirectResolve` and `splitOverride`.
- `src/App/Core/Models/StreamModels.swift`:
  - Made `FulfillStreamPayload.url` optional (`String?`, omitted when `nil`/blank) and added `sourceRef`, `sourceProvider`, `skipRedirectResolve`, and `splitOverride` (strictly excluding `fileRole` and `externalSubtitles`).
  - Added optional `externalSubtitles` to `FulfillDispositionPayload` alongside `subtitles` (encoded only when `action == .download` and non-empty).
- `src/App/Core/Models/ExternalSourceModels.swift`:
  - Added Swift 6 `Sendable` DTOs and `.unknown(String)` enums for `POST /api/openlist/list`, `POST /api/external/map-episodes`, `POST /api/external/probe-urls`, and `POST /api/external/subtitles`.

### Payload Builder & API Client
- `src/App/Core/Networking/SettingsPayloadBuilder.swift`:
  - Added `OpenListDraft`, `TestOpenListDraft`, `validateOpenListDraft`, `validateTestOpenListDraft`, `buildOpenListUpdatePayload`, and `buildTestOpenListPayload`.
  - Validates `http://`/`https://` URLs, strips trailing slashes, enforces `<= 512` token length, omits blank tokens on save, and rejects simultaneous new token + `clearOpenlistToken`.
- `src/App/Core/Networking/BroWatchAPIClient+Admin.swift`:
  - Added `testOpenList` (`POST /api/settings/test-openlist`, 20s timeout).
- `src/App/Core/Networking/DebugMockTransport.swift`:
  - Added OpenList defaults, `PUT /api/settings` OpenList persistence + conflict rejection, `POST /api/settings/test-openlist` mock route returning mock `/baidu` and `/quark` drives, `makeMockQueuedDownload` provenance support, and `dl.fileRole != .uncategorized` filtering in `mockSubtitleTargets`.

### Admin Settings — OpenList (`OpenListSettingsView.swift`)
- Wired as the 7th sub-page in `ServerSettingsView` (`AdminSettingsStore.swift`, `admin.settings.openlistLink`).
- Features `ScrollViewReader` scroll-to-top error/success banners, Enable toggle, Base URL input, write-only Admin Token `SecureField` with `WRITE-ONLY` badge and Clear-on-Save confirmation alert, segmented `Local Proxy` / `Direct URL` transport picker, **Test Connection** showing discovered drives or error message, and sticky **Save OpenList Settings** CTA.

## Verification

- `xcodegen generate && ./scripts/check.sh` across `BroWatchTests` (including expanded `SettingsPayloadTests` and `APIClientTests`) and `BroWatchUITests`.
