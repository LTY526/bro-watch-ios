# ADR 0011: Multi-Source Fulfillment (OpenList Cloud Drive & Direct URLs)

- **Status:** Accepted
- **Date:** 2026-12-28
- **Issue:** https://github.com/LTY526/bro-watch-ios/issues/29
- **Related Backend Spec:** `bro-watch/docs/specs/t24-backend-openlist-direct-urls-and-episode-mapper.md` (`93414f3`)

## Context

`bro-watch` (`T01`) added multi-source fulfillment backing OpenList Cloud Drive (for Baidu and Quark storage mounts) and Direct URLs Paste alongside AIOStreams, sharing a canonical server-side Episode Mapper (`video`, `subtitle`, `uncategorized`), lazy dispatch-time OpenList URL resolution via `sourceRef`, paired and standalone external subtitle installation, and provider-aware download retries. All additions keep `GET /api/info` at `apiVersion: 1` and are strictly additive.

`bro-watch-ios` splits this rollout into two tasks:
- **T04 (this ADR & PR):** Forward-safe `Codable` models, OpenList Settings payload builder and API test call, `OpenListSettingsView` in Admin Settings, and `DebugMockTransport` updates.
- **T05 (follow-up):** Multi-source `SourcePickerSheet` tabs (`OpenListBrowserView`, `DirectURLInputView`, `ExternalEpisodeMapperView`) and Direct URL retry sheet in `DownloadsView`.

## Decisions

1. **Backward-compatible `apiVersion: 1` decoding:**
   - `PublicSettings` and `DownloadDefaultsSettings` decode `openlistEnabled`, `openlistUrl`, `hasOpenlistToken`, `openlistDownloadMode`, and `hasAIOStreamsUrl` via defensive `decodeIfPresent` defaults (`false`, `nil`, `.proxy`) so pre-`T01` (`v0.3.0`) servers decode cleanly.
   - `DownloadDTO` decodes `sourceProvider` (default `.aiostreams`) and `fileRole` (default `.video`) defensively, and both enums (plus all `ExternalSourceModels.swift` enums) provide `.unknown(String)` fallbacks for forward compatibility.
2. **Strict backend `.strict()` schema alignment:**
   - `EnqueueDownloadPayload.sourceUrl`, `FulfillStreamPayload.url`, and `ExternalSubtitleInputPayload.sourceUrl` are optional (`String?`) and omit the key when `nil` or whitespace-only so `sourceRef` payloads satisfy backend Zod schemas.
   - `externalSubtitles` lives on `FulfillDispositionPayload` alongside `subtitles` (encoded only when `action == .download` and non-empty), never on `FulfillStreamPayload`.
   - `fileRole` is encoded only on `EnqueueDownloadPayload` and `PreviewPathPayload`, never on `FulfillStreamPayload`. `EnqueueDownloadPayload` omits `subtitles` and `externalSubtitles` when `fileRole == .uncategorized`.
3. **Write-only OpenList token & transport configuration:**
   - `OpenListSettingsView` mirrors `SubtitlesSettingsView` (`ScrollViewReader` scroll-to-top banners, `EditorialCardContainer`, write-only `SecureField` with `WRITE-ONLY` badge and Clear-on-Save confirmation alert, segmented `Local Proxy` / `Direct URL` picker, and **Test Connection** rendering discovered drives).
   - `SettingsPayloadBuilder.validateOpenListDraft` and `validateTestOpenListDraft` reject invalid non-HTTP(S) URLs, oversized secrets (`> 512` chars), and simultaneous non-empty token + `clearOpenlistToken`.
   - `OpenList` is appended after `Subtitles (OpenSubtitles)` in `ServerSettingsView` to preserve existing UI test navigation geometry.
4. **Uncategorized subtitle-target isolation in mock transport (`V02`):**
   - `DebugMockURLProtocol.mockSubtitleTargets` excludes active downloads where `fileRole == .uncategorized`, matching the backend `getSubtitleTargets()` invariant.

## Consequences

- Admins can enable, configure, test, and clear OpenList settings from iPhone immediately against post-`T01` servers without breaking compatibility with older servers.
- All multi-source DTOs (`ExternalSourceModels.swift`, `DownloadModels.swift`, `StreamModels.swift`, `FilesystemModels.swift`) are in place and verified for `T05`.
