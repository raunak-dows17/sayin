import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:raw_lib/raw_lib.dart';

/// Token storage backed by Keychain/Keystore.
///
/// It prefixes its keys so [clear] can remove only session material and leave
/// identity keys intact.
class SecureTokenStore extends TokenStore {
  SecureTokenStore({
    FlutterSecureStorage? storage,
    this.prefix = 'sayin.tokens.',
  }) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  final String prefix;

  @override
  Future<String?> read(String key) => _storage.read(key: '$prefix$key');

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: '$prefix$key', value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: '$prefix$key');

  @override
  Future<void> clear() async {
    final values = await _storage.readAll();
    for (final key in values.keys) {
      if (key.startsWith(prefix)) await _storage.delete(key: key);
    }
  }
}

/// Device identity and encryption key storage.
abstract interface class IdentityKeyStore {
  Future<String?> readIdentity();
  Future<void> writeIdentity(String value);
  Future<String?> readDatabaseKey();
  Future<void> writeDatabaseKey(String value);
  Future<String> ensureDeviceId();

  /// Removes the device identity but keeps the install device id.
  Future<void> clearIdentity();

  /// Removes the local database key so a wiped database cannot be reopened.
  Future<void> clearDatabaseKey();

  Future<void> clear();
}

/// Device identity and encryption keys.
class SecureKeyStore implements IdentityKeyStore {
  SecureKeyStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _identityKey = 'sayin.identity.v1';
  static const _databaseKey = 'sayin.database.key.v1';
  static const _deviceIdKey = 'sayin.device.id.v1';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readIdentity() => _storage.read(key: _identityKey);

  @override
  Future<void> writeIdentity(String value) =>
      _storage.write(key: _identityKey, value: value);

  @override
  Future<String?> readDatabaseKey() => _storage.read(key: _databaseKey);

  @override
  Future<void> writeDatabaseKey(String value) =>
      _storage.write(key: _databaseKey, value: value);

  @override
  Future<String> ensureDeviceId() async {
    final existing = await _storage.read(key: _deviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final id = generateUuidV4();
    await _storage.write(key: _deviceIdKey, value: id);
    return id;
  }

  @override
  Future<void> clearIdentity() => _storage.delete(key: _identityKey);

  @override
  Future<void> clearDatabaseKey() => _storage.delete(key: _databaseKey);

  @override
  Future<void> clear() async {
    await _storage.delete(key: _identityKey);
    await _storage.delete(key: _databaseKey);
    await _storage.delete(key: _deviceIdKey);
  }
}
