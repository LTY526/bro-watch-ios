# Spec: Admin OpenSubtitles Settings & Subtitle Pickers (iOS)

- **Issue:** https://github.com/LTY526/bro-watch-ios/issues/22
- **ADR:** [0010-admin-subtitles-ui.md](../decisions/0010-admin-subtitles-ui.md)

## Implemented Components

### Models & Networking
- `src/App/Core/Models/SubtitleModels.swift`: Target, candidate, quota, search, batch-match, standalone download, selection input, and warning DTOs with unknown-enum tolerance and string/int `providerFileId` decoding.
- `src/App/Core/Models/SettingsModels.swift` & `FilesystemModels.swift`: Backward-compatible OpenSubtitles fields in `PublicSettings`, `DownloadDefaultsSettings`, `UpdateSettingsPayload`, `TestOpenSubtitlesPayload`, and `OpenSubtitlesTestResult`.
- `src/App/Core/Models/DownloadModels.swift` & `StreamModels.swift`: Optional `subtitles` on `EnqueueDownloadPayload` and `FulfillDispositionPayload` (`action == .download` only) and optional `subtitleWarnings` on download/fulfill responses.
- `src/App/Core/Networking/SettingsPayloadBuilder.swift`: OpenSubtitles validation, ISO language parsing/normalization, write-only secret omission, and strict test/update payload builders.
- `src/App/Core/Networking/BroWatchAPIClient+Admin.swift` & `BroWatchAPIClient+Downloads.swift`: `testOpenSubtitles`, `fetchSubtitleTargets`, `searchSubtitles`, `batchMatchSubtitles`, `downloadSubtitleSingle`, `downloadSubtitlesBatch`.

### Admin Settings — Subtitles (`SubtitlesSettingsView.swift`)
- Wired as the 6th section in `ServerSettingsView` (`AdminSettingsStore.swift`).
- Write-only API key and optional password inputs with confirmation dialogs for Clear-on-Save, username field, preferred language chips + custom ISO input (`max 20`), `<videoStem>.<lang>.<ext>` / `<videoStem>.2.<lang>.<ext>` naming footer, **Test Connection** against unsaved candidates, and scroll-to-top status banners.

### Standalone Subtitle Picker (`SubtitlePickerUtils.swift`, `SubtitlePickerSheet.swift`)
- Supports **Movie** and **TV Series** flows:
  - Season tabs limited to eligible (`downloading`, `jellyfin`, `local`) episodes, Specials sorted last.
  - Existing on-disk (`EN`), staged (`ZH-CN STAGED`), and failed (`FR FAILED`) subtitle badges plus unmapped `pathResolutionReason` guidance and `jellyfinWarning` banner.
  - Single-episode browse with editable Search Term, `Match IMDb ID` toggle (default on), language chips, candidate badges (`BEST MATCH`, `TRUSTED`, `HI`, `FORCED`, `AI`/`MT`), and multi-select download/staging.
  - Multi-episode **Batch Season Match** with **Select Missing** / **Select All**, optional release hint, per-episode per-language swap/skip menus, **Daily Quota Guard**, chunked downloads (`50`/batch), and automatic targets refresh.

### Source Picker & Title Detail Integration
- `SourcePickerSheet.swift`: Collapsible **"Also Find Subtitles (Optional)"** card in Step 1 (movies and single episodes) and **"Batch Match Subtitles (Optional)"** card in Step 2 Batch Review (per-episode `SUB:` badges, swap menus, Daily Quota Guard).
- `TitleDetailView.swift`: Admin-only **Find Subtitles** button directly below **Find Sources & Download** (matched full-width `.controlSize(.large)`), enabled only when eligible targets exist, refreshed in `SourcePickerSheet.onCompleted` and on `liveStore.downloadsHistoryRevision` updates; non-admins never see it or trigger `/api/subtitles/targets`.
- `TitleDetailView.swift` & `RequestDetailView.swift` / `RequestsStore.swift`: Surface `subtitleWarnings` in a dedicated warning banner alongside primary video queue confirmation banners.

## Verification

- `xcodegen generate && ./scripts/check.sh` (`BroWatchTests` including `SubtitlePickerTests`, updated `SettingsPayloadTests` and `SourcePickerTests`, plus `BroWatchUITests` including `testAdminOpenSubtitlesSettingsAndSubtitlePickerFlows`).
- Dark and Light simulator visual verification via `testCaptureT06VisualVerificationScreenshots`.
