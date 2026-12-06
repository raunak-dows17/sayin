# Sayin mobile

Flutter client for Sayin. See the root [`README`](../../README.md) for the full architecture.

```bash
flutter pub get
flutter run --dart-define=SAYIN_API_URL=http://10.0.2.2:3000   # Android emulator
flutter run --dart-define=SAYIN_API_URL=http://127.0.0.1:3000  # iOS simulator
```

- State, DI, routing, HTTP/auth, live transport, notifications, and local storage come from
  `raw_lib`.
- Local history uses SQLCipher via the `sqlite3` build hook.
- Keep feature code platform-neutral; native storage lives behind `core/` adapters.

For local `raw_lib` development, `pubspec_overrides.yaml` (gitignored) points at the sibling
checkout. A clean checkout uses the pinned revision in `pubspec.yaml`.
