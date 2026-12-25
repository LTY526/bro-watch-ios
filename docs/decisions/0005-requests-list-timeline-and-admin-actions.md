# 0005: Requests List, Detail Timeline, and Non-Download Admin Actions

## Decision
Implement the native **Requests** tab and Request Detail experience in `bro-watch-ios` using:
- Dedicated, conflict-isolated files for parallel execution with `T05` (`Discover`):
  - `src/App/Core/Models/RequestModels.swift` for contract-matched `Codable` Request DTOs (`RequestDTO`, `RequestItemDTO`, `RequestCounts`, `RequestStatusCounts`, `RequestOverlapInfo`, `RequestsListResponse`, `RequestResponse`, `FulfillExternalPayload`, `DeclineRequestPayload`, `ReopenRequestPayload`), filter tabs (`RequestFilterTab`), conflict classification (`RequestConflictKind`), idempotency key lifecycle (`RequestMutationIdempotencyTracker`), and pure helpers (`RequestUtils`).
  - `src/App/Core/Networking/BroWatchAPIClient+Requests.swift` for Request REST endpoints (`GET /api/requests`, `GET /api/requests/:id`, `DELETE /api/requests/:id`, `POST /api/requests/:id/{fulfill-external,decline,reopen}`) without modifying `BroWatchAPIClient.swift`.
  - `src/App/Pages/Requests/` for `RequestsStore`, `RequestsView`, `RequestCardView`, `RequestDetailView`, `FulfillExternalSheet`, and `DeclineRequestSheet`, using self-contained poster thumbnail rendering (`AsyncImage` with an Ocean Teal fallback) so there is no shared-file coupling with `T05`.
  - Minimal wiring in `src/App/Layout/AppShell.swift` to swap only the Requests tab stub for `RequestsView` and pass the existing `pendingDeepLinkRequestID` binding from `NotificationInboxSheet`'s `onSelectRequest(Int)` callback.
- A `@MainActor @Observable` `RequestsStore` that registers its SSE slice handler and reconnect refresher onto `LiveSessionStore` (`T04`), keeps `LiveSessionStore.pendingRequestCount` synchronized from `statusCounts.pending`, enforces a monotonic generation counter ("latest request wins") on filter switches, performs ID-deduped pagination ordered by `(createdAt DESC, id DESC)`, and refreshes page 1 (and any open detail request) on `request.created`, `request.updated`, `request.fulfilled`, `request.declined`, and SSE reconnects.
- Strict server-aligned mutation safety on admin and user actions:
  - Attach `Idempotency-Key` (reused across retries of an identical payload after transport/timeout errors; regenerated on payload edits, new submissions, or `IDEMPOTENCY_CONFLICT`) on `POST /api/requests/:id/fulfill-external` and `POST /api/requests/:id/decline`.
  - Explicitly omit `Idempotency-Key` on `POST /api/requests/:id/reopen` because `server/src/routes/requests.ts` does not accept or enforce idempotency keys for reopen.
  - Pass `expectedVersion` from `RequestDTO.version` on all three admin mutations (`fulfill-external`, `decline`, `reopen`).
  - Discriminate HTTP `409` responses by `APIErrorEnvelope.code`: treat `IDEMPOTENCY_CONFLICT` distinctly (resetting the key and alerting the user) from stale-version (`VERSION_CONFLICT`) and state-transition (`CONFLICTING_TRANSITION`) conflicts, which immediately reload `GET /api/requests/:id`, update list/detail state, and present a clear conflict message.
- Direct deep-link resolution from `NotificationInboxSheet` via `GET /api/requests/:id`, pushing `RequestDetailView` on `200` and displaying a dismissible `"Request #<id> is no longer available."` banner on `404` or `403` (matching web's `focusedRequestMissing`).
- Clean placeholder hook (`onFulfillWithDownload: ((RequestDTO) -> Void)?`) on `RequestDetailView` for Admin **Fulfill with Download**, defaulting to an informational notice until `T07` wires `SourcePickerSheet` and `POST /api/requests/:id/fulfill`.

## Why
- **Backend contract fidelity (`bro-watch` `server/src/routes/requests.ts` & `server/src/services/requests.ts`):** The backend enforces `expectedVersion` optimistic concurrency (`409 VERSION_CONFLICT`), payload-hashed `Idempotency-Key` enforcement (`409 IDEMPOTENCY_CONFLICT`) on `fulfill-external` and `decline` (not `reopen`), non-empty `reason` on `decline`, owner-only all-pending cancellation (`DELETE /api/requests/:id`) with automatic credit refund, and server-ordered pagination (`created_at DESC, id DESC`) with live `statusCounts`.
- **Parallel-wave isolation (`T05` || `T06`):** Isolating Request models, API methods (via Swift extension), poster fallback, and Request views prevents merge conflicts with `T05` while cleanly plugging into `T04`'s `LiveSessionStore` slice hooks and `AppShell`'s existing `pendingDeepLinkRequestID` state.
- **Race-free pagination and SSE sync:** Combining monotonic generation counters on filter switches with ID-deduped page merging and page-1 refresh on `request.*` SSE events guarantees rapid tab switching cannot overwrite newer results and live creations cannot duplicate rows across infinite scroll pages.

## Alternatives considered
- **Reuse a shared `ArtworkImageView` component in `src/App/Shared/`** — deferred; `T05` is running concurrently in a separate worktree and owns Discover/Title media artwork caching. Using a compact local poster thumbnail view inside `RequestCardView` / `RequestDetailView` avoids parallel file conflicts and can be unified later if desired.
- **Add Request API methods directly into `BroWatchAPIClient.swift`** — rejected; placing them in `BroWatchAPIClient+Requests.swift` keeps `BroWatchAPIClient.swift` untouched and eliminates parallel merge conflicts.
- **Send `Idempotency-Key` on `POST /api/requests/:id/reopen` too** — rejected; `server/src/routes/requests.ts` ignores `Idempotency-Key` on `/reopen`, so sending it would misrepresent server guarantees and violate the contract (`T06` spec & implementation guide).
- **Treat all `409` errors identically** — rejected; `IDEMPOTENCY_CONFLICT` means the same key was sent with a different payload (requiring key regeneration, not assuming a concurrent edit), whereas `VERSION_CONFLICT` / `CONFLICTING_TRANSITION` means server state moved forward and requires reloading `GET /api/requests/:id`.

## Consequences
- `T07` can wire Admin **Fulfill with Download** directly into `RequestDetailView` via its `onFulfillWithDownload` callback without restructuring `RequestsView` or `RequestsStore`.
- `RequestsStore` attaches to `LiveSessionStore` while the Requests tab is active, sharing the single SSE connection and updating `LiveSessionStore.pendingRequestCount` and credit balances automatically.
- `DebugMockURLProtocol` gains `/api/requests` endpoints so `BroWatchUITests` can exercise filtering, detail timelines, user cancellation, admin actions, and missing deep-link banners deterministically offline.
