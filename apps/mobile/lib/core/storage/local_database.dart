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

  @override
  Future<RawDocumentStore> open() async {
    final existing = _store;
    if (existing != null) return existing;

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
    final store = _store;
    _store = null;
    await store?.close();
  }

  @override
  Future<void> wipe() async {
    await close();
    await _keyStore.clear();
    final directory = await getApplicationSupportDirectory();
    for (final suffix in <String>['', '-wal', '-shm', '-journal']) {
      final file = File('${directory.path}/sayin.db$suffix');
      if (file.existsSync()) file.deleteSync();
    }
  }
}
