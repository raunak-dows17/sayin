# API

Base URL: `http://127.0.0.1:3000` (configurable with `SAYIN_API_URL` in Flutter).

## Auth

All auth responses use the `raw_lib` shape:

```json
{
  "user": { "id": "...", "email": "...", "username": "...", "roles": [] },
  "session": { "id": "...", "createdAt": "...", "expiresAt": "..." },
  "accessToken": "...",
  "refreshToken": "...",
  "accessExpiresAt": "..."
}
```

| Method | Path | Body |
| --- | --- | --- |
| POST | `/api/auth/register` | `{ email, username, password, displayName?, device?, keyBackup? }` |
| POST | `/api/auth/login` | `{ identifier, password }` — identifier is email or username |
| POST | `/api/auth/refresh` | `{ refreshToken }` |
| POST | `/api/auth/logout` | `{ refreshToken }` |
| GET | `/api/auth/me` | bearer token; returns `{ user, session }` |

A device sends `x-device-id` on every request. The id is generated once per
install and stored in secure storage.

## Rawly

`POST /api/rawly` accepts `{ "intents": [...] }` and returns a snapshot.

| Target | Kind | Purpose |
| --- | --- | --- |
| `System:ping` | read | liveness through Rawly |
| `System:ticks` | stream | SSE/WebSocket smoke target |
| `User:me` | read | account, profile, devices, key-backup flag |
| `Device:list` | read | active device |
| `Device:register` | action | upsert public device keys and key backup |
| `KeyBackup:get` | read | fetch the opaque encrypted key backup |
| `KeyBackup:put` | action | replace the encrypted key backup |
| `User:search` | read | search by username prefix or exact email |
| `Contact:list` | read | accepted/incoming/outgoing/blocked contacts |
| `Contact:request` | action | request by `userId`, `username`, or `email` |
| `Contact:accept` | action | accept an incoming request |
| `Contact:decline` | action | decline an incoming request |
| `Contact:remove` | action | remove an accepted contact |
| `Block:add` / `Block:remove` | action | block or unblock a user |
| `Presence:set` | action | heartbeat with `ttlSeconds` |
| `Presence:watch` | stream | online accepted contacts |

## Streaming

- WebSocket: `ws://127.0.0.1:3000/rawly/ws`
- SSE: `GET /api/rawly/stream?intents=<url-encoded JSON>` or `?channels=...`
- The WebSocket speaks the raw_lib wire protocol: `hello`, `query`,
  `subscribe`, `unsubscribe`, `ack`, `ping`, `pong`.

## Errors

```json
{ "error": { "code": "UNAUTHORIZED", "message": "Sign in to continue" } }
```

Generic server errors are redacted. Application-authored `RawLibError`
messages are returned as-is.

## Storage boundaries

- Postgres: users, sessions, profiles, devices, public keys, encrypted key
  backups.
- Redis: not used by identity endpoints yet; reserved for presence and the
  ciphertext relay.
- No chats or messages are stored server-side.
