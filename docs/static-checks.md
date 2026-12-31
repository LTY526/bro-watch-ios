# Static checks

Last reviewed: 2026-12-31
Entrypoint: `scripts/check.sh` (fast static checks only: `./scripts/check.sh --static-only`)

## Standard strict tooling

| Stack | Tool | Config | Mode |
| --- | --- | --- | --- |
| Swift 6 / iOS 26 | Xcode / Swift compiler | `project.yml` (`SWIFT_TREAT_WARNINGS_AS_ERRORS: YES`) | Warnings as errors |
| Swift (production `src/`) | SwiftLint | `.swiftlint.yml` | `--strict` error-only safety rules (zero style nitpicks) |
| Shell scripts | `bash -n` | `scripts/check.sh` | Error-only syntax check |

## Custom invariant rules (`scripts/check-invariants.mjs`)

| ID | Rule (plain English) | Linked principle / goal | Status |
| --- | --- | --- | --- |
| SC-01 | Block UI design-token drift and hand-editing vendored `BroDesign` files | `DP-IOS-03`, `SG-user-and-admin-flows-02` | active |
| SC-02 | Keep sideload packaging safe (no paid entitlements, cloud/push APIs, or shared Debug/Release bundle IDs) | `DP-IOS-02`, `SG-user-and-admin-flows-02` | active |
| SC-03 | Block storing auth tokens, passwords, or secrets in `UserDefaults` | `DP-IOS-01`, `DP-02`, `SG-networking-auth-and-live-sync-01` | active |
| SC-04 | Enforce cookieless ephemeral networking confined to `BroWatchAPIClient`, `SSEClient`, and `ArtworkImageCache` | `DP-IOS-01`, `SG-networking-auth-and-live-sync-01` | active |
| SC-05 | Keep `DebugMockURLProtocol` and `BRO_WATCH_UI_MOCK_SCENARIO` gated behind `#if DEBUG` | `SG-user-and-admin-flows-01`, `SG-user-and-admin-flows-02` | active |
| SC-06 | Block skipped or disabled tests without an explicit opt-in or tracked reason | Test hygiene | active |
| SC-07 | Block new `Mock*`, `Stub*`, `Fake*`, or `URLProtocol` types outside `tests/BroWatchTests/Helpers/` | Test hygiene | active |

### SC-01. Block UI design-token drift and hand-editing vendored `BroDesign` files
- **Why:** Keeps screens aligned with `bro-design` tokens and ensures vendored design files are always updated cleanly through `bro-design/scripts/sync.mjs`.
- **Bad:** `.foregroundStyle(.blue)` in a SwiftUI view, or manually editing `src/App/Shared/BroDesign/BroTokens.swift` so its SHA-256 differs from `bro-design.lock.json`.
- **Good:** `.foregroundStyle(BroColor.accent)`, and syncing `BroDesign` through `bro-design/scripts/sync.mjs`.
- **Enforced by:** `scripts/check-invariants.mjs` (verifies `bro-design.lock.json` hashes and invokes sibling `bro-design/scripts/audit-drift.mjs` when present)
- **Added from:** Initial bootstrap (`DP-IOS-03`, `SG-user-and-admin-flows-02`)
- **Status:** active

### SC-02. Keep sideload packaging safe (no paid entitlements, cloud/push APIs, or shared Debug/Release bundle IDs)
- **Why:** Paid entitlements (`CloudKit`, `iCloud`, `aps-environment`, App Groups) break free-certificate sideloading, and sharing a bundle ID across Debug and Release risks colliding with installed Release builds.
- **Bad:** `import CloudKit`, `registerForRemoteNotifications()`, adding `aps-environment` / iCloud / App Group keys to `project.yml` or `.entitlements`, or removing the Debug `PRODUCT_BUNDLE_IDENTIFIER` override in `project.yml`.
- **Good:** Zero-entitlement HTTP/SSE networking and distinct `local.bro-watch.ios` / `local.bro-watch.ios.debug` bundle IDs.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (`DP-IOS-02`, `SG-user-and-admin-flows-02`)
- **Status:** active

### SC-03. Block storing auth tokens, passwords, or secrets in `UserDefaults`
- **Why:** `UserDefaults` is unencrypted plist storage; sliding Bearer tokens and credentials must live exclusively in `KeychainTokenStore`.
- **Bad:** `UserDefaults.standard.set(accessToken, forKey: "authToken")` or `defaults?.set(password, forKey: "serverPassword")`.
- **Good:** `try tokenStore.saveToken(token, for: serverID)`, reserving `UserDefaults` for non-sensitive UI and server-registry metadata.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (`DP-IOS-01`, `DP-02`, `SG-networking-auth-and-live-sync-01`)
- **Status:** active

### SC-04. Enforce cookieless ephemeral networking confined to `BroWatchAPIClient`, `SSEClient`, and `ArtworkImageCache`
- **Why:** Prevents ad-hoc `URLSession.shared` or `.default` calls from silently storing HTTP cookies across server switches/sign-outs, writing API responses to disk cache, or bypassing `DebugMockURLProtocol` in offline UI tests.
- **Bad:** `URLSession.shared.data(from: url)`, `URLSessionConfiguration.default`, or creating a `URLSession` inside a SwiftUI view or store.
- **Good:** Ephemeral, cookie-free `makeSessionConfiguration()` inside `BroWatchAPIClient.swift`, `SSEClient.swift`, or `ArtworkImageView.swift`.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (`DP-IOS-01`, `SG-networking-auth-and-live-sync-01`)
- **Status:** active

### SC-05. Keep `DebugMockURLProtocol` and `BRO_WATCH_UI_MOCK_SCENARIO` gated behind `#if DEBUG`
- **Why:** Enforces ADR 0008 so offline mock transport code and environment triggers can never compile into Release IPAs.
- **Bad:** Referencing `DebugMockURLProtocol` or reading `BRO_WATCH_UI_MOCK_SCENARIO` outside an active `#if DEBUG` block.
- **Good:** Keeping `DebugMockTransport.swift` and all mock transport hooks strictly inside `#if DEBUG ... #endif`.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (`SG-user-and-admin-flows-01`, `SG-user-and-admin-flows-02`, ADR 0008)
- **Status:** active

### SC-06. Block skipped or disabled tests without an explicit opt-in or tracked reason
- **Why:** Prevents silently skipping failing or inconvenient tests while still permitting opt-in documentation screenshot tests.
- **Bad:** `@Test(.disabled()) func testApprove()` or `throw XCTSkip("todo")` in `tests/`.
- **Good:** Running all tests unconditionally, or opt-in screenshot capture gated on `TEST_RUNNER_BRO_WATCH_*SCREENSHOT_DIR` (or an explicit `// tracked-skip: <reason>` comment).
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (test hygiene)
- **Status:** active

### SC-07. Block new `Mock*`, `Stub*`, `Fake*`, or `URLProtocol` types outside `tests/BroWatchTests/Helpers/`
- **Why:** Stops per-file mock sprawl and keeps new test doubles confined to a single leaf-replay boundary (`tests/BroWatchTests/Helpers/`). Existing 12 leaf test doubles across 11 legacy test files are frozen in a ratchet allowlist so no new ones can be added anywhere outside `Helpers/`.
- **Bad:** Adding `final class MockAuthSessionStore` or another ad-hoc `URLProtocol` class inside a test file under `tests/BroWatchTests/`.
- **Good:** Placing shared leaf-replay helpers under `tests/BroWatchTests/Helpers/` and running real stores and API clients against them.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (test hygiene)
- **Status:** active
