# 0002: Cookie-less Bearer API Client, Keychain Token Store, and Server Connect Flow

## Decision
Implement the `bro-watch-ios` networking, credential persistence, server onboarding, and authentication layer using:
- A dedicated cookie-less `BroWatchAPIClient` actor (`httpCookieStorage = nil`, `httpShouldSetCookies = false`, `httpCookieAcceptPolicy = .never`, `15s` standard request timeout, `8s` server-probe timeout) sending `Authorization: Bearer <token>` and optional `Idempotency-Key` headers.
- Strict `URLNormalizer` root-origin normalization (`http`/`https`, rejecting non-root paths, query strings, fragments, and embedded credentials) plus capture of the final resolved origin from `GET /api/info` (`HTTPURLResponse.url`) so `http://` -> `https://` redirects are persisted before any `POST` auth requests.
- Per-server `KeychainTokenStore` (`Security.framework`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, `kSecAttrSynchronizable = false`) with graceful `nil` fallback if a Keychain item becomes unreadable after SideStore re-signing, and an isolated in-memory store when `BRO_WATCH_TEST_STORE` is set.
- Single-URL multi-server `ServerRegistryStore` (`D04`) backed by `UserDefaults` (isolated under `BRO_WATCH_TEST_STORE`) storing `id`, `name`, normalized `baseURL`, `lastConnectedAt`, and `activeServerID`.
- Scoped `401` session invalidation that triggers **only** on authenticated endpoints returning HTTP `401` with `bro-watch`'s exact JSON error `{"error": "Authentication required"}`, explicitly excluding `/api/info`, `/api/health`, `/api/auth/status`, `/api/auth/login`, and `/api/auth/setup`, and guarding against stale responses after switching servers.
- `AuthSessionStore` with `.bootstrapping`, `.selectServer`, `.setup`, `.login`, `.offlineRetry` (preserving the Keychain token on cold-launch network/timeout/`5xx` failures), and `.authenticated(AuthUser, ServerProfile)` routing into a role-aware Ocean Teal `AppShell` (`D05`, `D10`: 3 tabs for `user`, 4 tabs for `admin`).

## Why
- **Backend contract alignment (`D03`, `bro-watch` `028459a`):** `bro-watch` `T01` added unauthenticated `GET /api/info` (`{ app: "bro-watch", version, apiVersion: 1 }`), mobile `POST /api/auth/setup` and `/api/auth/login` (`clientType: "mobile"` returning `{ user, token, expiresAt }` with `Cache-Control: no-store` and no `Set-Cookie`), and strict Bearer token extraction without cookie fallback. A cookie-less `URLSession` guarantees stray cookies can never authenticate or interfere with server switching.
- **Preventing POST 301-to-GET downgrades:** Self-hosted reverse proxies commonly redirect `http://` to `https://` with `301`/`302`. Probing `GET /api/info` first and persisting the final resolved origin guarantees `POST /api/auth/login` and `POST /api/auth/setup` go directly to the final HTTPS origin.
- **Zero accidental logouts:** Distinguishing genuine `bro-watch` session expiry (`401 { "error": "Authentication required" }` on authenticated routes) from wrong-password `401` on `/api/auth/login`, reverse-proxy HTML `401`, and offline/timeout/`5xx` cold-launch errors prevents wiping valid 90-day Keychain tokens.
- **SideStore and LAN resilience (`D04`, `D07`):** Single-URL server profiles avoid Wi-Fi SSID entitlements unavailable to free SideStore signing; `AfterFirstUnlockThisDeviceOnly` without iCloud Keychain sync avoids entitlement failures and degrades cleanly to logged-out if re-signing changes access groups.

## Alternatives considered
- **Shared `URLSession.shared` with default cookie storage** — rejected; `URLSession.shared` persists `Set-Cookie` headers across servers and violates strict Bearer-only transport (`D03`).
- **Global `401` interceptor across all requests** — rejected; wrong-password login errors (`401 { "error": "Invalid username or password" }`) and reverse-proxy auth prompts (`401` HTML) would spuriously clear stored tokens or loop navigation.
- **Multi-URL fallback lists per server profile or Wi-Fi SSID switching** — rejected (`D04`); requires paid entitlements incompatible with SideStore free signing and adds unnecessary v1 complexity.
- **Custom `URLSessionDelegate` self-signed TLS bypass toggle** — rejected (`D07`); users with private CAs install their root CA profile in iOS Settings.
- **5-tab Admin layout (`Discover`, `Requests`, `Downloads`, `Users`, `Settings`)** — rejected (`D10`); keeping 4 Admin tabs (`Discover`, `Requests`, `Downloads`, `Admin`) and 3 User tabs (`Discover`, `Requests`, `Account`) keeps the iOS 26 tab bar uncluttered.

## Consequences
- `BroWatchAPIClient`, core DTOs (`ServerInfoResponse`, `AuthUser`, `AuthStatusResponse`, `MobileAuthResponse`, `AuthUserResponse`, `OkResponse`, `PaginationMeta`, `APIErrorEnvelope`), `KeychainTokenStore`, `ServerRegistryStore`, and `AuthSessionStore` establish the shared foundation consumed by `T04`–`T08`.
- `BroWatchApp` replaces `BootstrapShellView` with the `AuthSessionStore` root router while retaining Ocean Teal `RegistryTheme.watch` and `AppearanceStore` (exposed in `AppShell` and onboarding).
- Downstream tasks (`T04`–`T08`) will replace the `AppShell` tab stub views without changing the top-level role-aware tab structure or auth/token boundaries.
