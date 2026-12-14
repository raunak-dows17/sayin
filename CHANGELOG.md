# Changelog

## Unreleased — build and repository verification

### Security

- Production refuses an `AUTH_SECRET` shorter than 32 characters.

### Changed

- Removed the stray npm lockfile (the repository uses pnpm) and ignored future ones.
- README and API docs now describe the published `raw_lib` dependency, current status, CI scope,
  case-insensitive user search, and media response hardening accurately.

## Unreleased — UI polish

### Added

- Pull-to-refresh on the chat list flushes queued sends and pulls new messages.
- Copying a message now confirms with a short snackbar.

### Fixed

- Profile photos refresh immediately in avatars when a contact or the signed-in user changes their
  photo, instead of waiting for the app to restart.
- Contact search results show real profile photos, matching the contact list.
- Unread badges display `99+` instead of growing the chat tile indefinitely.

## Unreleased — security hardening

### Security

- Media downloads now send `X-Content-Type-Options: nosniff`, a `default-src 'none'; sandbox` CSP,
  and `attachment` disposition; chat blobs stay `application/octet-stream`.
- Profile photos are restricted to raster image MIME types, so an SVG or other executable document
  cannot be uploaded and later served as an avatar.
- Chat-PIN verifiers are stretched with PBKDF2-HMAC-SHA256 (120k iterations) and compared in constant
  time; existing salted SHA-256 verifiers upgrade transparently after a successful unlock.
- Envelope and key-backup size caps are measured in UTF-8 bytes instead of JavaScript string length.

### Docs

- Corrected `docs/security.md`: there is no user-facing sign-out, local data is wiped only when the
  stored identity is missing or belongs to a different account, and the double ratchet is described
  as wrap-layer forward secrecy rather than a full post-compromise guarantee.

## Unreleased — realtime and reliability

### Added

- Presence changes are pushed to accepted contacts as `presence` notifications, and the server-side
  watcher polls every 15 seconds (`PRESENCE_POLL_MS`) instead of every 3 seconds.
- Long conversations can load older history in 1000-message pages instead of silently stopping at the
  newest window.
- Media uploads show upload progress in the composer, and incoming attachments download in the
  background so a large video cannot stall text messages.

### Fixed

- Presence and notification subscriptions are recreated whenever the socket reconnects, including
  after Rawly exhausts its own retry budget.
- An offline send now shows “Queued — will send when you are online.” while the message stays in the
  local outbox, instead of surfacing a raw transport error.
- Outbox entries stop retrying after eight failed attempts and are marked failed instead of
  accumulating forever.
- The chat list and outbox no longer stop at 100 and 500 local rows; both use the storage layer's
  1000-row page ceiling.
- Media sent by a contact is stored as a message immediately, so a failed download can be retried by
  tapping the bubble or on the next reconnect.

## Unreleased — chat review fixes

### Security

- Device identities are bound to the signed-in account, both locally and inside the encrypted key
  backup. Signing in as a different account wipes the previous local database, identity, and chat
  PIN instead of reusing them.
- Chat locks are enforced from every entry point, including the contact list, and the conversation
  itself shows an unlock screen for any future deep link.
- Wiping the local database keeps the install device id so the current session stays valid.

### Fixed

- Long conversations returned the oldest 1000 messages; they now keep the newest window and show it
  in chronological order.
- Delivery state can no longer regress from read to sent when an outbox flush is delayed.
- Envelopes that cannot be decrypted are quarantined after repeated delivery attempts instead of
  blocking later messages.
- The chat app bar shows a back button again, with the avatar next to the contact name.
- The empty chats tile opens the Contacts tab instead of doing nothing.

### Removed

- The unused `intl` dependency and the duplicate `/chats` screen.

## 0.8.0 — realtime hardening, glass UI, and chat controls

### Added

- Last-seen timestamps alongside online presence; the chat header now shows online, last seen, or
  typing state under the contact name.
- Contact profile sheet from the chat avatar or name, with safety-number and message actions.
- Full-screen image viewer for chat photos and paused first-frame video previews before playback.
- Voice messages: hold-free microphone recording, encrypted upload, and inline playback.
- Sent, delivered, and read ticks on outgoing messages.
- Per-chat local settings with a PIN-based chat lock, mute flag, and locked-chat preview masking.
- Long-press message actions (copy, delete for me, message info) and long-press chat settings.
- Read-receipt and last-seen privacy switches.
- Floating glass bottom navigation for Chats, Contacts, and You, plus glass panels across the home,
  composer, and profile surfaces.
- The home screen now lists every conversation; the old "See all" link and separate chat tab are
  gone.
- Self-chat avatars in the chat list and conversation header.

### Fixed

- Rawly WebSocket authentication now sends the session device id with the hello frame. Device-bound
  sessions were rejecting the socket, so notifications and presence never arrived until the chat was
  reopened.
- Chat and chat-list screens no longer poll; sync runs on notifications, socket reconnect, and app
  resume.

### Changed

- Removed the sign-out action. Chat history is device-local, so signing out could only leave stale
  local state behind; the app now stays signed in like WhatsApp until the account is reset.

## 0.7.0 — responsive UI, discovery, notes-to-self, and ratcheting

### Added

