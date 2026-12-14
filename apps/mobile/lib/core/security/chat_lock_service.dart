import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores the one local PIN used by locked chats.
class ChatLockService {
  ChatLockService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _key = 'sayin.chat.lock.v1';

  final FlutterSecureStorage _storage;
  final Random _random = Random.secure();
  final Set<String> _unlockedPeers = <String>{};

  /// Whether [peerUserId] was unlocked during this app session.
  bool isUnlocked(String peerUserId) => _unlockedPeers.contains(peerUserId);

  void markUnlocked(String peerUserId) => _unlockedPeers.add(peerUserId);

  /// Forgets session unlocks, e.g. after the account changes.
  void lockAll() => _unlockedPeers.clear();

  Future<bool> get hasPin async {
    final value = await _storage.read(key: _key);
    return value != null && value.isNotEmpty;
  }

  Future<void> setPin(String pin) async {
    final salt = base64Encode(
      List<int>.generate(16, (_) => _random.nextInt(256)),
    );
    final digest = await _hash(salt, pin);
    await _storage.write(
      key: _key,
      value: jsonEncode(<String, String>{'salt': salt, 'hash': digest}),
    );
  }

  Future<bool> verify(String pin) async {
    final value = await _storage.read(key: _key);
    if (value == null || value.isEmpty) return false;
    try {
      final data = jsonDecode(value) as Map<String, dynamic>;
      final salt = data['salt']?.toString() ?? '';
      final expected = data['hash']?.toString() ?? '';
      if (salt.isEmpty || expected.isEmpty) return false;
      return (await _hash(salt, pin)) == expected;
    } on Object {
      return false;
    }
  }

  Future<void> clear() => _storage.delete(key: _key);

  Future<String> _hash(String salt, String pin) async {
    final digest = await Sha256().hash(utf8.encode('$salt|$pin'));
    return base64Encode(digest.bytes);
  }
}
