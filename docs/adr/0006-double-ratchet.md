# ADR 0006: per-device double ratchet for content-key wraps

## Status

Accepted.

## Context

The v1 envelope already used a random AES-256-GCM content key and wrapped it
to each recipient device with X25519 + HKDF. That protects content from the
server, but a compromised long-term device key could unwrap every past message
because each wrap used an independent ephemeral key stored alongside the
message.

## Decision

Keep the v1 envelope shape and add a per-device double-ratchet wrap:

- A root key is bootstrapped from the two devices' static X25519 keys and the
  chat id.
- Each message advances a symmetric chain and derives a one-off wrap key.
- The wrap carries `n` (message number in the current chain), `pn` (previous
  chain length), and the sender's current ratchet public key in
  `ephemeralPublicKey`.
- Receiving a new ratchet public key performs a DH step, mixes the result into
  the root, and rotates the local ratchet key pair.
- The content key is encrypted with the derived wrap key and authenticated with
  AAD binding the chat, sender, recipient, device, and ratchet header.
- Session state lives in the local SQLCipher database, keyed by peer user,
  peer device, and peer key fingerprint.

Wraps remain per device, so a future group message is the same envelope with
more wraps. No server schema change is needed beyond accepting the optional
`n`/`pn` fields.

## Consequences

- Messages are forward-secret at the wrap layer: old wrap keys are not
  recoverable from the current chain state.
- Device-key changes create a new session because the fingerprint is part of
  the session id. Safety numbers remain the user-facing check.
- This is not wire-compatible with Signal's Double Ratchet.
- A bounded skipped-message-key cache (2000 entries per session) lets delayed
  messages open after newer messages, including messages from a chain that was
  already replaced by a DH step.
- The cache is stored with the ratchet session in SQLCipher and is capped so a
  malicious or broken sender cannot grow it without bound.
- Local storage remains SQLCipher-encrypted. The ratchet protects the wire, not
  data at rest; removing local encryption would make a stolen device expose
  history.

## Alternatives considered

- Keep independent X25519 ephemeral wraps only: simpler, but no forward secrecy
  across messages.
- Replace the envelope with a Signal-compatible session: better interoperability
  and skipped-key handling, but a much larger protocol and migration surface.
