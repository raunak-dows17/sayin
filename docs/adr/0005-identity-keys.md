# ADR 0005 — Identity keys and encrypted backup

- Status: accepted
- Date: 2026-12-06

## Context

Sayin must encrypt messages without letting the server read keys, and a user must be able to sign in
on a new device without losing their identity.

## Decision

- Each device generates Ed25519 signing keys and X25519 agreement keys.
- Private keys are serialized and encrypted with a key derived from the password using Argon2id
  (64 MiB, 3 iterations, parallelism 4) and AES-256-GCM with AAD `sayin-key-backup-v1`.
- The server stores the encrypted blob and the device's public keys.
- Login on a new device fetches the blob, derives the key from the entered password, and restores the
  identity. The new device gets a new `deviceId`; the identity key pair stays the same.
- v1 enforces one active device; registering a new device revokes other sessions.
- Logout wipes tokens, identity keys, the database key, and the local database.

## Consequences

- The server cannot read private keys or messages.
- A new device can decrypt future messages but starts with empty local history.
- Password change must re-encrypt the backup; it is a later milestone.
- A weak password weakens backup protection; Argon2id parameters and password policy matter.
- Device verification/safety numbers are the next trust step.
