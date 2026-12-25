# 0001: Repository, XcodeGen Toolchain & Ocean Teal Design System Bootstrap

## Decision
Initialize `/Users/user/Documents/bro-watch-ios` as a public GitHub repository (`LTY526/bro-watch-ios`) on `main` using XcodeGen (`project.yml`), Bro Apps automation scripts (`scripts/check.sh`, `scripts/build-ipa.sh`, `scripts/publish-sidestore.sh`), GitHub issue workflow labels (`ready`, `in-progress`, `blocked`), zero custom entitlements, ATS `NSAllowsArbitraryLoads = YES` with `NSLocalNetworkUsageDescription`, and the Bro Apps **Ocean Teal** SwiftUI design system (`Assets.xcassets` + `src/App/Shared/`).

## Why
- **Sibling repository (`D02`, `D09`):** Matching `bro-scanner` and `bro-finance` keeps the native SwiftUI project isolated from the Bun/Angular server in `bro-watch` and lets `bro-apps-repo/source.json` reference raw repository screenshots directly once published.
- **SideStore compatibility (`D07`):** Keeping entitlements empty ensures free Apple ID SideStore signing works cleanly. Enabling `NSAllowsArbitraryLoads` and declaring `NSLocalNetworkUsageDescription` supports both local LAN HTTP and Tailscale `100.64.x.x` HTTP endpoints alongside standard HTTPS reverse proxies without introducing custom self-signed TLS bypasses.
- **Ocean Teal visual parity (`D05`):** Reusing `RegistryTheme`, `RegistryButtonStyle`, `EditorialComponents`, `AppearanceStore`, and `Haptics` from `bro-scanner` (`controlRadius: 15`, `cardRadius: 24`, `.rounded`) with `bro-watch`'s Ocean Teal accent (`#0891B2` light / `#22D3EE` dark) and tinted slate surfaces (`Paper` / `Card`) gives the app immediate Bro Apps suite consistency.
- **Repeatable engineering loop (`D06`):** Establishing `docs/decisions/`, `docs/specs/`, GitHub workflow labels, and `./scripts/check.sh` enables PR-driven `planning` -> `build` execution for `T03`–`T09`.

## Alternatives considered
- **Subdirectory `ios/` inside `bro-watch`** — rejected (`D02`); couples server and iOS release lifecycles and diverges from `bro-finance` / `bro-scanner`.
- **`NSAllowsLocalNetworking = YES` without `NSAllowsArbitraryLoads`** — rejected (`D07`); blocks Tailscale `100.64.x.x` plain HTTP endpoints.
- **Custom in-app self-signed TLS bypass** — rejected (`D07`); avoids custom `URLSessionDelegate` security surface in v1 (users with private CAs install their root CA profile in iOS Settings).
- **Private GitHub repository** — rejected (`D09`); matches public `LTY526/bro-watch`, `LTY526/bro-scanner`, and `LTY526/bro-apps-repo`.

## Consequences
- `LTY526/bro-watch-ios` is public on GitHub; build artifacts (`dist/`, `.build/`, `DerivedData/`) remain excluded via `.gitignore`.
- `bro-watch.xcodeproj` is generated from `project.yml` targeting Swift `6.0`, iOS `26.0`, iPhone-only (`TARGETED_DEVICE_FAMILY: "1"`), `local.bro-watch.ios` (Release), and `local.bro-watch.ios.debug` (Debug).
- A valid opaque `1024x1024` Ocean Teal placeholder `AppIcon` keeps `actool` warning-free until final artwork replaces it in `T09`.
- Subsequent tasks (`T03`–`T09`) build directly on `RegistryTheme.watch`, `EditorialComponents`, `AppearanceStore`, `AppHaptics`, `WatchFormatting`, and `./scripts/check.sh`.
