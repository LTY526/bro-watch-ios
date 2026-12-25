# 0009: Request Hiding, Disabled Email UX, and Persisted Source Picker Preferences

## Decision
Bring `bro-watch-ios` to 1:1 parity with the `T01` backend and Web UI (`T03`) for per-user request hiding, outbound email gating, and per-admin persisted Source Picker preferences:

- **Backward-compatible `Codable` defaults (`AuthModels`, `NotificationModels`, `RequestModels`, `StreamModels`):**
  - Decode `emailEnabled` on `MobileAuthResponse`, `AuthUserResponse`, and `NotificationTargetsListResponse` via `decodeIfPresent` defaulting to `true` so pre-`T01` servers never break decoding or falsely disable email UI.
  - Decode `RequestDTO.hidden` (`false` default) and `RequestsListResponse.hiddenCount` (`0` default) via `decodeIfPresent`.
  - Decode `GET`/`PUT /api/me/source-picker-preferences` wrapped as `{ preferences: { resolution, sortOrder, cachedOnly, isDefault, updatedAt } }` and encode `PUT` payloads strictly with `{ resolution, sortOrder, cachedOnly }`.
- **Session-wide `emailEnabled` hydration & live SSE propagation (`AuthSessionStore`, `LiveSessionStore`, `BroWatchApp`):**
  - Expose `BroWatchAPIClient.fetchMeSession(...) -> AuthUserResponse` (keeping `fetchMe(...) -> AuthUser` intact for callers that only need `AuthUser`).
  - Hydrate `emailEnabled` across `login`, `setup`, `bootstrap()` (`GET /api/auth/me`), `LiveSessionStore.sync(...)`, `LiveSessionStore.refreshAll()`, and `/api/me/notification-targets` loads, and update live on broadcast SSE `email.config_updated` (`{ enabled }`).
- **Per-user request hiding, restoring, and bottom `Hidden (N)` toggle (`RequestsStore`, `RequestsView`, `RequestCardView`, `RequestDetailView`):**
  - Enforce `D01`: `RequestUtils.canHide(_:)` requires `counts.pending == 0 && counts.downloading == 0`.
  - Place Hide / Restore actions in `RequestDetailView` and `RequestsView` card context menus with inline Undo feedback (`InlineStatusBanner`), and render the **Hidden (N)** / **Back to Active** toggle at the bottom of `RequestsView` safely inside `EditorialLayoutMetrics.tabBarScrollClearance` (`D04`, `D10`).
  - When `visibility == .hidden`, hide/bypass top status filter chips, omit `status=` from `GET /api/requests?visibility=hidden`, preserve server `hidden_at DESC` ordering instead of re-sorting by `createdAt`, and auto-return to `.active` when `hiddenCount` reaches `0`.
  - Guard `RequestsStore.upsertInListIfMatching(_:)` so deep-linked hidden requests (`GET /api/requests/:id`) open normally in `RequestDetailView` without injecting into the active list, and sync live via user-scoped SSE `request.visibility_updated`.
- **Disabled outbound email UX (`CreateRequestSheet`, `AccountView`):**
  - Hide the email notification section and omit `notifyTargets` in `CreateRequestSheet` whenever `!liveStore.emailEnabled` (without blocking submission on target loading or selection).
  - Show a disabled-email `InlineStatusBanner` above existing saved emails in `AccountView`, disabling Add/Edit/Default/Admin-Alert controls while keeping Delete and Refresh active (`D05`), and auto-dismissing Add/Edit sheets if `emailEnabled` flips to `false` mid-session.
- **Per-admin persisted Source Picker preferences (`SourcePickerSheet`, `StreamModels`):**
  - Seed `{ resolution, sortOrder, cachedOnly }` synchronously on `init` from `(server.id, user.id)`-scoped `UserDefaults` (`SourcePickerPreferencesCache`) for zero first-frame flicker (`D06`).
  - Reconcile with `GET /api/me/source-picker-preferences` via `SourcePickerPreferencesCoordinator`, tracking `editedFields` so in-flight GET responses never overwrite fresh user taps and `settings.cachedOnlyDefault` only serves as a fallback when no server preferences, local cache, or user edits exist.
  - Persist edits quietly via `PUT /api/me/source-picker-preferences` while keeping `playableOnly` and `searchQuery` ephemeral.

## Why
- **Zero-flicker mobile UX with cross-device parity:** Seeding Source Picker filters synchronously from `(server.id, user.id)`-scoped `UserDefaults` eliminates initial filter jumps while reconciling with server-persisted preferences keeps Web and iOS aligned per admin.
- **Backward compatibility with older servers:** Defaulting `emailEnabled = true`, `hidden = false`, and `hiddenCount = 0` via `decodeIfPresent` ensures older `bro-watch` instances continue working seamlessly.
- **Layout consistency (`D10`):** Reusing `EditorialLayoutMetrics`, `InlineStatusBanner`, `StatusPillBadge`, and full-width `.registryOutline` `.controlSize(.large)` buttons keeps `RequestsView`, `RequestDetailView`, `CreateRequestSheet`, `AccountView`, and `SourcePickerSheet` visually uniform in both Dark and Light appearances.

## Consequences
- `T06` (`SubtitlesSettingsView` and `SubtitlePickerSheet`) can build directly on `SourcePickerSheet`'s coordinator and `LiveSessionStore` without refactoring preference hydration or request visibility state.
- `DebugMockURLProtocol` supports `visibility`, `/hide` (with `409 REQUEST_NOT_HIDEABLE`), `/api/me/source-picker-preferences`, and `*-email-disabled` scenarios for deterministic offline UI and visual tests.
