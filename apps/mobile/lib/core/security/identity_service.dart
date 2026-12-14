import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/security/secure_store.dart';

/// The private/public identity material for one device.
class DeviceIdentity {
  const DeviceIdentity({
    required this.deviceId,
    required this.platform,
    required this.signingPublicKey,
    required this.agreementPublicKey,
    required this.signingPrivateKey,
    required this.agreementPrivateKey,
    required this.keyFingerprint,
    this.userId,
  });

  factory DeviceIdentity.fromSecretJson(
    Map<String, dynamic> json, {
    String? platform,
    String? deviceId,
    String? userId,
  }) {
    return DeviceIdentity(
      deviceId: deviceId ?? json['deviceId'] as String,
      platform: platform ?? json['platform'] as String? ?? 'ios',
      signingPublicKey: json['signingPublicKey'] as String,
      agreementPublicKey: json['agreementPublicKey'] as String,
      signingPrivateKey: json['signingPrivateKey'] as String,
      agreementPrivateKey: json['agreementPrivateKey'] as String,
      keyFingerprint: json['keyFingerprint'] as String,
      userId: userId ?? json['userId'] as String?,
    );
  }

  final String deviceId;
  final String platform;
  final String signingPublicKey;
  final String agreementPublicKey;
  final String signingPrivateKey;
  final String agreementPrivateKey;
  final String keyFingerprint;

  /// The account this identity belongs to.
  ///
  /// Null only for identities created before account binding existed; they are
  /// adopted once by the next successful login.
  final String? userId;

  DeviceIdentity copyWith({String? userId}) => DeviceIdentity(
    deviceId: deviceId,
    platform: platform,
    signingPublicKey: signingPublicKey,
    agreementPublicKey: agreementPublicKey,
    signingPrivateKey: signingPrivateKey,
    agreementPrivateKey: agreementPrivateKey,
    keyFingerprint: keyFingerprint,
    userId: userId ?? this.userId,
  );

  Map<String, dynamic> toDeviceJson() => <String, dynamic>{
    'deviceId': deviceId,
    'platform': platform,
    'signingPublicKey': signingPublicKey,
    'agreementPublicKey': agreementPublicKey,
    'keyFingerprint': keyFingerprint,
  };

  Map<String, dynamic> toSecretJson() => <String, dynamic>{
    ...toDeviceJson(),
    'userId': ?userId,
    'signingPrivateKey': signingPrivateKey,
    'agreementPrivateKey': agreementPrivateKey,
  };
}

/// Opaque password-encrypted backup of a device identity.
class DeviceKeyBackup {
  const DeviceKeyBackup({
    required this.salt,
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
    required this.nonce,
    required this.ciphertext,
    required this.mac,
    required this.updatedAt,
  });

  factory DeviceKeyBackup.fromJson(Map<String, dynamic> json) {
    return DeviceKeyBackup(
      salt: json['salt'] as String,
      memoryKiB: (json['memoryKiB'] as num?)?.toInt() ?? 65536,
      iterations: (json['iterations'] as num?)?.toInt() ?? 3,
      parallelism: (json['parallelism'] as num?)?.toInt() ?? 4,
      nonce: json['nonce'] as String,
      ciphertext: json['ciphertext'] as String,
      mac: json['mac'] as String,
      updatedAt:
          DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  final String salt;
  final int memoryKiB;
  final int iterations;
  final int parallelism;
  final String nonce;
  final String ciphertext;
  final String mac;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'v': 1,
    'kdf': 'argon2id',
    'salt': salt,
    'memoryKiB': memoryKiB,
    'iterations': iterations,
    'parallelism': parallelism,
    'nonce': nonce,
    'ciphertext': ciphertext,
    'mac': mac,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };
}

/// Generates, seals, and restores device identity keys.
class IdentityService {
  IdentityService({IdentityKeyStore? keyStore, Random? random})
    : _keyStore = keyStore ?? SecureKeyStore(),
      _random = random ?? Random.secure();

  static const int _memoryKiB = 65536;
  static const int _iterations = 3;
  static const int _parallelism = 4;
  static const int _hashLength = 32;

  final IdentityKeyStore _keyStore;
  final Random _random;

