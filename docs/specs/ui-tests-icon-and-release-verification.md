# ui-tests-icon-and-release-verification

- **ADR:** `docs/decisions/0008-ui-tests-icon-and-release-verification.md`
- **Source masterplan pack:** `/Users/user/Documents/bro-watch-ios-plan` — Task `T09` (`tasks/T09-ui-tests-app-icon-and-ipa-verification.md`), Decisions `D05`, `D06`, `D09`, Requirements `R04`, `R13`
- **Depends on:** `bro-watch-ios` `T02`–`T08` merged on `origin/main` (`c76a7e0`)

## Goal
Harden and polish `bro-watch-ios` for v0.1.0 Release readiness by eliminating compiler warnings, expanding deterministic offline UI test coverage across all User and Admin journeys, installing the production 1024×1024 Ocean Teal App Icon, capturing 6 Dark Mode and 6 Light Mode Simulator screenshots, publishing the full Bro Apps–style `README.md`, and verifying the unsigned Release `.ipa`, Release binary symbol stripping, and SideStore `--dry-run` publishing pipeline.

## Acceptance criteria

- [ ] **Zero compiler and asset-catalog warnings (`R13`):**
  - Fix the optional string interpolation warning at `src/App/Pages/Admin/UserCreditsSheet.swift:417` so setting a daily allowance override formats the unwrapped integer (`"Daily allowance override set to \(overrideValue)."`) without `"Optional(...)"`.
  - Both Simulator test builds (`./scripts/check.sh`) and Release `iphoneos` builds (`./scripts/build-ipa.sh`) complete with zero Swift compiler warnings and zero `actool` warnings.
- [ ] **Deterministic offline `#if DEBUG` mock harness & comprehensive `BroWatchUITests` (`R13`):**
  - Extend `src/App/Core/Networking/DebugMockTransport.swift` (`#if DEBUG`) and `ArtworkImageCache.shared` (strictly `#if DEBUG` when `BRO_WATCH_UI_MOCK_SCENARIO` is set) so UI tests run completely offline without external network requests, serving deterministic generated poster/backdrop artwork PNGs alongside mock REST & SSE responses.
  - `tests/BroWatchUITests/BroWatchUITests.swift` covers all shipped User and Admin journeys:
    - **Server Connect & Auth:** Invalid URL inline error (`connect.errorBanner`), valid URL -> Login wrong-password error (`login.errorBanner`) -> valid Login, and first-run Setup (`scenario == "setup"` verifying password-mismatch error and setup completion into the Admin 4-tab shell).
    - **User Journey (3-tab shell):** Discover shelves, Series Title Detail (Jellyfin availability banner & Season 00 Specials), Catalog Customize save, `.searchable` persistence across navigation, Movie Title Detail, Create Request, Requests list/detail & **Cancel** pending request, Notification Inbox single read, Credits History, Account email targets (add & delete, admin-alerts toggle absent), Light/Dark appearance switch, and Sign Out.
    - **Admin Journey (4-tab shell):** Notification Inbox deep-link (`notifications.row.101`) -> Request Detail -> Fulfill Externally, Requests filter (`partial_failed`) -> Reopen declined episode, **Decline** a pending request via `DeclineRequestSheet`; Downloads Active Pause/Resume & History **Retry** (`#602`) + Delete (`#603`), Direct Download (`TitleDetailView` -> `SourcePickerSheet` -> `FolderBrowserSheet` subfolder creation & confirm), and Fulfill with Download; Admin Hub -> Users create & **User Credits** adjust + daily allowance override (verifying formatted non-optional feedback), **all 5 Server Settings sub-pages** (`Stream Addon` Test Manifest, `Jellyfin`, `Downloader`, `Credits`, `Notifications & Email`), and Outbox Dead filter + Retry (`#201`).
  - Release binary symbol check confirms `#if DEBUG` mock harness compiles completely out of Release builds: running `nm` and `strings` against the built Release executable (`.../Release-iphoneos/bro-watch.app/bro-watch`) returns zero matches for `DebugMockURLProtocol`, `DebugMockTransport`, and `BRO_WATCH_UI_MOCK_SCENARIO`.
- [ ] **Production 1024×1024 Ocean Teal App Icon (`R04`, `R13`, `D05`):**
  - `src/App/Resources/Assets.xcassets/AppIcon.appiconset/bro-watch.png` is replaced with the crisp opaque 1024×1024 Ocean Teal `bro-watch` icon from `/Users/user/Documents/bro-watch/docs/assets/bro-watch.png` (`sips` verifies `pixelWidth: 1024`, `pixelHeight: 1024`, `hasAlpha: no`, `format: png`).
  - `AppIcon.appiconset/Contents.json` references `bro-watch.png` cleanly and compiles into the Release `.app` with zero `actool` warnings.
- [ ] **Dark & Light Mode Simulator Screenshots (`docs/screenshots/`) (`R13`, `D05`):**
  - Twelve verified portrait iPhone screenshots exist in `docs/screenshots/`:
    - Dark Mode: `dark-discover.png`, `dark-title.png`, `dark-requests.png`, `dark-downloads.png`, `dark-settings.png`, `dark-connect.png`
    - Light Mode: `light-discover.png`, `light-title.png`, `light-requests.png`, `light-downloads.png`, `light-settings.png`, `light-connect.png`
  - All 12 PNGs are captured cleanly from iOS Simulator (via an opt-in capture path gated by `BRO_WATCH_SCREENSHOT_DIR` that is skipped during normal `./scripts/check.sh` runs), have matching iPhone portrait dimensions, are non-blank, and are visually inspected to confirm clean Ocean Teal Light & Dark rendering without loading spinners or obstructing keyboards.
