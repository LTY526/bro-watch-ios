# Project goals

Parent: ../bro-watch/docs/project-goals.md
Last reviewed: 2026-12-29

Inherits product-level goals (`PG-01`–`PG-03`) and product non-goals (`NG-01`–`NG-02`) from `../bro-watch/docs/project-goals.md`. Subsystem goals below measure the native iOS client (`bro-watch-ios`).

## Subsystem goals

### Subsystem: networking-auth-and-live-sync
Covers `BroWatchAPIClient`, Keychain multi-server profiles, `AuthSessionStore`, forward-safe DTOs + `FulfillmentProviderFallback`, and SSE `LiveSessionStore`.

#### SG-networking-auth-and-live-sync-01. Resilient Keychain sessions, API skew tolerance, and SSE recovery
- **Outcome:** Multi-server connect, 90-day sliding Bearer auth, offline launches, forward-safe decoding of future server fields, `v0.4.0` server fallback, and live SSE badge/slice refreshes stay reliable across LAN, Tailscale, and HTTPS networks.
- **Measured by:** `./scripts/check.sh -only-testing:BroWatchTests/APIClientTests -only-testing:BroWatchTests/AuthSessionStoreTests -only-testing:BroWatchTests/KeychainAndRegistryTests -only-testing:BroWatchTests/URLNormalizerTests -only-testing:BroWatchTests/SSEParserAndClientTests -only-testing:BroWatchTests/LiveSessionStoreTests -only-testing:BroWatchTests/SettingsPayloadTests`
- **Current baseline:** `unmeasured` on `v0.5.1` (`9429c24`; last recorded earlier run was `142` unit + `7` UI tests green on `2026-12-25`, prior to `v0.4.0`/`v0.5.0` provider milestones)
- **Target:** `100%` pass across Bearer auth, Keychain profile persistence, offline launch preservation, open-enum decoding, `NullablePatch` explicit `null` clearing, legacy fallback, and SSE reconnect tests in Debug & Release.
- **Non-regression bar:** Offline/transient network failures never clear Keychain Bearer tokens; unknown server enum strings/icons decode gracefully without failing requests; non-admin payloads never send admin-only fields (such as `receiveAdminAlerts`).
- **Status:** active

### Subsystem: user-and-admin-flows
Covers Discover, Search, Title Detail, Requests, Credits, Notifications, Admin Users, dynamic Providers & Server Settings, Source Picker, Episode Mapper, Live Downloads, Outbox, Dark/Light Ocean Teal UI, and sideload packaging.

#### SG-user-and-admin-flows-01. Full User & Admin parity across offline unit and UI suites
- **Outcome:** Every core User and Admin workflow matches the `bro-watch` Web UI—including dynamic schema-driven Providers, Source Picker, Episode Mapper, Live Downloads (`Queuing`/progress/filtering), Requests, Credits, and Outbox—verified deterministically offline via `DebugMockTransport`.
- **Measured by:**
  1. `./scripts/check.sh -only-testing:BroWatchTests` (all 19 `XCTestCase` unit suites)
  2. `./scripts/check.sh -only-testing:BroWatchUITests` (Debug & Release sequential UI flows on `iPhone 18 Pro`)
- **Current baseline:** `unmeasured` on `v0.5.1` (`9429c24`)
- **Target:** `100%` `BroWatchTests` and `BroWatchUITests` pass in Debug & Release, with every new server capability covered by mock-transport unit tests and UI flows.
- **Non-regression bar:** `BRO_WATCH_TEST_STORE=temporary` keeps tests isolated from live Keychain/preferences; dynamic provider screens render from server `configSchema` without per-provider hardcoded views; UI layouts clamp chips and labels without horizontal overflow.
- **Status:** active

#### SG-user-and-admin-flows-02. Sideload-ready packaging, Dark/Light polish, and Bro Apps visual alignment
- **Outcome:** Unsigned `arm64` Release builds package and install cleanly via sideload with isolated Debug/Release bundle IDs, crisp Dark/Light rendering, and shared Bro Apps visual primitives aligned with `bro-finance` and `bro-scanner`.
- **Measured by:**
  1. `./scripts/check.sh -configuration Release`
  2. `./scripts/build-ipa.sh` manifest/packaging check (`MinimumOSVersion = 26.0`, zero paid entitlements, `local.bro-watch.ios` vs `local.bro-watch.ios.debug`)
  3. Named human/device check: Dark & Light Release visual audit on `iPhone 18 Pro` / physical iPhone for new or modified screens
- **Current baseline:** `dist/bro-watch-0.5.1-unsigned.ipa` built (`5.83 MB`, `2026-12-29`, `9429c24`); Release test run & post-`v0.5.1` visual audit `unmeasured`
- **Target:** Every release produces a verified unsigned `arm64` IPA with `100%` Release test pass and zero Dark/Light clipping, flicker, or keyboard-dismissal regressions.
- **Non-regression bar:** Zero paid entitlements in `project.yml`/`Info.plist`; Debug and Release keep distinct bundle IDs and display names; artwork caching avoids frame flicker and stays memory-bounded.
- **Status:** active
