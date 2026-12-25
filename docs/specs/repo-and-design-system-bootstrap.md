# repo-and-design-system-bootstrap

Source masterplan: `/Users/user/Documents/bro-watch-ios-plan/tasks/T02-ios-repo-bootstrap-and-design-system.md` (`R04`; decisions `D02`, `D05`, `D06`, `D07`, `D09`).

## Goal
Bootstrap the `bro-watch-ios` repository with its XcodeGen project manifest, automated Simulator test and unsigned `.ipa` scripts, GitHub workflow labels, and Ocean Teal Bro Apps SwiftUI design system so feature tasks (`T03`–`T09`) can run through the `planning` -> `build` workflow.

## Acceptance criteria
- [ ] `/Users/user/Documents/bro-watch-ios` exists as a Git repository pushed to `origin/main` on public `LTY526/bro-watch-ios` with `ready`, `in-progress`, and `blocked` labels configured (`R04`).
- [ ] `xcodegen generate` produces `bro-watch.xcodeproj` targeting iOS `26.0`, Swift `6.0`, iPhone-only (`TARGETED_DEVICE_FAMILY: "1"`), `MARKETING_VERSION: "0.1.0"`, `CURRENT_PROJECT_VERSION: 1`, `local.bro-watch.ios` (Release) and `local.bro-watch.ios.debug` (Debug), zero custom entitlements, `NSAllowsArbitraryLoads = YES`, and `NSLocalNetworkUsageDescription` (`R04`).
- [ ] Ocean Teal color sets (`AccentColor`, `OceanHero`, `OceanHighlight`, `Paper`, `Card`), valid 1024x1024 placeholder `AppIcon`, and `src/App/Shared/{Theme,RegistryTheme,RegistryButtonStyle,EditorialComponents,AppearanceStore,Haptics,Formatting}.swift` compile cleanly with zero warnings and render in both light and dark modes (`R04`).
- [ ] `./scripts/check.sh` passes baseline `BroWatchTests` (including `AppearanceStore`, `Formatting`, and `Theme` tests) and `BroWatchUITests` on an iOS 26+ iPhone Simulator with exit code `0` (`R04`).
- [ ] `./scripts/build-ipa.sh` produces an unsigned Release `.ipa` with zero build errors and `CFBundleIdentifier == local.bro-watch.ios`, and `scripts/publish-sidestore.sh` targets `--tint "#0891B2"` and `--category entertainment` (`R04`).

## Scope-out
- Networking, Keychain storage, server connection screens, and `bro-watch` feature views (`T03`–`T08`).
- Final production App Icon artwork, light/dark store screenshots, and SideStore publication to `LTY526/bro-apps-repo` (`T09`, `T10`).
