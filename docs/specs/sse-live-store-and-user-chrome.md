# sse-live-store-and-user-chrome

- **ADR:** `docs/decisions/0003-sse-live-store-and-user-chrome.md`
- **Source masterplan pack:** `/Users/user/Documents/bro-watch-ios-plan` — Task `T04` (`tasks/T04-sse-live-store-notifications-credits-account.md`), Decisions `D03`, `D05`, `D06`, `D10`, Requirements `R03`, `R07`, `R08`
- **Depends on:** `bro-watch` `T01` (`origin/main` @ `028459a55cc791a44790be404863f77ad6142cf1`), `bro-watch-ios` `T03` (`origin/main` @ `5d9e5fd`)

## Goal
Build the shared real-time SSE backbone (`SSEClient`, `SSEParser`, `LiveSessionStore`) and global user chrome—Notification Bell + `NotificationInboxSheet`, Credit Balance pill + `CreditHistorySheet`, and shared `AccountView` with saved email notification targets CRUD—so `T05`, `T06`, `T07`, and `T08` attach cleanly in parallel without circular dependencies.

## Acceptance criteria

- [ ] **Dedicated cookie-less `SSEClient` and incremental `SSEParser` (`R07`):**
  - `SSEClient` uses a dedicated `URLSessionConfiguration.ephemeral` with `httpCookieStorage = nil`, `httpShouldSetCookies = false`, `httpCookieAcceptPolicy = .never`, `urlCache = nil`, `requestCachePolicy = .reloadIgnoringLocalCacheData`, `timeoutIntervalForRequest = 65`, and `timeoutIntervalForResource = .greatestFiniteMagnitude`.
  - Requests set `Accept: text/event-stream` and `Authorization: Bearer <token>`.
  - `SSEParser` is a pure incremental UTF-8/byte frame parser: it handles arbitrary chunk boundaries (including split lines and multi-byte UTF-8 sequences), supports `\n`, `\r\n`, and `\r` line endings, ignores SSE comment lines (`: ping`, `: connected`), joins multi-line `data:` fields with `\n`, defaults omitted `event:` to `"message"`, and returns `SSEEvent(event:data:id:)` frames on blank-line boundaries.
  - `SSEClient` streams `AsyncThrowingStream<SSEStreamMessage, Error>`, yielding `.connected` once HTTP `200` response headers are verified and `.event(SSEEvent)` for each frame emitted by `SSEParser`.
  - HTTP `401` with JSON `{"error": "Authentication required"}` throws `SSEError.sessionExpired`; other non-2xx responses throw `SSEError.httpStatus` without wiping stored credentials.
- [ ] **`LiveSessionStore` lifecycle, role routing, backoff, and `scenePhase` rules (`R07`):**
  - Connects to `/api/downloads/events` for `user.role == .admin` and `/api/requests/events` for `user.role == .user`.
  - Pauses SSE strictly when `scenePhase == .background` (setting connection status to `.paused`) and resumes when returning to `.active`; `scenePhase == .inactive` does **not** cancel or restart the stream.
  - On stream drop, transport error, or `SSEError.httpStatus` (non-auth HTTP error), transitions connection status to `.reconnecting`, retries with capped exponential backoff (`1s -> 2s -> 4s -> 8s -> 15s`, capped at `15s`) without clearing stored credentials, and resets backoff upon receiving `.connected`.
  - Triggers `refreshAll()` on initial `.authenticated` connect, on reconnect after drop, and on foreground resume from `.background`. `refreshAll()` fetches `/api/credits/me` (`page=1, pageSize=1`) and `/api/notifications` (`page=1, pageSize=20`), populates `creditSummary` / `creditsEnabled` / `notifications` / `unreadNotificationCount`, and invokes all registered reconnect refreshers. On reconnect after drop or foreground resume, it also increments `requestsRevision`, `creditsRevision`, `notificationsRevision`, and (for `admin` users) `downloadsRevision` and `downloadsHistoryRevision`.
  - On `SSEError.sessionExpired` (`401`), stops reconnecting immediately (no retry loop, setting connection status to `.disconnected`) and routes to `AuthSessionStore.handleSessionExpired(for:)` scoped to the active `serverID`.
  - Disconnecting on sign-out or server switch cancels the active SSE task, invalidates in-flight refreshes via a monotonic generation counter, and clears cached user data.
