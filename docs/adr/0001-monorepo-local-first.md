# ADR 0001 — Monorepo, local-first

- Status: accepted
- Date: 2026-12-06

## Context

Sayin needs a Flutter client, a Node server, shared wire contracts, and a fast feedback loop while
testing `raw_lib` on both platforms. Chat history must remain on the device.

## Decision

- One pnpm workspace for Node; the Flutter app lives in `apps/mobile`.
- Shared contracts live in `packages/contracts`.
- Flutter storage is the source of truth for chats and messages.
- Postgres stores accounts, devices, contacts, and encrypted key backups only.
- Redis stores ephemeral ciphertext envelopes, presence, and dedupe keys.

## Consequences

- The server cannot answer history queries; every device owns its history.
- Multi-device history needs an encrypted export/backup feature later.
- The monorepo keeps protocol changes and tests in one review.
