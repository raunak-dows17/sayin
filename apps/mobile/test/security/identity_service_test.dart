import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';
import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/core/security/secure_store.dart';

class MemoryIdentityKeyStore implements IdentityKeyStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<void> clear() async => _values.clear();

  @override
  Future<void> clearDatabaseKey() async => _values.remove('db');

  @override
  Future<void> clearIdentity() async => _values.remove('identity');

  @override
  Future<String> ensureDeviceId() async {
    return _values.putIfAbsent('device', () => 'test-device-0001');
  }

  @override
  Future<String?> readDatabaseKey() async => _values['db'];

  @override
  Future<String?> readIdentity() async => _values['identity'];

  @override
  Future<void> writeDatabaseKey(String value) async => _values['db'] = value;

  @override
  Future<void> writeIdentity(String value) async => _values['identity'] = value;
}

void main() {
  test('generates a 32-byte identity and seals it with a password', () async {
    final keyStore = MemoryIdentityKeyStore();
    final service = IdentityService(keyStore: keyStore);
    final identity = await service.create(
      platform: 'ios',
      deviceId: 'device-test-0001',
    );

    expect(identity.deviceId, 'device-test-0001');
    expect(base64Decode(identity.signingPublicKey), hasLength(32));
    expect(base64Decode(identity.agreementPublicKey), hasLength(32));
    expect(base64Decode(identity.keyFingerprint), hasLength(32));

    final backup = await service.seal(
      identity: identity,
      password: 'correct horse battery',
    );
    expect(backup.memoryKiB, greaterThanOrEqualTo(65536));
    expect(backup.ciphertext, isNotEmpty);

    final opened = await service.open(
      backup: backup,
      password: 'correct horse battery',
      platform: 'android',
    );
    expect(opened.signingPrivateKey, identity.signingPrivateKey);
    expect(opened.agreementPrivateKey, identity.agreementPrivateKey);
    expect(opened.signingPublicKey, identity.signingPublicKey);
    expect(opened.platform, 'android');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('binds a sealed identity to the account that opened it', () async {
    final source = IdentityService(keyStore: MemoryIdentityKeyStore());
    final identity = await source.create(platform: 'ios', userId: 'user-1');
    final backup = await source.seal(
      identity: identity,
      password: 'correct horse battery',
    );

    final opened = await source.open(
      backup: backup,
      password: 'correct horse battery',
      platform: 'ios',
      userId: 'user-1',
    );
    expect(opened.userId, 'user-1');

    await expectLater(
      source.open(
        backup: backup,
        password: 'correct horse battery',
        platform: 'ios',
        userId: 'user-2',
      ),
      throwsA(isA<RawLibException>()),
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('rejects a wrong password', () async {
    final service = IdentityService(keyStore: MemoryIdentityKeyStore());
    final identity = await service.create(platform: 'ios');
    final backup = await service.seal(
      identity: identity,
      password: 'correct horse battery',
    );

    await expectLater(
      service.open(backup: backup, password: 'wrong password', platform: 'ios'),
      throwsA(isA<Exception>()),
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('round-trips backup JSON', () {
    final backup = DeviceKeyBackup(
      salt: 'c2FsdA==',
      memoryKiB: 65536,
      iterations: 3,
      parallelism: 4,
      nonce: 'bm9uY2U=',
      ciphertext: 'Y2lwaGVy',
      mac: 'bWFj',
      updatedAt: DateTime.utc(2026),
    );
    final parsed = DeviceKeyBackup.fromJson(backup.toJson());

    expect(parsed.salt, backup.salt);
    expect(parsed.ciphertext, backup.ciphertext);
    expect(parsed.updatedAt, backup.updatedAt);
  });
}
