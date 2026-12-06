# Changelog

## 0.2.0 — M2 contacts and presence

### Added

- Contact search by username prefix or exact email.
- Contact request, accept, decline, remove, block, and unblock.
- Contact snapshot with accepted, incoming, outgoing, and blocked groups.
- Live presence over Rawly WebSocket streams with Redis TTL in production and an in-memory
  implementation for tests.
- Flutter contacts page, add-contact search, and presence dots.
- Shared `LiveGateway` with authenticated `hello`, presence heartbeats, and reconnect primitives.
- Server and Flutter tests for contact flows and presence.

### Changed

- `AuthStore` starts the live gateway after authentication and disconnects it on sign-out.

## 0.1.0 — M1 identity

### Added

- Flutter register/login/logout screens with `RawStore`/`RawCommand` state.
- Ed25519 + X25519 device identity generation.
- Argon2id password-derived key backup; the server stores only the opaque blob.
- SQLCipher activation for local history, with the database key in secure storage.
- Express auth routes wrapping `raw_lib` auth: register, login, refresh, logout, me.
- Device registration, public-key storage, one-active-device revocation, and device listing.
- Rawly targets: `User:me`, `Device:register`, `Device:list`, `KeyBackup:get`,
  `KeyBackup:put`.
- Postgres readiness checks, Redis readiness checks, and `/ready`.
- Auth, identity, Rawly, SSE, and WebSocket integration tests.
- API, architecture, security, and ADR documentation.

### Changed

- The server now requires Postgres and Redis.
- The Flutter app bootstraps the device ID, secure keys, auth restore, and database before rendering.
- The home screen shows the signed-in account and can sign out.

## 0.0.0 — M0 foundation

### Added

- pnpm monorepo with `apps/server`, `apps/mobile`, and `packages/contracts`.
- Express 5 server with a tested Fetch adapter for raw_lib HTTP/SSE.
- Rawly HTTP, SSE, and WebSocket endpoints.
- Flutter app shell with `RawScope`, `RawRouter`, `RawStore`, and a custom Material 3 theme.
- Docker Compose for Postgres 16 and Redis 7.
- CI for Node and Flutter.
- `raw_lib` 2.4.1 fixes for the `ws` export and cross-bundle host detection.
