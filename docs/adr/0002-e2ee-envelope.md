# ADR 0002 — Envelope-based E2EE

- Status: accepted
- Date: 2026-12-06

## Context

The server must relay messages without reading them, support offline delivery, and leave room for
groups and multiple devices.

## Decision

- Each device has Ed25519 signing keys and X25519 agreement keys.
- Each message has a random content key; AES-256-GCM encrypts the payload.
- The content key is wrapped per recipient device with ephemeral X25519 + HKDF-SHA256 + AES-GCM.
- The envelope is signed with Ed25519; recipients verify before decrypting.
- Header fields are AAD.
- v1 activates one device, but the envelope carries multiple wraps.

## Consequences

- The server only validates metadata and relays bytes.
- Adding groups/devices does not require a wire-format change.
- No ratchet/forward-secrecy guarantee yet; document and add later.