- [ ] **Bro Apps–style `README.md` (`R13`, `D05`, `D09`):**
  - Matches `/Users/user/Documents/bro-scanner/README.md` and `/Users/user/Documents/bro-finance/README.md`:
    - Centered `<h1>` with `180px` App Icon (`src/App/Resources/Assets.xcassets/AppIcon.appiconset/bro-watch.png`), app name `bro-watch`, centered `<h4>` tagline, centered anchor navigation (`Key Features • Screenshots • Download • Documentation • Contributing • Credits`).
    - Centered shields.io badges (`SideStore: Bro Apps Repo` in `#0891B2`, `iOS 26+`, `Swift 6.0`, `Companion to bro-watch`).
    - `## Key Features` summarizing all shipped User and Admin capabilities (Server Connect + sliding Bearer sessions, Discover/Search/Customize, Title Detail & Jellyfin availability, Requests & Credits, Notifications Inbox & Email Targets, Live SSE Downloads & Source Picker/Folder Browser, Admin Users/Settings/Outbox, Ocean Teal Bro Apps theme).
    - `## Screenshots` with `<details open><summary>Dark Mode</summary>` (3×2 table) and `<details><summary>Light Mode</summary>` (3×2 table) referencing all 12 `docs/screenshots/{dark,light}-*.png` files.
    - `## Download` with SideStore / AltStore source URL (`https://raw.githubusercontent.com/LTY526/bro-apps-repo/main/source.json`), Build from Source (`xcodegen generate`, Xcode, `./scripts/build-ipa.sh`), and `[!NOTE]` stating that `bro-watch-ios` connects to a self-hosted `bro-watch` server with mobile API support (`T01`).
    - `## Documentation` table linking all ADRs `0001`–`0008` in `docs/decisions/` and `docs/specs/`, with every relative link verified to exist on disk.
    - `## How to Contribute` (referencing `./scripts/check.sh`) and `## Credits`.
- [ ] **Full Release `.ipa` & SideStore `--dry-run` Verification (`R04`, `R13`):**
  - `xcodegen generate && git diff --exit-code bro-watch.xcodeproj` exits `0`.
  - `./scripts/check.sh` runs both `BroWatchTests` and `BroWatchUITests` on an iOS 26+ iPhone Simulator and exits `0` with zero failures and zero warnings.
  - `./scripts/build-ipa.sh` exits `0` and produces `dist/bro-watch-0.1.0-unsigned.ipa` (with `dist/` remaining untracked/gitignored), verified for:
    - `CFBundleIdentifier == local.bro-watch.ios`
    - `MinimumOSVersion == 26.0`
    - `UIDeviceFamily == [1]`
    - Zero embedded entitlements / provisioning profiles inside `Payload/bro-watch.app`
    - Zero `DebugMockURLProtocol` / `DebugMockTransport` / `BRO_WATCH_UI_MOCK_SCENARIO` symbols or strings in `Payload/bro-watch.app/bro-watch`
  - `./scripts/publish-sidestore.sh dist/bro-watch-0.1.0-unsigned.ipa "Initial v0.1.0 release" --dry-run` exits `0`, and `/Users/user/Documents/bro-apps-repo` remains completely unmodified (`git status --short` empty).
  - Temporary `/tmp/bro-watch-*-build` directories are removed after verification.
- [ ] **Tracked pre-`T10` physical-iPhone smoke checklist (explicitly deferred human/device gate):**
  - Per the unattended execution policy through `T09`, the physical-iPhone smoke test against the user's live `bro-watch` server running `T01` is explicitly deferred as the required human gate prior to `T10` (SideStore live release). The PR description and final report include the actionable physical-iPhone smoke checklist covering:
    1. Sideload `dist/bro-watch-0.1.0-unsigned.ipa` via SideStore onto a physical iPhone (rebuilt cleanly via `./scripts/build-ipa.sh`).
    2. Connect over LAN / Tailscale to the live `bro-watch` server (with `T01` deployed), confirming iOS Local Network permission prompt and `/api/info` validation.
    3. Verify Login (Bearer 90d session persistence across app restart), Discover shelves & Search, Title Detail & Jellyfin availability, Create Request & Credits update, Notification Inbox & Email Targets, Admin Source Picker + Folder Browser + live SSE Download progress, and Server Settings / Outbox.

## Scope-out
- Publishing to `LTY526/bro-apps-repo`, modifying `source.json` or `bro-apps-repo/README.md`, or running `./scripts/publish-sidestore.sh` without `--dry-run` (`T10`).
- Deploying `bro-watch` Docker containers or modifying `/Users/user/Documents/bro-watch`.
- Committing built `.ipa` binaries (`dist/`) into git.
- Executing the physical-iPhone live-server smoke test during unattended `T09` execution (tracked as the explicit human gate before `T10`).
