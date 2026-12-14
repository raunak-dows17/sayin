# Architecture

## Principles

1. **Messages are local.** The server never persists chat or message rows.
2. **Domain is pure.** Flutter domain imports no `raw_lib`, Flutter widgets, Dio, or platform APIs.
   Node domain imports no Express, Postgres, Redis, or `raw_lib`.
3. **Ports and adapters.** Repositories and services are interfaces in `domain/`, implementations in
   `data/`/`infrastructure/`.
4. **raw_lib at the edges.** Transport, auth, storage, notifications, and reactive state use
   `raw_lib`; the domain does not.
5. **One wire contract.** `packages/contracts` owns Rawly targets, envelope shape, and protocol
   version. Server and app tests share fixtures.

## Flutter layers

```text
features/<feature>/
  domain/        entities, failures, repository ports
  application/   use cases
  data/          DTOs, maps, raw_lib data sources
  presentation/  RawStore, RawCommand, widgets
```

- `app/` composes `RawScope`, `RawRouter`, theme, and bootstrap.
- `core/` contains cross-feature primitives: config, crypto, storage, networking, result/error.
- Presentation never calls Dio or `RawSocketClient` directly; it calls use cases.
- Data maps `Snapshot`, `RawlyStreamEvent`, and `RawDocument` into domain results.

### State and routing

| Concern | Choice |
| --- | --- |
| DI | `RawScope` + typed `putLazy` |
| Reactive state | `RawValue`, `RawComputed`, `RawStore` |
| Async work | `RawCommand`, `RawAsyncValue` |
| Debounce/typing | `RawWorker` |
| Widget binding | `RawBuilder`, `RawSelector`, `RawListener` |
| Navigation | `RawRouter` + `RawNav` |
| Live transport | `RawSocketClient` |
| Notifications | `RawNotificationCenter` |
| Local database | `RawSqliteDocumentStore` |
| HTTP/auth | `RawLibClient`, `SessionManager` |

## Node layers

```text
domain/          accounts, devices, contacts, envelopes
application/     use cases; depends on ports only
infrastructure/  raw_lib auth/db, Postgres, Redis, signature verification
interfaces/      Express routes, Rawly handlers, WebSocket server
```

### HTTP bridge

`raw_lib` exposes Web-standard `Request`/`Response` handlers. Express uses Node request/response.
`interfaces/http/fetch-adapter.ts` bridges them and preserves:

- request body streaming and abort signals
- response streaming (SSE)
- `Set-Cookie`
- backpressure and client disconnects

The adapter is covered by a real HTTP + SSE test. A Rawly WebSocket server attaches to the same
Node HTTP server, and a client query is covered by an integration test.

## Identity bootstrap

```text
App start
  ├─ read/create deviceId from secure storage
  ├─ restore raw_lib session
  ├─ load device identity from secure storage
  ├─ open SQLCipher history
  └─ router guard: signed out → /login

Register
  ├─ generate Ed25519 + X25519 keys
  ├─ Argon2id(password) → AES-GCM identity backup
  ├─ POST /api/auth/register (keys + opaque backup)
  ├─ store private keys + DB key in Keychain/Keystore
  └─ open SQLCipher

Login on a new device
  ├─ POST /api/auth/login
  ├─ GET KeyBackup:get
  ├─ Argon2id(password) → decrypt identity
  ├─ Device:register (new deviceId, revokes old sessions)
  └─ open SQLCipher
```

The server never receives a private key or password-derived key. The encrypted
backup is user data, not a message.

## Contacts and presence

```text
Contacts page
  └─ ContactsStore
      ├─ Contact:list / User:search        (Rawly HTTP)
      ├─ Contact:request/accept/decline    (Rawly actions)
      └─ LiveGateway
           ├─ authenticated WebSocket hello
           ├─ Presence:set every 30s
           ├─ Presence:watch stream → online ids and last-seen timestamps
           └─ user:<id> notifications → message/receipt/typing/presence

Server
  ├─ connections entity: sorted user pair + pending/accepted/blocked
  ├─ Redis presence:presence:<userId> with TTL
  ├─ offline → online transition pushes a presence notification
  └─ Presence:watch polls accepted contacts every PRESENCE_POLL_MS as a fallback
```

Contact connections are the only social graph stored server-side. Presence
expires automatically; there is no durable online history.

## Message path

