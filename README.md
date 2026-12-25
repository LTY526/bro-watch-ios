<h1 align="center">
  <br>
  <a href="https://github.com/LTY526/bro-watch-ios">
    <img src="src/App/Resources/Assets.xcassets/AppIcon.appiconset/bro-watch.png" alt="bro-watch" width="180">
  </a>
  <br>
  bro-watch
  <br>
</h1>

<h4 align="center">A native iOS client for self-hosted <a href="https://github.com/LTY526/bro-watch" target="_blank">bro-watch</a> servers with full User &amp; Admin parity, built natively with <a href="https://developer.apple.com/xcode/swiftui/" target="_blank">SwiftUI</a>.</h4>

<p align="center">
  <a href="#key-features">Key Features</a> •
  <a href="#screenshots">Screenshots</a> •
  <a href="#download">Download</a> •
  <a href="#documentation">Documentation</a> •
  <a href="#how-to-contribute">Contributing</a> •
  <a href="#credits">Credits</a>
</p>

<div align="center">

  [![SideStore](https://img.shields.io/badge/SideStore-Bro%20Apps%20Repo-0891B2?logo=apple&logoColor=white)](https://github.com/LTY526/bro-apps-repo)
  [![Platform](https://img.shields.io/badge/iOS-26%2B-0891B2?logo=apple&logoColor=white)](https://developer.apple.com/ios/)
  [![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org)
  [![Companion](https://img.shields.io/badge/Companion-bro--watch-0E4F66)](https://github.com/LTY526/bro-watch)

</div>

## Key Features

* **Multi-server connect & sliding Bearer sessions** – Validate self-hosted `bro-watch` instances over LAN, Tailscale, or HTTPS via `/api/info`, persist 90-day sliding mobile Bearer tokens securely in iOS Keychain per server profile, handle initial first-run admin setup, and recover cleanly from offline launches without clearing credentials
* **Discover, search & personalized shelves** – Browse customizable movie and series shelves with LRU-cached poster & backdrop artwork, toggle/reorder catalogs in **Customize**, and search across movies and TV with preserved query state across navigation
* **Title detail & Jellyfin library availability** – Inspect ratings, genres, cast/crew, Season 00 Specials, and live Jellyfin library availability banners (`In Library` / `Partially Available`) before submitting movie or multi-episode requests
* **Requests, timelines & credit ledger** – Track requests with status filters, overlap alerts, and detailed episode timelines; standard users can create and cancel pending requests while monitoring daily credit balance and refill countdowns, and admins can fulfill externally, decline with reasons, or reopen declined items with optimistic-locking (`expectedVersion`) & `Idempotency-Key` safety
* **Live SSE downloads, source picker & folder browser** – Monitor active `aria2c` transfers from any tab via the live **Downloads** badge, real-time speed/ETA/progress updates, pause/resume/cancel controls, and paginated history retry/delete; pick parsed AIOStreams sources with resolution/codec/HDR/audio/cached badges, run the multi-episode **Batch Season Matcher**, and browse/create remote folders with live Jellyfin & smart-naming path previews
* **Notifications inbox & email targets** – Stay updated with a global unread badge, paginated notification inbox with one-tap request deep-linking and mark-read/mark-all actions, plus self-service personal email notification targets
* **Full Admin hub** – Manage users and per-user credit adjustments/daily allowance overrides, configure all five **Server Settings** areas (`Stream Addon`, `Jellyfin`, `Downloader`, `Credits`, `Notifications & Email`) with write-only secret handling and live connection tests, and inspect or retry dead **Outbox** jobs
* **Bro Apps Ocean Teal design system** – Native iOS 26 SwiftUI editorial cards (`24pt` continuous corners), `15pt` controls, `.rounded` typography, tinted slate Light/Dark surfaces (`Paper` & `Card`), Ocean Teal (`#0891B2` / `#22D3EE`) accents, subtle haptics, and zero paid entitlements so free SideStore signing works out of the box

## Screenshots

<details open>
  <summary>Dark Mode</summary>
  <br>
  <table>
    <tr>
      <td align="center"><img src="docs/screenshots/dark-discover.png" alt="Discover (Dark)" width="220"><br><sub>Discover</sub></td>
      <td align="center"><img src="docs/screenshots/dark-title.png" alt="Title Detail (Dark)" width="220"><br><sub>Title Detail</sub></td>
      <td align="center"><img src="docs/screenshots/dark-requests.png" alt="Requests (Dark)" width="220"><br><sub>Requests</sub></td>
    </tr>
    <tr>
      <td align="center"><img src="docs/screenshots/dark-downloads.png" alt="Live Downloads (Dark)" width="220"><br><sub>Live Downloads</sub></td>
      <td align="center"><img src="docs/screenshots/dark-settings.png" alt="Server Settings (Dark)" width="220"><br><sub>Server Settings</sub></td>
      <td align="center"><img src="docs/screenshots/dark-connect.png" alt="Server Connect (Dark)" width="220"><br><sub>Server Connect</sub></td>
    </tr>
  </table>
</details>

<details>
  <summary>Light Mode</summary>
  <br>
  <table>
    <tr>
      <td align="center"><img src="docs/screenshots/light-discover.png" alt="Discover (Light)" width="220"><br><sub>Discover</sub></td>
      <td align="center"><img src="docs/screenshots/light-title.png" alt="Title Detail (Light)" width="220"><br><sub>Title Detail</sub></td>
      <td align="center"><img src="docs/screenshots/light-requests.png" alt="Requests (Light)" width="220"><br><sub>Requests</sub></td>
    </tr>
    <tr>
      <td align="center"><img src="docs/screenshots/light-downloads.png" alt="Live Downloads (Light)" width="220"><br><sub>Live Downloads</sub></td>
      <td align="center"><img src="docs/screenshots/light-settings.png" alt="Server Settings (Light)" width="220"><br><sub>Server Settings</sub></td>
      <td align="center"><img src="docs/screenshots/light-connect.png" alt="Server Connect (Light)" width="220"><br><sub>Server Connect</sub></td>
    </tr>
  </table>
</details>

## Download

### SideStore / AltStore (Recommended)

Add the **Bro Apps** source URL in **SideStore → Sources → `+`** (or **AltStore → Browse → Sources → `+`**):

```text
https://raw.githubusercontent.com/LTY526/bro-apps-repo/main/source.json
```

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

> [!NOTE]
> `bro-watch-ios` is a native client for a self-hosted [bro-watch](https://github.com/LTY526/bro-watch) server with mobile API support (`/api/info` and Bearer sliding sessions introduced in `T01`). Connect over your local network, Tailscale, or an HTTPS reverse proxy.

## Documentation

| Document | Description |
| --- | --- |
| [ADR 0001 — Repo & Design System Bootstrap](docs/decisions/0001-repo-and-design-system-bootstrap.md) | Sibling repo layout, XcodeGen manifest, ATS/local-network policy, scripts, and Ocean Teal design system |
| [ADR 0002 — API Client, Keychain & Server Connect](docs/decisions/0002-api-client-keychain-and-server-connect.md) | Cookieless Bearer API client, Keychain token store, URL normalization, and Server Connect / Setup / Login flow |
| [ADR 0003 — SSE Live Store & Global Chrome](docs/decisions/0003-sse-live-store-and-user-chrome.md) | Dedicated SSE client, pluggable `LiveSessionStore`, Notification Inbox, Credit History, and Account views |
| [ADR 0004 — Discover, Search & Title Detail](docs/decisions/0004-discover-search-title-and-request-creation.md) | Discover shelves, `.searchable` persistence, LRU artwork caching, Title Detail, and Request creation |
| [ADR 0005 — Requests List, Timeline & Admin Actions](docs/decisions/0005-requests-list-timeline-and-admin-actions.md) | Requests list, status filters, detail timeline, overlap warnings, and cancel/external/decline/reopen flows |
| [ADR 0006 — Admin Users, Settings & Outbox](docs/decisions/0006-admin-users-settings-and-outbox.md) | Admin Users, per-user credit overrides, five Server Settings areas with write-only secrets, and Outbox retry |
| [ADR 0007 — Source Picker, Folder Browser & Downloads](docs/decisions/0007-admin-source-picker-folder-browser-and-downloads.md) | AIOStreams Source Picker, Batch Season Matcher, remote Folder Browser, and live SSE Downloads tab |
| [ADR 0008 — UI Tests, App Icon & Release Verification](docs/decisions/0008-ui-tests-icon-and-release-verification.md) | Hardened offline UI test suite, production Ocean Teal App Icon, Dark/Light screenshots, README, and Release `.ipa` checks |
| [Feature Specs](docs/specs/) | Reviewed acceptance specs for every engineered milestone |

## How to Contribute

Interested in contributing? Here are a couple of ways you can help:

### 🐛 Reporting Bugs
- Check existing issues before opening a new one.
- Include your iOS version, app version, `bro-watch` server version, and clear reproduction steps.

### 🚀 Submitting Pull Requests
- Keep pull requests focused on a single feature or fix.
- Run `./scripts/check.sh` to verify both `BroWatchTests` and `BroWatchUITests` pass before opening a PR.

## Credits

bro-watch for iOS is built with:
- [SwiftUI](https://developer.apple.com/xcode/swiftui/)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- Companion to [bro-watch](https://github.com/LTY526/bro-watch)
