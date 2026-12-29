# Design principles

Parent: ../bro-watch/docs/design-principles.md
Last reviewed: 2026-12-29

Local principles (`DP-IOS-*`) extend the parent `bro-watch` principles for the native iOS client without weakening parent Tier 1–2 guarantees.

## Conflict priority

When two principles pull in opposite directions, resolve in this order:
1. Parent Tier 1 (`DP-01`, `DP-02`) and session/compatibility resilience (`DP-IOS-01`)
2. Parent Tier 2 (`DP-03`) and sideload-ready zero-entitlement packaging (`DP-IOS-02`)
3. Parent Tier 3 (`DP-04`)
4. Parent Tier 4 (`DP-05`) and full User/Admin parity on Bro Apps primitives (`DP-IOS-03`)

If two principles in the same tier conflict, or a proposed change requires breaking a principle outside its escape hatch, stop and escalate to the user as an explicit decision.

## Principles

### DP-IOS-01. Keep Keychain sessions safe and survive offline launches or server skew over rigid networking
- **Tradeoff:** Prefer cookieless Keychain-persisted sliding Bearer sessions that survive offline/transient errors without clearing credentials, paired with forward-safe open enums (`.unknown(String)`), defensive `decodeIfPresent`, and graceful legacy server fallback (`isLegacyFallbackMode`), over strict decoding or logout-on-network-error.
- **Why:** Home servers go offline, roam between LAN/Tailscale/HTTPS, and upgrade independently of sideloaded iOS builds; rigid decoding or wiping tokens on a transient timeout locks users out unnecessarily.
- **Except when:** The server explicitly returns `401 Unauthorized` indicating a revoked or expired session, or the user explicitly signs out / switches server profiles.
- **Anti-example:** Clearing Keychain Bearer tokens when `/api/auth/me` times out offline, failing JSON decoding when the server introduces a new provider `uiKind` or icon token, or crashing with a `404` error against a `v0.4.0` server that predates `/api/providers`.
- **Status:** active

### DP-IOS-02. Keep iOS builds sideload-ready without paid Apple entitlements
- **Tradeoff:** Prefer zero-entitlement local/HTTP capabilities and isolated Debug/Release bundle IDs (`local.bro-watch.ios.debug` / `local.bro-watch.ios`) over capabilities requiring paid Apple Developer entitlements.
- **Why:** `bro-watch-ios` is distributed via free-cert sideload alongside `bro-finance` and `bro-scanner`; paid entitlements (CloudKit, APNs push, App Groups) break unsigned sideload signing.
- **Except when:** The user explicitly adopts a paid Apple Developer account and authorizes a specific entitlement-gated capability (such as APNs push notifications).
- **Anti-example:** Adding CloudKit, Push Notifications, or App Group entitlements that break free-cert sideload signing, or sharing one bundle ID across Debug and Release builds.
- **Status:** active

### DP-IOS-03. Maintain full User and Admin parity on native iOS 26 and Bro Apps primitives over a trimmed companion
- **Tradeoff:** Prefer full User and Admin workflow parity with the Web UI—built on native iOS 26 SwiftUI and shared Bro Apps design primitives (aligning with `bro-finance` and `bro-scanner`)—over deferring Admin controls to Web-only or inventing one-off screen styles.
- **Why:** Managing requests, providers, episode mapping, downloads, users, and outbox retries from iPhone is a core reason `bro-watch-ios` exists, and converging shared UI primitives across all three Bro Apps strengthens visual consistency.
- **Except when:** An operation requires host-level container/filesystem tooling outside the HTTP API, or stock iOS controls are too oversized or rigid for dense media/admin screens (justifying a reusable shared Bro Apps primitive rather than a one-off fork).
- **Anti-example:** Dropping dynamic Provider settings, Episode Mapper, or Outbox retry from iOS because they feel desktop-oriented, hardcoding static provider screens instead of rendering server `configSchema`, or introducing bespoke card/chip styling that drifts away from the shared Bro Apps system.
- **Status:** active
