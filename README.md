# Sayin

**End-to-end encrypted, local-first chat.** Flutter on iOS and Android, Node + Express on the
server, and [`raw_lib`](https://www.npmjs.com/package/raw_lib) on both sides.

> Status: **M7 complete — v1 hardening**. E2EE text, encrypted photos, videos, and voice messages,
> per-device double ratchet, local SQLCipher history, the Redis ciphertext queue, receipts, typing,
> safety numbers, realtime notifications, presence/last seen, profile photos, notes-to-self, chat
> locks, and privacy switches are in place. Background push and group chats remain future work.

## Why this project

- **Private by construction.** The server stores accounts, contacts, devices, and public keys. Chat
  messages and chat history stay on the device. The server only relays opaque ciphertext.
- **Local-first.** SQLCipher-backed history is the source of truth. The UI reads from local reactive
  queries; the network is a sync/relay concern.
- **One protocol, many transports.** The same Rawly intents run over HTTP, WebSocket, SSE, and raw
  TCP. Sayin exercises the whole `raw_lib` surface.
- **Clean architecture.** Dart domain code has no `raw_lib`, Flutter, or HTTP imports; Node domain
  code has no Express, Postgres, Redis, or `raw_lib` imports.

## Architecture

```text
┌──────────────────────── Flutter app ────────────────────────┐
│ presentation  RawStore / RawValue / RawCommand / RawBuilder │
│      │                                                       │
│ application   use cases                                      │
│      │                                                       │
│ domain        entities + repository ports (pure Dart)        │
│      ▲                                                       │
│ data          raw_lib client, SQLCipher store, crypto        │
└──────┼───────────────────────────────────────────────────────┘
       │  TLS + Rawly HTTP / WebSocket / SSE
┌──────▼──────────────── Node server ──────────────────────────┐
│ interfaces    Express auth, Rawly intents, WebSocket          │
│ application   register, connect, relay, presence              │
│ domain        account, device, contact, envelope              │
│ infrastructure raw_lib auth/DB, Postgres, Redis, crypto      │
└───────────────────────────────────────────────────────────────┘
```

```text
apps/
  server/    Express 5 + raw_lib + Postgres + Redis
  mobile/    Flutter + raw_lib + SQLCipher
packages/
  contracts/ versioned wire types, Rawly targets, envelope schema
docs/
  architecture.md
  security.md
  raw-lib-usage.md
  adr/
```

## Quick start

Requirements: Node 24+, pnpm 11+, Flutter 3.50+, Docker.

```bash
cp .env.example .env
make install
make db-up                 # Postgres + Redis (Docker Compose)
# or: pnpm db:local        # native Postgres on macOS, Linux, or Windows
make dev                   # http://127.0.0.1:3000
```

The server requires Postgres and Redis. `make db-up` uses Docker Compose. If the Compose plugin is
unavailable, start Postgres and Redis locally and create the role/database once:

```bash
# macOS (Homebrew)
brew services start postgresql@17
brew services start redis
pnpm db:local

# Linux: start your Postgres/Redis services, then
sudo -u postgres ./scripts/setup-local-db.sh

# Windows (PowerShell; psql must be on PATH)
pnpm db:local
```

To run the full stack in Docker (including the media volume):

```bash
docker compose up -d --build
```

Media blobs are stored in the named `sayin-media` volume at `/data/media`, so
they survive container rebuilds.

`make db-local` (or `pnpm db:local`) is idempotent and works on macOS, Linux, and Windows. The
dispatcher uses bash on macOS/Linux and PowerShell on Windows. Its defaults match `.env` and Docker
Compose; override them with `POSTGRES_USER`, `POSTGRES_PASSWORD`, and `POSTGRES_DB` if needed.

- Linux with peer auth: `sudo -u postgres ./scripts/setup-local-db.sh`
- Windows: ensure `psql` is on `PATH`; if needed set `PGUSER`/`PGPASSWORD` for the admin account.
- Docker available: `make db-up` remains the preferred path.

Run the app:

```bash
cd apps/mobile
flutter run --dart-define=SAYIN_API_URL=http://10.0.2.2:3000   # Android emulator
flutter run --dart-define=SAYIN_API_URL=http://127.0.0.1:3000  # iOS simulator
```

Register on the login screen. The client generates an Ed25519 + X25519 identity, seals it with an
Argon2id-derived backup key, registers the device, and opens the SQLCipher database. The home screen
lists local conversations and shows a Live/Offline socket pill; messages sync on notifications,
socket reconnect, and app resume. The server also mounts a Rawly WebSocket endpoint at `/rawly/ws`.

## Tests

```bash
pnpm --filter @sayin/server test
pnpm --filter @sayin/server lint
pnpm --filter @sayin/server typecheck
pnpm --filter @sayin/server build

cd apps/mobile
flutter analyze --fatal-infos
flutter test
```

CI runs both stacks and builds a debug Android APK.

## Security model (summary)

- TLS in transit, plus E2EE for message content.
- Ed25519 identity keys and X25519 key agreement; AES-256-GCM message payloads.
- Private keys sealed with an Argon2id-derived key and backed up as an opaque server blob.
- SQLCipher for local history; the database key lives in platform secure storage.
- The server never persists plaintext messages or chat history; Redis holds ciphertext only with a
  TTL for offline delivery.
- Chat media is encrypted on-device before upload; the server stores opaque blobs. Profile photos are
  access-controlled to accepted contacts but are not end-to-end encrypted in v1.
- Each message wrap advances a per-device double ratchet, so old wraps are not recoverable from
  current chain state. See [`docs/adr/0006-double-ratchet.md`](docs/adr/0006-double-ratchet.md).
- One active device in v1. A new device restores the identity from the encrypted backup but starts
  with empty local history.
- Metadata is visible to the server: account identifiers, contact graph, devices, timestamps, and
  ciphertext sizes. Sealed sender is not in v1.

See [`docs/security.md`](docs/security.md) for the full model and limitations, and
[`docs/api.md`](docs/api.md) for the current auth and Rawly surface.

## Roadmap

| Milestone | Scope |
| --- | --- |
| **M0** | Monorepo, Express/Rawly adapter, Postgres/Redis, Flutter shell, theme, CI |
| **M1** | Register/login, device keys, encrypted key backup, SQLCipher open |
| **M2** | Contact search/request/accept/block, presence |
| **M3** | E2EE envelope, known-answer vectors, local message store |
| **M4** | Redis relay queue, pending/ack, receipts, reconnect |
| **M5** | Chat list, conversation, typing, read state, settings, safety numbers |
| **M6** | Realtime notifications, encrypted media, profile photos, privacy UI |
| **M7** | Double ratchet, discovery fixes, notes-to-self, responsive UI, Docker media |
| **M8** | Push/background delivery, group chats, threat model, benchmarks |

## `raw_lib` notes

The mobile app depends on the published `raw_lib` package (`^2.3.0`); local development uses the
gitignored `pubspec_overrides.yaml` to point at the sibling checkout. The server uses the published
npm `raw_lib` package. This keeps CI reproducible while letting us test fixes immediately.

See [`docs/raw-lib-usage.md`](docs/raw-lib-usage.md) for the full map of server and Flutter
integration points, and for the boundary rule that keeps `raw_lib` out of feature UI and domain
code.

Engineering findings from exercising `raw_lib` are kept in a private, gitignored log
(`docs/internal/`). They will be turned into upstream fixes and regression tests without being
published with the app.

## License

MIT. See [`LICENSE`](LICENSE).
