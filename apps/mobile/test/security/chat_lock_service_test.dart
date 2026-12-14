import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sayin/core/security/chat_lock_service.dart';

const String _storageKey = 'sayin.chat.lock.v1';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  test('stores and verifies a PIN', () async {
    final lock = ChatLockService();
    expect(await lock.hasPin, isFalse);

    await lock.setPin('1234');

    expect(await lock.hasPin, isTrue);
    expect(await lock.verify('1234'), isTrue);
    expect(await lock.verify('4321'), isFalse);
  });

  test('stretches the PIN verifier with PBKDF2', () async {
    final lock = ChatLockService();
    await lock.setPin('2468');

    final stored = await const FlutterSecureStorage().read(key: _storageKey);
    final data = jsonDecode(stored!) as Map<String, dynamic>;
    expect(data['v'], 2);
    // The verifier must not be the old single SHA-256 digest.
    final legacy = base64Encode(
      (await Sha256().hash(utf8.encode('${data['salt']}|2468'))).bytes,
    );
    expect(data['hash'], isNot(legacy));
  });

  test('accepts and upgrades a legacy salted SHA-256 PIN', () async {
    const salt = 'c2F5aW4tbGVnYWN5LXNhbHQ=';
    final digest = await Sha256().hash(utf8.encode('$salt|1234'));
    final stored = jsonEncode(<String, Object>{
      'salt': salt,
      'hash': base64Encode(digest.bytes),
    });
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      _storageKey: stored,
    });

    final lock = ChatLockService();
    expect(await lock.verify('9999'), isFalse);
    expect(await lock.verify('1234'), isTrue);
    expect(await lock.verify('1234'), isTrue);

    final upgraded = jsonDecode(
      (await const FlutterSecureStorage().read(key: _storageKey))!,
    ) as Map<String, dynamic>;
    expect(upgraded['v'], 2);
  });

  test('clear removes the PIN', () async {
    final lock = ChatLockService();
    await lock.setPin('1234');
    await lock.clear();

    expect(await lock.hasPin, isFalse);
    expect(await lock.verify('1234'), isFalse);
  });
}
