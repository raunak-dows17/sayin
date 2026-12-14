# Security model

## Goals

- The server cannot read message content or chat history.
- A stolen server database does not expose messages.
- A stolen device does not expose messages without the platform keystore/SQLCipher key.
- The relay cannot be tricked into delivering to unrelated users.
- Authentication and key material have one clear path per platform.

## Non-goals for v1

- Hiding social metadata from the server.
- Signal-wire compatibility or a full post-compromise-security guarantee.
- Multi-device history synchronization.
- Protection from a malicious client build served to a user.
- Push notification payloads; background delivery is deferred.

## Key hierarchy

| Key | Lifetime | Storage |
| --- | --- | --- |
| Ed25519 identity/signature | account/device | secure storage; encrypted backup |
| X25519 agreement | account/device | secure storage; encrypted backup |
| SQLCipher database key | install | secure storage |
| Per-message content key | one message | memory only |
| Ephemeral X25519 wrap key | one recipient wrap | memory only |

Private keys never reach Postgres in plaintext. The encrypted backup blob is stored server-side so a
new device can restore the identity after password login.

## Authentication

- Register with email, username, and password.
- Login with email or username plus password.
- `raw_lib` owns password hashing (scrypt), sessions, refresh rotation, and revocation.
- Passwords are sent over TLS to the server for verification; password auth is not E2EE.
- Device registration requires an authenticated session.
- One active device in v1; a new device revokes the old one.
- There is no user-facing sign-out. The app stays signed in like a messenger; the session is
  revoked only when a different device replaces this one.

## Message encryption

1. Generate a random 256-bit content key.
2. Encrypt the canonical message JSON with AES-256-GCM.
3. For each recipient device, compute an ephemeral X25519 shared secret, derive a wrap key with
   HKDF-SHA256, and AES-GCM-encrypt the content key.
4. Sign the canonical envelope with the sender's Ed25519 key.
5. AAD includes protocol version, chat id, sender, message id, and timestamp.

Recipients verify the signature before decrypting. A swapped ciphertext, wrong key, or modified
header fails authentication.

## Ratcheting

- Every message advances a per-device symmetric chain and derives a fresh
  content-key wrap key.
- Receiving a new ratchet public key performs a DH step and rotates the local
  ratchet key pair.
- Session state is stored in SQLCipher and keyed by peer device and fingerprint.
- This is forward-secret at the wrap layer, but not Signal-wire-compatible. A
  bounded skipped-key cache lets delayed and out-of-order messages open safely.
- Local storage remains encrypted. The ratchet protects messages on the wire;
  it does not make a stolen device safe.

## Media

- Chat photos and videos are encrypted on the device with a fresh AES-256-GCM key. The key, nonce,
  and MAC travel inside the already-encrypted message envelope.
- The server stores opaque chat-media blobs plus routing metadata (owner, recipient, size, MIME type).
  It cannot decrypt the file.
- Decrypted media is stored only in the device's SQLCipher database.
- Profile photos are visible to the server and accepted contacts. They are not E2EE in v1; the app
  states this explicitly in the privacy screen.
- Profile photos are limited to raster image MIME types (PNG, JPEG, WebP, GIF, HEIC/HEIF, AVIF), so an
  SVG or other executable document cannot be stored as an avatar.
- Chat media downloads are labelled `application/octet-stream` with `attachment` disposition, and all
  media responses set `X-Content-Type-Options: nosniff` and a `default-src 'none'; sandbox` CSP so a
  browser cannot sniff or execute a blob.
- Upload limits are enforced server-side and in the client to avoid large-memory abuse.

## Transport

- TLS for every network connection.
- Rawly HTTP for auth, request/response intents, and relay send/pending/ack.
- Rawly WebSocket for presence and per-user message/receipt/typing notifications. Notification
  payloads are hints; envelopes and receipts stay in the authoritative queues.
- SSE is supported by the protocol and used as a fallback/diagnostic path.
- The server validates envelope size, ids, sender device/key fingerprint, contact relationship, and
  that every key wrap targets an active device of the recipient. Clients dedupe stored messages by
  envelope id. Size caps are measured in UTF-8 bytes.

## Local storage

- SQLCipher (via `package:sqlite3` build hooks, `source: sqlcipher`).
- Collection-level data lives in `RawSqliteDocumentStore`.
- The database key is 32 random bytes in Keychain/Keystore.
- No tokens are stored in the app database; tokens live in secure storage.
- There is no user-facing sign-out. Local collections, the database, and the key are wiped only when
  the stored identity is missing/corrupt or belongs to a different account than the restored
  session; the install device id is kept so the current session stays valid.
- Chat PINs are stored as a PBKDF2-HMAC-SHA256 verifier (120k iterations, per-PIN salt); a legacy
  salted SHA-256 verifier is upgraded after a successful unlock.

## Relay and offline queue

- Redis stores ciphertext envelopes in per-user sorted sets with a 7-day TTL.
- Entries are deleted on recipient ack after the client verifies, decrypts, and stores them.
- The receiver only accepts envelopes from accepted contacts whose sender device key fingerprint
  matches the registered public device.
- The server never writes message bodies to Postgres or logs.
- Delivery/read receipts use a short-lived Redis queue and are acknowledged after the client applies
  them. Typing indicators use a six-second Redis TTL and are never persisted.
- Safety numbers combine both users' sorted ids and sorted device fingerprints. A changed
  fingerprint blocks sending until the user verifies the new number; trust records live only in
  SQLCipher.

## Metadata exposed to the server

- account identifiers and password verifier
- public keys and device names
- contact graph, blocks, presence
- envelope sender/recipient, timestamp, ciphertext size
- IP addresses and user agents in access logs

Sealed sender and traffic-analysis resistance are future work.

## Known limitations

- DNS rebinding and hostile egress are proxy concerns.
- Rate limiting must be configured at the proxy/server for production.
- A malicious server can withhold, delay, or drop messages; it cannot forge content without the
  sender key. Key substitution is surfaced by safety-number changes, but users must actually compare
  the number out of band.
- The double ratchet provides forward secrecy at the content-key wrap layer, but it is not
  Signal-wire-compatible and does not restore security after a compromise.
- Web storage, if added later, exposes collection names, ids, timestamps, and counts.
- Dart cannot zeroize immutable key bytes; limit key lifetime and rotate on suspicion.

## Reporting

This is a learning/resume project. Do not use it for high-risk production conversations until a
threat-model review and an independent external review are complete.
