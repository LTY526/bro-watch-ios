# requests-list-timeline-and-admin-actions

- **ADR:** `docs/decisions/0005-requests-list-timeline-and-admin-actions.md`
- **Source masterplan pack:** `/Users/user/Documents/bro-watch-ios-plan` — Task `T06` (`tasks/T06-requests-list-timeline-and-admin-actions.md`), Decisions `D01`, `D05`, `D06`, Requirements `R07`, `R08`, `R10`
- **Depends on:** `bro-watch` (`origin/main` @ `028459a55cc791a44790be404863f77ad6142cf1`), `bro-watch-ios` `T04` (`origin/main` @ `d4997d5`)

## Goal
Deliver the native **Requests** tab and Request Detail experience with real-time SSE updates via `LiveSessionStore`, ID-deduped pagination, per-item timelines, admin overlap warnings, missing-request deep-link handling, owner cancellation with credit refund refresh, and non-download Admin actions (`Fulfill Externally`, `Decline`, `Reopen`).

## Acceptance criteria

- [ ] **Request `Codable` DTOs and pure helpers (`R10`):**
  - `src/App/Core/Models/RequestModels.swift` defines `Codable` DTOs matching `/Users/user/Documents/bro-watch` (`server/src/routes/requests.ts`, `server/src/services/requests.ts`, `web/src/app/core/models.ts`): `RequestMediaType`, `RequestStatus`, `RequestItemStatus`, `FulfillmentMethod`, `FulfillmentMode`, `RequestCounts`, `RequestStatusCounts`, `RequestOverlapEpisode`, `RequestOverlapInfo`, `RequestNotifyTarget`, `RequestItemDTO`, `RequestDTO`, `RequestsListResponse`, `RequestResponse`, `FulfillExternalPayload`, `DeclineRequestPayload`, and `ReopenRequestPayload`.
  - Unknown future enum raw values (`RequestStatus`, `RequestItemStatus`, `FulfillmentMethod`, `FulfillmentMode`, `RequestMediaType`) decode safely via `.unknown(String)` without failing response decoding.
  - `RequestFilterTab` maps the 6 filter chips to the exact backend `status` query strings and `RequestStatusCounts` fields:
    - `.all` (`"All"`) -> `nil` / `counts.all`
    - `.pending` (`"Pending"`) -> `"pending"` / `counts.pending`
    - `.active` (`"Active"`) -> `"downloading"` / `counts.active`
    - `.partialFailed` (`"Partial / Failed"`) -> `"partial,failed"` / `counts.partialFailed`
    - `.completed` (`"Completed"`) -> `"available"` / `counts.completed`
    - `.declined` (`"Declined"`) -> `"declined,cancelled"` / `counts.declined`
- [ ] **Dedicated Requests API client extension (`R10`):**
  - `src/App/Core/Networking/BroWatchAPIClient+Requests.swift` implements authenticated methods for:
    - `GET /api/requests` (`page`, `pageSize`, optional `status`)
    - `GET /api/requests/:id`
    - `DELETE /api/requests/:id`
    - `POST /api/requests/:id/fulfill-external` (attaches `Idempotency-Key` header when provided and encodes `expectedVersion`, `requestItemIds`, `note`, `triggerJellyfinRefresh`)
    - `POST /api/requests/:id/decline` (attaches `Idempotency-Key` header when provided and encodes `expectedVersion`, `requestItemIds`, `reason`)
    - `POST /api/requests/:id/reopen` (encodes `expectedVersion` and optional `requestItemIds`, and explicitly omits `Idempotency-Key`)
- [ ] **`RequestsStore` SSE sync, pagination, and latest-request-wins filter switching (`R07`, `R10`):**
  - `RequestsStore` (`@MainActor @Observable`) registers an SSE slice handler and reconnect refresher on `LiveSessionStore` when attached and unregisters both on detach.
  - Updates `LiveSessionStore.pendingRequestCount` from `statusCounts.pending` whenever list responses arrive.
  - Deduplicates paginated results by `id` ordered by `(createdAt DESC, id DESC)`; on `request.created`, `request.updated`, `request.fulfilled`, `request.declined`, or SSE reconnect, refreshes page 1 and merges without duplicating IDs (and refreshes the currently open detail request when relevant).
  - Tags filter/list loads with a monotonic generation counter ("latest request wins") so slow responses from a previous filter never overwrite a newly selected filter's list or error state.
- [ ] **Ocean Teal `RequestsView` and `RequestCardView` (`R07`, `R10`, `D05`):**
  - Renders horizontal status filter chips (`All`, `Pending`, `Active`, `Partial / Failed`, `Completed`, `Declined`) displaying live counts from `statusCounts`, live SSE status indicator, pull-to-refresh, infinite scroll (plus explicit Load More fallback when `currentPage < totalPages`), and empty/loading/error states.
  - `RequestCardView` renders poster thumbnail with an Ocean Teal gradient fallback, title, year, media type badge (`MOVIE` / `SERIES`), status pill (including `EXTERNAL` / `MIXED` suffix for admins), requester username badge for admins, overlap warning badge for admins (`hasOverlap == true`), progress bar when downloading, item rollup counts summary, and relative/formatted timestamp.
