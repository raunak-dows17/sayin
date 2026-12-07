import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'package:sayin/features/media/domain/media.dart';

/// Encrypts chat media with a one-off AES-256-GCM key.
class MediaCryptoService {
  MediaCryptoService({Random? random}) : _random = random ?? Random.secure();

  final Random _random;

  Future<EncryptedMedia> encrypt(Uint8List bytes) async {
    final key = _randomBytes(32);
    final aes = AesGcm.with256bits();
    final box = await aes.encrypt(
      bytes,
      secretKey: SecretKey(key),
      nonce: aes.newNonce(),
      aad: utf8.encode('sayin-media-v1'),
    );
    return EncryptedMedia(
      ciphertext: Uint8List.fromList(box.cipherText),
      key: base64Encode(key),
      nonce: base64Encode(box.nonce),
      mac: base64Encode(box.mac.bytes),
    );
  }

  Future<Uint8List> decrypt({
    required Uint8List ciphertext,
    required String key,
    required String nonce,
    required String mac,
  }) async {
    final aes = AesGcm.with256bits();
    final clear = await aes.decrypt(
      SecretBox(
        ciphertext,
        nonce: base64Decode(nonce),
        mac: Mac(base64Decode(mac)),
      ),
      secretKey: SecretKey(base64Decode(key)),
      aad: utf8.encode('sayin-media-v1'),
    );
    return Uint8List.fromList(clear);
  }

  List<int> _randomBytes(int length) =>
      List<int>.generate(length, (_) => _random.nextInt(256));
}
