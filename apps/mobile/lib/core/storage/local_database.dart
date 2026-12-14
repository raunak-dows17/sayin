import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:raw_lib/storage_sqlite.dart';

import 'package:sayin/core/security/secure_store.dart';

/// Encrypted local history. Tests can swap in a memory implementation.
abstract interface class LocalDatabase {
  Future<RawDocumentStore> open();
  Future<void> close();
  Future<void> wipe();
}

/// SQLCipher-backed local database.
class SqliteLocalDatabase implements LocalDatabase {
  SqliteLocalDatabase({IdentityKeyStore? keyStore})
    : _keyStore = keyStore ?? SecureKeyStore();

  final IdentityKeyStore _keyStore;
  RawSqliteDocumentStore? _store;
  Future<RawDocumentStore>? _opening;

  @override
  Future<RawDocumentStore> open() {
    final existing = _store;
    if (existing != null) return Future<RawDocumentStore>.syncValue(existing);
    return _opening ??= _openOnce().whenComplete(() {
      _opening = null;
    });
  }

  Future<RawDocumentStore> _openOnce() async {
    final key = await _openKey();
    final directory = await getApplicationSupportDirectory();
    final path = '${directory.path}/sayin.db';
    final store = await RawSqliteDocumentStore.open(
      path,
      sqliteOptions: RawSqliteOptions(
        cipherKey: key,
        maxDocumentBytes: 20 * 1024 * 1024,
      ),
      options: RawStorageOptions(),
    );
    _store = store;
    return store;
  }

  Future<RawStorageKey> _openKey() async {
    final value = await _keyStore.readDatabaseKey();
    if (value != null && value.isNotEmpty) {
      return RawStorageKey.fromBase64(value);
    }
    final key = RawStorageKey.generate();
    await _keyStore.writeDatabaseKey(key.toBase64());
    return key;
  }

  @override
  Future<void> close() async {
    final opening = _opening;
    if (opening != null) {
      try {
        await opening;
      } on Object {
        // Opening failed; nothing to close.
      }
    }
    final store = _store;
    _store = null;
    await store?.close();
  }

  @override
  Future<void> wipe() async {
    await close();
    // Preserve the install device id: the server session is fingerprinted by
    // it, so dropping it here would lock the current user out.
    await _keyStore.clearIdentity();
    await _keyStore.clearDatabaseKey();
    final directory = await getApplicationSupportDirectory();
    for (final suffix in <String>['', '-wal', '-shm', '-journal']) {
      final file = File('${directory.path}/sayin.db$suffix');
      if (file.existsSync()) file.deleteSync();
    }
  }
}