```text
ChatStore
  ├─ Device:public(contact)               active recipient keys
  ├─ EnvelopeService.seal
  │    ├─ random AES-256-GCM content key
  │    ├─ per-device double-ratchet wrap (DH + chain key)
  │    └─ Ed25519 signature over canonical JSON
  ├─ SQLCipher messages/chats/outbox      plaintext only on-device
  └─ Relay:send over Rawly
         └─ Express Rawly handler
              ├─ validate sender device + key fingerprint
              ├─ validate accepted contact
              ├─ validate every wrap targets an active recipient device
              └─ Redis sorted-set queue, 7-day TTL

Incoming path
  Rawly notification (user:<id> message signal)
    └─ ChatStore.syncIncoming
         ├─ Relay:pending (on notification, reconnect, or app resume)
         ├─ verify sender device + key fingerprint from Device:public
         ├─ compare against the locally trusted fingerprint
         ├─ verify signature + chat participants
         ├─ unwrap for this device
         ├─ decrypt payload
         ├─ SQLCipher row (deduped by envelope id)
         ├─ media blob fetched in the background, retried on tap/reconnect
         ├─ Relay:receipt (delivered, or read when the chat is open)
         └─ Relay:ack

Control path
  Relay:receipts  ──► update outgoing message state ──► Relay:receiptAck
  Relay:typing    ──► per-recipient Redis key, 6s TTL
  Relay:typingStatus ──► conversation header
```

Safety numbers hash both users' sorted ids and sorted device-key fingerprints.
The first observed fingerprint becomes the local baseline in SQLCipher. If the
fingerprint changes, sending is blocked until the user compares the new number
and marks the contact verified.

Send failures leave the envelope in the local outbox; `flushOutbox` retries
when the conversation or chat list is opened. An offline send is queued
silently with a notice, while transport-independent failures spend the entry's
eight-attempt budget before the message is marked failed. The queue stores
ciphertext and routing metadata only. Notifications accelerate sync; reconnect
and resume triggers plus the pending/ack contract remain the fallback when a
socket is unavailable. LiveGateway recreates its presence and notification
subscriptions whenever the socket reconnects, including after Rawly exhausts
its own reconnect budget.

History is read in 1000-message pages: the chat opens on the newest page and
`loadOlder` fetches the page before its oldest timestamp, keeping the reader's
scroll position anchored. The chat list and outbox page to the same storage
ceiling.

Content-key wraps use a per-device double ratchet. The envelope still carries
one wrap per device, so the same shape can support a future group message. The
ratchet state lives in SQLCipher; local data at rest remains encrypted.

Notification signals are hints, not message transport. The Redis queue and
pending/ack remain the source of truth, so a dropped socket or notification
cannot lose a message. A sync runs when the socket reconnects and when a visible
screen resumes, which covers dropped sockets and delayed notifications.

## Media path

```text
Chat media send
  picker bytes
    ├─ validate size/type
    ├─ AES-256-GCM encrypt with a one-off key
    ├─ upload ciphertext to POST /api/media (kind=chat, recipient)
    ├─ seal the media key/nonce/mac inside the message envelope
    ├─ SQLCipher media collection (plaintext bytes, encrypted at rest)
    └─ Relay:send

Chat media receive
  encrypted envelope
    ├─ store the message row with the media key/nonce/mac first
    ├─ download ciphertext from GET /api/media/:id (background, progress)
    ├─ decrypt with the key from the envelope payload
    ├─ save plaintext bytes in SQLCipher
    └─ render image, play video, or play a voice message

Profile photo
  picker → upload plaintext image (kind=avatar)
    → Profile:update avatarMediaId
    → accepted contacts fetch through GET /api/media/:id
```

Chat media is E2EE. Profile photos are access-controlled but intentionally not
E2EE in v1, because they must be readable by every accepted contact.

## Persistence boundaries

| Data | Location | Server-readable |
| --- | --- | --- |
| Email, username, password hash | Postgres | yes |
| Public device keys | Postgres | yes |
| Encrypted private-key backup | Postgres blob | no |
| Contacts, requests, blocks | Postgres | yes |
| Presence, typing | Redis, TTL | yes |
| Realtime notifications | in-memory hub | hint only |
| Offline envelope queue | Redis, TTL | ciphertext only |
| Chats, messages, media bytes, unread state, contact trust | Flutter SQLCipher | no |
| Media metadata and opaque chat blobs | Postgres + `MEDIA_DIR` / `sayin-media` Docker volume | ciphertext only for chat |
| Profile photos | `MEDIA_DIR` | yes, access-controlled |
| Message content | E2EE payload | no |

## Platform strategy

- Shared Flutter code stays on `dart:async`/`dart:convert`; `dart:io` and native SQLite live behind
  adapters.
- iOS and Android are the v1 targets.
- Web can later use `storage_web` + `RawSocketClient` (WebSocket) without touching features.
- Desktop can reuse SQLite and WebSocket/TCP transports.

## Open architecture decisions

- Full multi-device fan-out (envelope is ready; device UX is not).
- Sealed sender / metadata hiding.
- Message ratchet and post-compromise security.
- Encrypted export/import for local history.
- Redis pub/sub for multiple server instances.
