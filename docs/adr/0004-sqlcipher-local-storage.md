# ADR 0004 — SQLCipher for local history

- Status: accepted
- Date: 2026-12-06

## Context

Chat history is sensitive and must survive the server being compromised. Flutter needs a typed,
reactive store.

## Decision

- Use `raw_lib`'s `RawSqliteDocumentStore` with SQLCipher.
- Select SQLCipher through `package:sqlite3` 3.x build hooks:
  `hooks.user_defines.sqlite3.source: sqlcipher`.
- Generate a 32-byte key and store it in `flutter_secure_storage`.
- Store messages in a local collection; server never sees rows.
- Add a `SecureKeyStore` and wipe flow in M1.

## Consequences

- iOS/Android builds need the SQLCipher native artifacts.
- Unit tests can use the memory backend; device tests exercise SQLCipher.
- The old `sqlcipher_flutter_libs` dependency is obsolete with sqlite3 3.x.
