# raw_lib usage

Sayin is built on `raw_lib` on both sides of the wire. This document is the
map of where the library is used, what it owns, and what stays application
code. Normal users never see these details; the app UI talks about privacy,
not protocols.

## Server

| Area | `raw_lib` entry point | Used in |
| --- | --- | --- |
| Accounts, sessions, refresh rotation | `createAuth` via `raw_lib/auth` | `apps/server/src/infrastructure/auth.ts` |
| Postgres document store | `postgres` + `createRawQl` | `apps/server/src/infrastructure/db.ts` |
| Rawly intent engine | `createRawly` | `apps/server/src/interfaces/rawly/bootstrap.ts` |
| HTTP/SSE adapters | `rawlyHandler`, `createRawlySseHandler` | `apps/server/src/interfaces/http/app.ts` |
| WebSocket transport | `createRawlyWebSocketServer` | `apps/server/src/index.ts` |
| Notification fan-out | `RawlyNotificationHub` | `apps/server/src/index.ts` |

Application code owns contact rules, key-backup policy, the ciphertext relay,
presence/typing TTLs, and media authorization. `raw_lib` owns transport,
request validation, auth sessions, and the document-store abstraction.

## Flutter

| Area | `raw_lib` entry point | Used in |
| --- | --- | --- |
| Typed HTTP + auth + refresh | `RawLibClient`, `SessionManager` | `apps/mobile/lib/features/auth/data/raw_auth_repository.dart` |
| Rawly HTTP intents | `client.rawly` | contacts, chat relay, device directory, presence |
| Presence + last seen | `Presence:watch` stream | `apps/mobile/lib/core/live/live_gateway.dart` |
| Rawly WebSocket | `RawSocketClient` | `apps/mobile/lib/core/live/live_gateway.dart` |
| Socket auth | `RawSocketConfig.auth` (`accessToken` + `deviceId`) | `apps/mobile/lib/core/live/live_gateway.dart` |
| Notifications | `subscribeNotifications`, `notificationFromEvent` | `apps/mobile/lib/core/live/live_gateway.dart` |
| Reactive state | `RawStore`, `RawValue`, `RawCommand`, `RawBuilder` | feature stores and pages |
| Routing | `RawRouter`, `RawNav`, `RawScopeProvider` | `apps/mobile/lib/app/router.dart` |
| Encrypted local storage | `RawSqliteDocumentStore` | `apps/mobile/lib/core/storage/local_database.dart` |
| Media blob exchange | `UploadClient` uploads via `RawLibHttp` | media API |

## Boundary rule

Feature UI and domain ports do not import `raw_lib`. The library is confined to
the data layer, app composition (`di.dart`, `router.dart`, `app.dart`), and core
services. This keeps the domain testable without Flutter or Rawly and makes a
future web/desktop transport swap local to the data layer.

## Local development and releases

- The server uses the published `raw_lib` npm package.
- The Flutter app depends on the published `raw_lib` package (`^2.3.0`). During local
  development, the gitignored `pubspec_overrides.yaml` points at the sibling
  checkout so upstream fixes can be tested immediately.
- Upstream findings are tracked privately in `docs/internal/` until they are
  fixed and have regression tests.
- Every `raw_lib` update is reflected in the README, this file, and the
  changelog.

See also [`architecture.md`](architecture.md) and
[`security.md`](security.md).
