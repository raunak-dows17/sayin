import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores the one local PIN used by locked chats.
///
/// The derived verifier is stretched with PBKDF2 so a leaked secure-storage
/// value cannot be brute-forced across the whole 4–6 digit PIN space in a few
/// milliseconds. Version 1 stored a single salted SHA-256 digest; a successful
/// legacy unlock transparently upgrades it to version 2.
class ChatLockService {
  ChatLockService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _key = 'sayin.chat.lock.v1';
  static const int _pinVersion = 2;
  static const int _pinIterations = 120000;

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
      value: jsonEncode(<String, Object>{
        'v': _pinVersion,
        'salt': salt,
        'hash': digest,
      }),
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
      final version = (data['v'] as num?)?.toInt() ?? 1;
      if (version >= _pinVersion) {
        return _constantTimeEquals(await _hash(salt, pin), expected);
      }
      final matches = _constantTimeEquals(
        await _legacyHash(salt, pin),
        expected,
      );
      // Rewrite the weak legacy digest only after the PIN is proven.
      if (matches) await setPin(pin);
      return matches;
    } on Object {
      return false;
    }
  }

  Future<void> clear() => _storage.delete(key: _key);

  Future<String> _hash(String salt, String pin) async {
    final algorithm = Pbkdf2.hmacSha256(iterations: _pinIterations, bits: 256);
    final key = await algorithm.deriveKey(
      secretKey: SecretKey(utf8.encode(pin)),
      nonce: base64Decode(salt),
    );
    return base64Encode(await key.extractBytes());
  }

  Future<String> _legacyHash(String salt, String pin) async {
    final digest = await Sha256().hash(utf8.encode('$salt|$pin'));
    return base64Encode(digest.bytes);
  }

  static bool _constantTimeEquals(String left, String right) {
    final a = utf8.encode(left);
    final b = utf8.encode(right);
    if (a.length != b.length) return false;
    var difference = 0;
    for (var index = 0; index < a.length; index++) {
      difference |= a[index] ^ b[index];
    }
    return difference == 0;
  }
}