- Per-device double-ratchet wraps for message content keys: DH ratchet steps,
  symmetric chain advancement, and per-device session persistence.
- Case-insensitive user discovery across username, email, and display name.
- Local "Notes to self" chats, including self-sent photos/videos without relay.
- Recent chats on the home screen, with the documentation-style feature cards removed.
- Self-chat labels use the user's display name as `Name (You)` with username/last-message subtitles.
- Name rendering now falls back safely when a display name or username is empty.
- Profile display-name changes update the signed-in account immediately.
- Rawly auth recovery for expired access tokens: a failed intent refreshes the session once and retries.
- Docker server image and a persistent `sayin-media` volume.
- A bottom-anchored conversation list that follows new messages with a short animation and leaves
  history in place when the reader has scrolled up.
- Socket reconnects refresh the access token, retry with bounded backoff, and trigger an immediate
  pending/ack sync when the connection returns.
- A bounded skipped-message-key cache so out-of-order or delayed envelopes still open, including
  messages from a chain replaced by a DH step.

### Changed

- Home header no longer overflows with large system fonts; the title shrinks
  and ellipsizes while actions stay reachable.
- The chat icon moved off the home app bar; recent chats are inline.
- The search UI now says it searches names, usernames, and emails.
- Foreground chat and conversation screens no longer poll every five seconds; WebSocket signals and
  resume/reconnect syncs are the primary path.
- Message and chat-list values ignore no-op reloads, so polling or receipt refreshes no longer
  rebuild an unchanged conversation.

## 0.6.0 — media, profiles, and user-facing privacy

### Added

- Encrypted chat media: one-off AES-256-GCM keys, authenticated multipart upload, and the key carried
  only inside the encrypted message envelope.
- Media service with local file storage, Postgres metadata, owner/recipient authorization, and
  25 MB limits.
- Decrypted chat media stored in SQLCipher collections and rendered as photos or playable videos.
- Profile photos and display-name editing through `Profile:update`, with contact-only avatar access.
- Contact avatars loaded through the media gateway and cached in encrypted local storage.
- A plain-language **Privacy & security** screen for normal users.
- A user-facing home screen that explains E2EE, local history, verification, and private media without
  exposing implementation details.
- `docs/raw-lib-usage.md` documenting every server and Flutter integration point.
- Server media application and HTTP-route tests; Flutter media crypto, storage, and chat tests.

### Changed

- The app UI no longer mentions `raw_lib`, Rawly, SQLCipher, or protocol details.
- SQLCipher document size allows media up to the configured mobile limit.

## 0.5.0 — realtime notifications

### Added

- A `RawlyNotificationHub` on the server with per-user channel authorization.
- Message, receipt, and typing notifications published after the Redis queue or typing state is
  updated.
- WebSocket notification delivery alongside presence, with SSE notification support.
- Flutter `LiveGateway` subscription to `user:<id>` notifications; it acknowledges each event and
  exposes a typed signal stream.
- `ChatStore` listens for signals and runs the existing pending/ack sync immediately instead of
  waiting for the next poll.
- Server tests for handler-published events and WebSocket notification delivery.

### Changed

- The five-second poll remains as an offline/reconnect fallback, not the primary path.

## 0.4.0 — M5 receipts, typing, and safety numbers

### Added

- Delivery and read receipts routed through a dedicated Redis queue with pending/ack.
- Client receipt flow: delivered on store, read when the conversation is open, and automatic
  outgoing-message state updates.
- Server-validated typing indicators with a six-second TTL and a polling status target.
- Debounced typing UI in the conversation header.
- Human-comparable safety numbers derived from both users' sorted device fingerprints.
- Local contact trust records in SQLCipher with verified timestamps.
- Key-change detection: sending is blocked until the user reviews and verifies the new safety
  number; the conversation shows a warning banner.
- Safety-number page with the number, verification state, and key-change explanation.
- Flutter tests for receipts, typing, safety-number symmetry, and key-change verification.
- Server tests for receipt routing, typing state, and non-contact rejection.

## 0.3.0 — M3 encrypted message layer

### Added

- Sayin v1 envelope: per-message AES-256-GCM content key, X25519 + HKDF-SHA256 wraps for every
  recipient device, and an Ed25519 signature over a canonical JSON body.
- Multi-device wrap support with chat-id and recipient-binding checks on open.
- Shared cross-language known-answer vector: Dart seals and opens it; Node verifies the signature
  and decrypts both wrap and payload with `node:crypto`.
- SQLCipher `messages`, `chats`, and `outbox` collections with ordered history, unread counts,
  delivery state, and offline retry.
- Flutter chat list and conversation UI with pending/sent states and outbox flushing.
- `Device:public` lookup for accepted contacts, exposing only active public keys.
- Relay send/pending/ack over Rawly; production uses a Redis sorted-set ciphertext queue with a
  7-day TTL. The server never stores messages in Postgres.
- Queued receive and ack: accepted envelopes are verified, unwrapped, decrypted, stored locally, and
  acknowledged. Chat and conversation pages poll every five seconds while visible.
- Server tests for relay authorization, spoofed senders, non-contacts, and envelope target devices.

### Changed

- Chat ids are derived from a SHA-256 hash of the sorted participant ids.
- Contact pair ordering now matches the client's code-unit ordering.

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