- [ ] **Pluggable slice hooks, revisions, and live counters (`R07`, `D10`):**
  - `LiveSessionStore` exposes `pendingRequestCount`, `activeDownloadCount` (with non-negative mutators `setPendingRequestCount(_:)` and `setActiveDownloadCount(_:)`), and revision counters (`requestsRevision`, `downloadsRevision`, `downloadsHistoryRevision`, `creditsRevision`, `notificationsRevision`).
  - Exposes `registerSliceHandler(_:)` / `unregisterSliceHandler(_:)` and `registerReconnectRefresher(_:)` / `unregisterReconnectRefresher(_:)` so `T06` and `T07` attach typed stores without `T04` importing Request or Download DTOs.
  - Dispatches every received `SSEEvent` to all registered slice handlers, increments `requestsRevision` on `request.*` events, increments `downloadsRevision` on `download.*` events, and increments `downloadsHistoryRevision` on terminal download events (`download.completed`, `download.failed`, `download.cancelled`).
- [ ] **Real-time Notifications and Credits SSE reducers (`R07`, `R08`):**
  - `notification.created` (filtered by `userId` when present) upserts the notification into `LiveSessionStore.notifications` deduplicated by `id`, sorted by `(createdAt DESC, id DESC)`, updates `unreadNotificationCount`, and bumps `notificationsRevision`.
  - `notification.read` (filtered by `userId` when present) marks the matching item (or all unread items when `all == true`) read in-place using `readAt`, updates `unreadNotificationCount`, and bumps `notificationsRevision`.
  - `credits.updated` (filtered by `userId` when present) updates `creditSummary` and bumps `creditsRevision`.
  - `credits.config_updated` updates `creditSummary.enabled` immediately, bumps `creditsRevision`, and refreshes `/api/credits/me`.
- [ ] **Notification, NotificationTarget, and Credit DTOs & API client methods (`R08`):**
  - `Codable` DTOs match `/Users/user/Documents/bro-watch` (`web/src/app/core/models.ts`, `server/src/routes/{notifications,notification-targets,credits}.ts`), tolerating heterogeneous `NotificationDTO.metadata` JSON objects and unknown future `NotificationCategory` / `CreditLedgerReason` raw values without decoding failures.
  - `BroWatchAPIClient` provides authenticated methods for `GET /api/notifications` (`page`, `pageSize`, optional `unreadOnly`), `POST /api/notifications/:id/read`, `POST /api/notifications/read-all`, `GET /api/credits/me` (`page`, `pageSize`), `GET /api/me/notification-targets` (optional `channel`), `POST /api/me/notification-targets`, `PATCH /api/me/notification-targets/:id`, and `DELETE /api/me/notification-targets/:id`.
  - Non-admin requests to create/update notification targets omit `receiveAdminAlerts` from the JSON payload (avoiding server `403 FORBIDDEN`); clearing a target label sends explicit `"label": null` while unchanged fields are omitted.
- [ ] **Global `AppShell` toolbar badges and live Admin `Downloads` tab badge (`R07`, `R08`, `D05`, `D10`):**
  - Every top-level tab navigation bar displays `NotificationBellButton` (showing a formatted unread badge `"1"..."99"` or `"99+"` when `unreadNotificationCount > 0`) and `CreditPillButton` (shown only when `liveStore.creditsEnabled == true`, displaying `"∞"` for unlimited accounts or `"<balance> / <daily>"`).
  - Admin `Downloads` tab binds `.badge(liveStore.activeDownloadCount)` so active download counts display when `> 0` and hide when `0`.
