<h1 align="center">
  <br>
  <a href="https://github.com/LTY526/bro-watch-ios">
    <img src="src/App/Resources/Assets.xcassets/AppIcon.appiconset/bro-watch.png" alt="bro-watch" width="180">
  </a>
  <br>
  bro-watch
  <br>
</h1>

<h4 align="center">A native iOS client for self-hosted <a href="https://github.com/LTY526/bro-watch" target="_blank">bro-watch</a> servers, built natively with <a href="https://developer.apple.com/xcode/swiftui/" target="_blank">SwiftUI</a>.</h4>

<p align="center">
  <a href="#key-features">Key Features</a> •
  <a href="#download">Download</a> •
  <a href="#documentation">Documentation</a> •
  <a href="#how-to-contribute">Contributing</a> •
  <a href="#credits">Credits</a>
</p>

<div align="center">

  [![Platform](https://img.shields.io/badge/iOS-26%2B-0891B2?logo=apple&logoColor=white)](https://developer.apple.com/ios/)
  [![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org)
  [![Design System](https://img.shields.io/badge/Theme-Ocean%20Teal-0891B2)](docs/decisions/0001-repo-and-design-system-bootstrap.md)

</div>

> [!NOTE]
> This repository is currently at its **v0.1.0 bootstrap milestone** (XcodeGen project, automated Simulator test harness, unsigned `.ipa` build scripts, and Ocean Teal Bro Apps design system). Feature modules, final artwork, screenshots, and SideStore distribution land in subsequent milestones (`T03`–`T10`).

## Key Features

* **Bro Apps Ocean Teal design system** – Native SwiftUI editorial cards (`24pt` continuous corners), `15pt` controls, `.rounded` typography, tinted slate Light/Dark surfaces (`Paper` & `Card`), and Ocean Teal (`#0891B2` / `#22D3EE`) accents with `System` / `Light` / `Dark` persistence
* **Self-hosted LAN & Tailscale ready** – Configured for local-network discovery (`NSLocalNetworkUsageDescription`) and HTTP/HTTPS self-hosted `bro-watch` endpoints (`NSAllowsArbitraryLoads`) with zero custom paid entitlements so free SideStore signing works out of the box
* **Deterministic toolchain & test harness** – Single-command iOS Simulator verification (`./scripts/check.sh`) running `BroWatchTests` and `BroWatchUITests`, plus unsigned `.ipa` packaging (`./scripts/build-ipa.sh`) and SideStore publisher integration (`./scripts/publish-sidestore.sh`)

## Download

### Build from Source

Regenerate the Xcode project if needed (`xcodegen generate`), open `bro-watch.xcodeproj` in Xcode (Swift 6.0+ / iOS 26 SDK+), select your development team under **Signing & Capabilities**, and press **Run**.

Run the unit and UI test suite on an iOS 26+ iPhone Simulator:

```bash
xcodegen generate
./scripts/check.sh
```

Build an unsigned Release `.ipa` locally:

```bash
./scripts/build-ipa.sh
```

SideStore distribution via the **Bro Apps** source (`LTY526/bro-apps-repo`) will be published once the v1 feature set is complete.

## Documentation

| Document | Description |
| --- | --- |
| [ADR 0001 — Repo & Design System Bootstrap](docs/decisions/0001-repo-and-design-system-bootstrap.md) | Sibling repo layout, XcodeGen manifest, ATS/local-network policy, scripts, and Ocean Teal design system |
| [Spec — Repo & Design System Bootstrap](docs/specs/repo-and-design-system-bootstrap.md) | Acceptance criteria and scope boundaries for the bootstrap milestone |
| [Feature Specs](docs/specs/) | Reviewed acceptance specs for every engineered milestone |

## How to Contribute

### Reporting Bugs
- Check existing issues before opening a new one.
- Include your iOS version, app version, and clear reproduction steps.

### Submitting Pull Requests
- Keep pull requests focused on a single feature or fix.
- Run `./scripts/check.sh` to verify both `BroWatchTests` and `BroWatchUITests` pass before opening a PR.

## Credits

bro-watch for iOS is built with:
- [SwiftUI](https://developer.apple.com/xcode/swiftui/)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- Companion to [bro-watch](https://github.com/LTY526/bro-watch)
