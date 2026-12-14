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
| POST | `/api/auth/logout` | `{ refreshToken }` — server-side revocation; the app has no sign-out |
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
| `Device:public` | read | active public keys of an accepted contact |
| `Device:register` | action | upsert public device keys and key backup |
| `KeyBackup:get` | read | fetch the opaque encrypted key backup |
| `KeyBackup:put` | action | replace the encrypted key backup |
| `Profile:update` | action | update `displayName` and/or `avatarMediaId` |
| `User:search` | read | case-insensitive match across username, email, and display name |
| `Contact:list` | read | accepted/incoming/outgoing/blocked contacts |
| `Contact:request` | action | request by `userId`, `username`, or `email` |
| `Contact:accept` | action | accept an incoming request |
| `Contact:decline` | action | decline an incoming request |
| `Contact:remove` | action | remove an accepted contact |
| `Block:add` / `Block:remove` | action | block or unblock a user |
| `Presence:set` | action | heartbeat with `ttlSeconds`; first beat announces online to accepted contacts |
| `Presence:watch` | stream | online accepted contacts and last-seen timestamps; pushes plus a slow poll |
| `Relay:send` | action | queue one opaque envelope for an accepted contact |
| `Relay:pending` | read | fetch queued envelopes plus quarantined ones to ack |
| `Relay:ack` | action | remove delivered envelope ids from the queue |
| `Relay:receipt` | action | queue a delivered/read receipt for a contact |
| `Relay:receipts` | read | fetch queued receipts for this user |
| `Relay:receiptAck` | action | remove applied receipt ids |
| `Relay:typing` | action | set or clear typing for an accepted contact |
| `Relay:typingStatus` | read | whether a contact is currently typing |

### Message intents

```json
{ "target": "Device:public", "kind": "read", "input": { "userId": "<contact>" } }
{ "target": "Relay:send", "kind": "action",
  "input": { "toUserId": "<contact>", "envelope": { "v": 1 } } }
{ "target": "Relay:pending", "kind": "read", "input": { "limit": 50 } }
{ "target": "Relay:ack", "kind": "action",
  "input": { "envelopeIds": ["<uuid>"] } }
{ "target": "Relay:receipt", "kind": "action",
  "input": { "toUserId": "<contact>", "envelopeId": "<uuid>",
             "chatId": "<id>", "type": "read" } }
{ "target": "Relay:typing", "kind": "action",
  "input": { "toUserId": "<contact>", "typing": true } }
{ "target": "Relay:typingStatus", "kind": "read",
  "input": { "peerUserId": "<contact>" } }
```

Receipts and typing are accepted only between accepted contacts. Receipts
require an active sender device. Typing state expires after six seconds.

`Relay:send` requires an accepted contact, a sender device/key fingerprint
that matches the authenticated device, and at least one wrap for an active
recipient device. Ratcheted wraps may additionally carry `n` and `pn`.
`Relay:pending` returns `{ "envelopes": [...], "dead": [...] }`. The client
stores and decrypts each envelope in `envelopes`, then calls `Relay:ack`.
Envelopes that exceeded the server's delivery-attempt limit appear in `dead`;
the client acknowledges and drops those so a malformed envelope cannot block
later messages. The frozen wire vector is
[`test-vectors/envelope-v1.json`](../packages/contracts/test-vectors/envelope-v1.json).

## Media

Media uploads are multipart requests and use the normal bearer token plus
`x-device-id` header.

| Method | Path | Purpose |
| --- | --- | --- |
| POST | `/api/media` | upload one file with fields `kind` (`avatar`/`chat`), `mimeType`, and for chat `recipientUserId` |
| GET | `/api/media/:id` | download an avatar or an authorized chat attachment |

- Chat media may be an image, video, or audio file and must be encrypted by the client; the server
  stores opaque bytes.
- Set `MEDIA_DIR` to a persistent path. The Docker Compose stack mounts the
  `sayin-media` volume at `/data/media`.
- Chat media is visible to the owner and the named recipient. Avatars are
  visible to the owner and accepted contacts.
- Avatars must be one of the raster image types PNG, JPEG, WebP, GIF, HEIC, or
  AVIF. Downloads set `X-Content-Type-Options: nosniff` and a sandboxed CSP;
  chat media is served as `application/octet-stream`.
- Limits: 5 MB avatars, 25 MB chat media. The mobile app currently limits a
  single attachment to 12 MB.
- `MEDIA_DIR` selects local blob storage. Replace it with object storage for a
  multi-instance deployment.

## Streaming

- WebSocket: `ws://127.0.0.1:3000/rawly/ws`
- SSE: `GET /api/rawly/stream?intents=<url-encoded JSON>` or `?channels=...`
- The WebSocket speaks the raw_lib wire protocol: `hello`, `query`,
  `subscribe`, `unsubscribe`, `ack`, `ping`, `pong`.
- Notifications: subscribe to `channels: ["user:<userId>"]` after `hello`.
  The server publishes `message`, `receipt`, `typing`, and `presence` events
  only for the authenticated user's channel. Event payloads are hints; clients
  still fetch envelopes and receipts through `Relay:pending` /
  `Relay:receipts`.
- A `presence` notification carries `{ userId, online: true, lastSeen }` and is
  sent to accepted contacts when a user's session transitions from offline to
  online. Repeated heartbeats do not re-announce.
- `Presence:watch` polls every `PRESENCE_POLL_MS` (default 15 seconds) so a
  contact who goes offline is noticed without a per-session expiry event.
- SSE accepts the same channel subscription through `?channels=user:<userId>`.

## Errors

```json
{ "error": { "code": "UNAUTHORIZED", "message": "Sign in to continue" } }
```

Generic server errors are redacted. Application-authored `RawLibError`
messages are returned as-is.

## Storage boundaries

- Postgres: users, sessions, profiles, devices, public keys, encrypted key
  backups.
- Redis: presence TTL keys and the ciphertext relay queue.
- The relay validates the sender device/key fingerprint, contact status, and
  that every wrap targets an active device of the recipient.
- No chats or messages are stored server-side. Envelopes expire from Redis
  after seven days.