- [ ] **`RequestDetailView` timeline, overlaps, and role-aware actions (`R10`, `D05`):**
  - Displays full request header, request-level timeline events (`Requested`, `Fulfilled` / `Declined` / `Cancelled` / `Failed`), user request note, progress bar, and (for admins) `overlappingRequests` details (requester username, `#requestId`, status, overlapping episode codes).
  - Renders every `RequestItemDTO` row with episode code (`S01E01` or `Movie`), episode title, item status pill, progress bar/percentage when queued/downloading, fulfillment method (`External` / `Download`), fulfillment note, decline reason, and item timestamp.
  - **User / Owner cancellation:** When the signed-in standard user owns a pending request (all items pending), shows a `Cancel Request` action behind a confirmation dialog that invokes `DELETE /api/requests/:id`, updates request state, and calls `liveStore.refreshCredits()` so refunded credits appear immediately.
  - **Admin actions:**
    - `Fulfill Externally` opens `FulfillExternalSheet` (eligible items `pending` / `failed` / `declined` with multi-select, optional note, `triggerJellyfinRefresh` toggle defaulting to `true`).
    - `Decline` opens `DeclineRequestSheet` (eligible items `pending` / `failed` with multi-select, quick preset reasons, and required non-empty reason — submit button disabled while trimmed reason is empty or no items selected).
    - `Reopen` action (request-level when `counts.declined > 0`, and per-item on declined rows) invokes `POST /api/requests/:id/reopen` with `expectedVersion` and no `Idempotency-Key`.
    - Admin `Cancel Request` (when request is not `available`, `cancelled`, or `declined`) behind a confirmation dialog.
    - Clean placeholder hook (`onFulfillWithDownload: ((RequestDTO) -> Void)?`) for **Fulfill with Download** when `pending` or `failed` items exist, defaulting to an informational notice until `T07` wires `SourcePickerSheet`.
- [ ] **Mutation safety: `Idempotency-Key` reuse, `expectedVersion`, and `409` discrimination (`R10`):**
  - `fulfill-external` and `decline` send `expectedVersion = request.version` and an `Idempotency-Key` UUID managed by `RequestMutationIdempotencyTracker`: retrying an identical payload after a transport/timeout error reuses the exact same `Idempotency-Key`; editing the payload, starting a new submission, or recovering from `IDEMPOTENCY_CONFLICT` generates a fresh UUID.
  - `reopen` sends `expectedVersion = request.version` and never sends an `Idempotency-Key` header.
  - On HTTP `409`, `RequestConflictKind` distinguishes `code == "IDEMPOTENCY_CONFLICT"` from stale-version (`VERSION_CONFLICT`) and transition (`CONFLICTING_TRANSITION`) conflicts:
    - `VERSION_CONFLICT` / `CONFLICTING_TRANSITION` automatically reloads `GET /api/requests/:id`, updates detail/list state, and presents a clear conflict alert explaining the request changed and was refreshed.
    - `IDEMPOTENCY_CONFLICT` resets the tracked key and presents a distinct conflict message without mislabeling it as a concurrent version edit.
- [ ] **Notification Inbox deep-linking and missing-request handling (`R08`, `R10`):**
  - `AppShell` wires the `Requests` tab to `RequestsView` and forwards `pendingDeepLinkRequestID` from `NotificationInboxSheet`'s `onSelectRequest(Int)`.
  - Opening a deep link fetches `GET /api/requests/:id`: on `200`, navigates directly into `RequestDetailView`; on `404` or `403`, displays a dismissible `"Request #<id> is no longer available."` banner in `RequestsView` (matching web's `focusedRequestMissing`).
- [ ] **Automated verification (`R07`, `R08`, `R10`):**
  - Unit tests in `tests/BroWatchTests/RequestsTests.swift` cover: DTO decoding (including unknown statuses & optional admin fields), `RequestFilterTab` query & count mapping, ID-deduped pagination & page-1 SSE refresh merging, latest-request-wins cancellation on filter switches, `LiveSessionStore.pendingRequestCount` updates, `Idempotency-Key` reuse on identical timeout retry vs regeneration on payload change and omission on `reopen`, `409` `IDEMPOTENCY_CONFLICT` vs `VERSION_CONFLICT` discrimination & reload recovery, user cancel credit refresh, and deep-link `200` vs `404`/`403` missing-request banner state.
  - `DebugMockURLProtocol` and `BroWatchUITests` cover Requests tab rendering, status filtering, detail timeline, admin/user actions, and notification deep-link navigation without external network access.
  - `xcodegen generate && git diff --exit-code bro-watch.xcodeproj && SIMULATOR_ID=4B0F0966-4D35-49A2-9665-C575ECF60AEA ./scripts/check.sh` exits `0` with zero build warnings and all unit and UI tests passing.
- [ ] **Live local-server Simulator check (deferred if local `bro-watch` runtime is not active during unattended build):** Manual Simulator verification against a live `bro-watch` instance (filter/paginate, user cancel with credit refund, admin fulfill-external/decline/reopen, live SSE across two sessions) is verified when a local `bro-watch` server is running or deferred to `T09`'s integrated live/device smoke test.

## Scope-out
- Admin Source Picker, stream batch-matching, and download fulfillment (`POST /api/requests/:id/fulfill`) (`T07`).
- Request-to-Title detail navigation (`TitleDetailView`) and Create Request flows (`T05`, integrated in `T07`).
- Shared disk-backed `ArtworkImageView` caching (`T05`).
- Physical-iPhone LAN/Tailscale smoke verification (`T09`).
