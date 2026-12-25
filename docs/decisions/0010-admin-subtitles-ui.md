# ADR 0010: Admin OpenSubtitles Settings, Source Picker Subtitles, and Standalone Subtitle Picker

- **Status:** Accepted
- **Date:** 2026-12-25
- **Issue:** https://github.com/LTY526/bro-watch-ios/issues/22
- **Related Backend Spec:** `bro-watch/docs/specs/t17-opensubtitles-and-subtitle-pipeline.md` (`d690568`)

## Context

`bro-watch` (`T02`) introduced an admin-only OpenSubtitles REST v1 integration supporting write-only secret configuration, optional account login for higher daily quotas, `<videoStem>.<lang>.<ext>` sidecar naming (`D02`), Jellyfin-safe `<videoStem>.2.<lang>.<ext>` collision suffixing (`D03`), immediate-fetch sibling staging for active downloads (`D07`), and optional subtitle attachment on download/fulfillment routes.

`bro-watch-ios` needed 1:1 parity with the Web UI (`T04`) while preserving backward compatibility with older servers and strictly adhering to `EditorialLayoutMetrics` (`D10`).

## Decisions

1. **Backward-compatible `Codable` decoding:**
   - Added `hasOpensubtitlesApiKey`, `opensubtitlesUsername`, `hasOpensubtitlesPassword`, and `subtitlePreferredLanguages` to `PublicSettings` and `hasOpensubtitlesApiKey` / `subtitlePreferredLanguages` to `DownloadDefaultsSettings` using `decodeIfPresent` defaults (`false`, `nil`, `["en", "zh-cn", "zh-tw"]`) so pre-`T02` servers continue decoding cleanly.
   - Added optional `subtitleWarnings` to `DownloadResponse`, `BatchDownloadResponse`, and `FulfillRequestResponse`.
   - Added `enqueueDirectSingleResponse` / `enqueueDirectBatchResponse` to `DownloadsStore` so `SourcePickerSheet` receives `subtitleWarnings` without breaking existing `enqueueDirectSingle` / `enqueueDirectBatch` callers.
2. **Strict Zod payload compliance:**
   - `UpdateSettingsPayload` and `TestOpenSubtitlesPayload` omit blank write-only secrets and enforce mutual exclusivity with `clearOpensubtitlesApiKey` / `clearOpensubtitlesPassword`.
   - `EnqueueDownloadPayload` and `FulfillDispositionPayload` omit `subtitles` when empty; `FulfillDispositionPayload` additionally encodes `subtitles` strictly when `action == .download`.
3. **Pure `SubtitlePickerUtils` parity:**
   - Mirrored Web `subtitle-picker.utils.ts` in `SubtitlePickerUtils.swift` for language normalization/toggle (retaining >= 1 active language), target eligibility & disabled hints, season grouping (Specials last), existing/staged/failed badge generation, search & batch-match payload validation, per-episode swap/skip, Daily Quota Guard evaluation, chunked batch download (50 items), and `subtitleWarnings` formatting.
4. **UI consistency & layout invariants (`D10`):**
   - `SubtitlesSettingsView` matches the 5 existing Settings screens (`ScrollViewReader` scroll-to-top on error/success, `EditorialCardContainer`, `.editorialInsetSubCard()`, `EditorialStickyFooterBar`, `AppHaptics`).
   - `SubtitlePickerSheet` and `SourcePickerSheet` use `NavigationStack` + `.navigationBarTitleDisplayMode(.inline)` + single cancellation toolbar action + single `EditorialStickyFooterBar` primary CTA (no `EditorialSheetHeader`, no duplicate top+bottom CTAs).
   - `TitleDetailView` places admin-only **Find Subtitles** directly below **Find Sources & Download** with matched full-width `.controlSize(.large)` styling and clear disabled contrast/hint; non-admins never render it or invoke `/api/subtitles/targets`.

## Consequences

- Admins can configure, test, and clear OpenSubtitles credentials from iOS Admin Settings.
- Admins can attach subtitles during Step 1 (movies/single episodes) and Step 2 Batch Review (multi-episode series) in `SourcePickerSheet`, with any `subtitleWarnings` surfaced in warning banners without dropping video queue confirmations.
- Admins can find and download/stage subtitles standalone for any downloading or in-Jellyfin movie or series via `SubtitlePickerSheet`.