  Future<DeviceIdentity?> load() async {
    final stored = await _keyStore.readIdentity();
    if (stored == null) return null;
    final json = asJson(jsonDecode(stored));
    if (json == null) return null;
    return DeviceIdentity.fromSecretJson(json);
  }

  Future<void> save(DeviceIdentity identity) =>
      _keyStore.writeIdentity(jsonEncode(identity.toSecretJson()));

  /// Removes the stored identity while keeping the install device id.
  Future<void> clearIdentity() => _keyStore.clearIdentity();

  Future<DeviceIdentity> create({
    required String platform,
    String? deviceId,
    String? userId,
  }) async {
    final ed = Ed25519();
    final x = X25519();
    final signing = await ed.newKeyPair();
    final agreement = await x.newKeyPair();
    final signingPrivate = await signing.extractPrivateKeyBytes();
    final agreementPrivate = await agreement.extractPrivateKeyBytes();
    final signingPublic = (await signing.extractPublicKey()).bytes;
    final agreementPublic = (await agreement.extractPublicKey()).bytes;
    final fingerprint = await Sha256().hash(<int>[
      ...signingPublic,
      ...agreementPublic,
    ]);

    return DeviceIdentity(
      deviceId: deviceId ?? generateUuidV4(),
      platform: platform,
      signingPublicKey: base64Encode(signingPublic),
      agreementPublicKey: base64Encode(agreementPublic),
      signingPrivateKey: base64Encode(signingPrivate),
      agreementPrivateKey: base64Encode(agreementPrivate),
      keyFingerprint: base64Encode(fingerprint.bytes),
      userId: userId,
    );
  }

  Future<DeviceKeyBackup> seal({
    required DeviceIdentity identity,
    required String password,
  }) async {
    final salt = _randomBytes(16);
    final keyBytes = await _derive(password, salt);
    final algorithm = AesGcm.with256bits();
    final box = await algorithm.encrypt(
      utf8.encode(jsonEncode(identity.toSecretJson())),
      secretKey: SecretKey(keyBytes),
      nonce: algorithm.newNonce(),
      aad: utf8.encode('sayin-key-backup-v1'),
    );
    return DeviceKeyBackup(
      salt: base64Encode(salt),
      memoryKiB: _memoryKiB,
      iterations: _iterations,
      parallelism: _parallelism,
      nonce: base64Encode(box.nonce),
      ciphertext: base64Encode(box.cipherText),
      mac: base64Encode(box.mac.bytes),
      updatedAt: DateTime.now().toUtc(),
    );
  }

  Future<DeviceIdentity> open({
    required DeviceKeyBackup backup,
    required String password,
    required String platform,
    String? deviceId,
    String? userId,
  }) async {
    final keyBytes = await _derive(password, base64Decode(backup.salt));
    final algorithm = AesGcm.with256bits();
    final box = SecretBox(
      base64Decode(backup.ciphertext),
      nonce: base64Decode(backup.nonce),
      mac: Mac(base64Decode(backup.mac)),
    );
    final clear = await algorithm.decrypt(
      box,
      secretKey: SecretKey(keyBytes),
      aad: utf8.encode('sayin-key-backup-v1'),
    );
    final json = asJson(jsonDecode(utf8.decode(clear)));
    if (json == null) {
      throw const RawLibException(
        code: 'DECODE_ERROR',
        message: 'Key backup did not contain an identity',
      );
    }
    final backupUserId = json['userId'] as String?;
    if (backupUserId != null && userId != null && backupUserId != userId) {
      throw const RawLibException(
        code: 'IDENTITY_MISMATCH',
        message: 'The key backup belongs to a different account',
      );
    }
    return DeviceIdentity.fromSecretJson(
      json,
      platform: platform,
      deviceId: deviceId,
      userId: userId ?? backupUserId,
    );
  }

  Future<List<int>> _derive(String password, List<int> salt) async {
    final algorithm = Argon2id(
      parallelism: _parallelism,
      memory: _memoryKiB,
      iterations: _iterations,
      hashLength: _hashLength,
    );
    final key = await algorithm.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
    return await key.extractBytes();
  }

  List<int> _randomBytes(int length) =>
      List<int>.generate(length, (_) => _random.nextInt(256));
}