- [ ] **`NotificationInboxSheet` (`R08`):**
  - Loads paginated notifications from `GET /api/notifications` with ID deduplication across pages and live SSE inserts, supports pull-to-refresh and "Load more" pagination.
  - Supports marking a single notification read (`POST /api/notifications/:id/read`) and marking all unread notifications read (`POST /api/notifications/read-all`), updating `LiveSessionStore.unreadNotificationCount` and inbox rows immediately.
  - Tapping a notification with a positive `requestId` marks it read (if unread), dismisses the sheet, and invokes `onSelectRequest(requestId)` (wired in `AppShell` to switch to the `Requests` tab and store `pendingDeepLinkRequestID` for `T06`); tapping a `download_failed` notification without `requestId` as an admin switches to the `Downloads` tab.
- [ ] **`CreditHistorySheet` (`R08`):**
  - Loads `GET /api/credits/me` and displays balance summary (or Admin `"Unlimited"` badge), daily allowance (`dailyAllowance` / `defaultDailyCredits`), next refill time/countdown (`nextRefillAt` and `serverTimezone`), and an ID-deduped paginated ledger showing formatted delta (`+N` / `-N`), reason label, balance after, optional note/actor, and timestamp.
  - Automatically refreshes page 1 when `creditsRevision` increments while the sheet is presented.
- [ ] **Shared `AccountView` and Saved Email Notification Targets CRUD (`R08`, `D10`):**
  - Rendered directly as the `Account` tab for standard users (`user.role == .user`) and pushed from an `"Account & Preferences"` entry inside the `Admin` tab for admins (`user.role == .admin`).
  - Displays user/role summary, saved email notification targets CRUD (`/api/me/notification-targets`, enforcing `maxPerChannel` default `5`, email syntax & case-insensitive duplicate validation, optional label up to 100 chars, `isDefault` toggle, admin-only `receiveAdminAlerts` toggle, edit/clear label, and delete), Appearance Mode picker (`System` / `Light` / `Dark`), Server info & Switch Server, and Sign Out.
- [ ] **Automated verification (`R07`, `R08`):**
  - Unit tests in `BroWatchTests` cover: `SSEParser` framing (chunk splits, UTF-8 multi-byte splits, `\r\n` / `\r` / `\n`, `: ping` comments, multi-line `data:`), `SSEClient` session config & `URLProtocol` streaming / `401` handling, `SSEBackoffPolicy`, `LiveSessionStore` role channel routing / `scenePhase == .background` vs `.inactive` / reconnect `refreshAll()` / `401` session expiration without retry loop / notification & credit reducers / ID deduplication / pluggable slice dispatch, and Notification Target CRUD + non-admin payload hygiene.
  - `BroWatchUITests` verifies toolbar Bell + Credits sheets, Notification Inbox read actions, Credit History display, and `AccountView` email targets / Appearance / Sign Out for both Admin (via `Admin` tab entry) and User (`Account` tab) using `DebugMockURLProtocol`.
  - `xcodegen generate && git diff --exit-code bro-watch.xcodeproj && ./scripts/check.sh` exits `0` with zero build warnings and all tests passing.
- [ ] **Live local-server Simulator check (deferred if local `bro-watch` runtime is not active during unattended build):** Manual Simulator verification against a live `bro-watch` instance (triggering live SSE badge updates and Control Center `.inactive` vs backgrounding `.background` behavior) is verified when a local `bro-watch` server is available or deferred to `T09`'s integrated live/device smoke test.

## Scope-out
- Request and Download `Codable` DTOs and full `RequestsView` / `RequestDetailView` / `DownloadsView` screens (`T06`, `T07`).
- Admin Users, Server Settings, and Outbox management views (`T08`).
- Discover catalog browsing and Title Detail / Create Request flows (`T05`).
- Physical-iPhone LAN/Tailscale SSE smoke verification (`T09`).
