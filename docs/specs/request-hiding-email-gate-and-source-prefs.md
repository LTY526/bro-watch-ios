# request-hiding-email-gate-and-source-prefs

- **ADR:** `docs/decisions/0009-request-hiding-email-gate-and-source-prefs.md`
- **Issue:** https://github.com/LTY526/bro-watch-ios/issues/20
- **Depends on:** `bro-watch` `T01` (`origin/main` @ `f780628efe855121546ec5ae5eca8795586c3505`, PR #48)

## Goal
Bring `bro-watch-ios` to 1:1 parity with the `T01` backend and Web UI for per-user request hiding/restoring, outbound email disabled UX in `CreateRequestSheet` and `AccountView`, and per-admin server-persisted Source Picker preferences.

## Acceptance criteria

- [x] **Request hiding and restoring (`R8`, `R9`, `D01`):**
  - `RequestUtils.canHide(_:)` enforces `counts.pending == 0 && counts.downloading == 0`.
  - Eligible requests can be hidden (`POST /api/requests/:id/hide`) and restored (`DELETE /api/requests/:id/hide`) from `RequestDetailView` and `RequestsView` card context menus with inline Undo feedback.
  - Non-hideable requests (`409 REQUEST_NOT_HIDEABLE`) trigger conflict recovery and reload latest details.
- [x] **Bottom Hidden (N) toggle, deep-link guard, and SSE (`R10`, `R11`, `D04`):**
  - A full-width **Hidden (N)** / **Back to Active** toggle renders at the bottom of `RequestsView` inside `EditorialLayoutMetrics.tabBarScrollClearance`.
  - Hidden mode hides/bypasses top status filter chips, omits `status=` query params, preserves server `hidden_at DESC` ordering, and auto-returns to active view when `hiddenCount` reaches `0`.
  - Deep-linking a hidden request (`GET /api/requests/:id`) opens `RequestDetailView` without injecting the hidden item into the active list (`upsertInListIfMatching`).
  - Live user-scoped SSE `request.visibility_updated` updates `hiddenCount`, active/hidden lists, and `activeDetail.hidden`.
- [x] **Disabled outbound email UX (`R13`, `D05`):**
  - `emailEnabled` (defaulting to `true` for pre-`T01` servers) hydrates across `login`, `setup`, `fetchMeSession`, `LiveSessionStore.refreshAll()`, and `/api/me/notification-targets`, and updates live on SSE `email.config_updated`.
  - When `liveStore.emailEnabled == false`, `CreateRequestSheet` hides the email notification card and omits `notifyTargets` from request payloads without blocking submit.
  - When `liveStore.emailEnabled == false`, `AccountView` shows a disabled-email `InlineStatusBanner` above saved addresses and disables Add/Edit/Default/Admin-Alert controls while keeping Delete and Refresh enabled.
- [x] **Per-admin persisted Source Picker preferences (`R15`, `D06`, `R16`):**
  - `SourcePickerSheet` seeds `{ resolution, sortOrder, cachedOnly }` from `(server.id, user.id)`-scoped `UserDefaults` with zero flicker.
  - Reconciles with `GET /api/me/source-picker-preferences` (`{ preferences: { resolution, sortOrder, cachedOnly, isDefault, updatedAt } }`) without letting `settings.cachedOnlyDefault` or in-flight GETs overwrite saved/tapped values.
  - Persists edits quietly via strict `PUT /api/me/source-picker-preferences` (`{ resolution, sortOrder, cachedOnly }`), keeping `playableOnly` and `searchQuery` ephemeral.
- [x] **Layout consistency & visual verification (`D10`, `R16`):**
  - All updated views strictly follow `EditorialLayoutMetrics` (`16pt` screen/card padding, `0pt` header inset, `88pt` tab bar clearance), shared primitives, >=44pt hit targets with `AppHaptics`, and zero duplicate sheet CTAs.
  - Verified visually in Dark and Light modes on iOS Simulator.

## Scope-out
- OpenSubtitles settings and subtitle pickers (`T06`).
- SideStore `.ipa` publishing.
