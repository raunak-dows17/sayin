import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';
import 'package:raw_lib/storage.dart';

import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/media/data/media_crypto.dart';
import 'package:sayin/features/media/data/raw_media_repository.dart';
import 'package:sayin/features/media/domain/media.dart';

class MemoryLocalDatabase implements LocalDatabase {
  MemoryDocumentStore? _store;

  @override
  Future<RawDocumentStore> open() async {
    return _store ??= await MemoryDocumentStore.open(name: 'media-test');
  }

  @override
  Future<void> close() async {}

  @override
  Future<void> wipe() async {}
}

void main() {
  test('encrypts and decrypts media with a one-off key', () async {
    final service = MediaCryptoService();
    final original = Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6]);
    final encrypted = await service.encrypt(original);
    expect(encrypted.ciphertext, isNot(original));

    final clear = await service.decrypt(
      ciphertext: encrypted.ciphertext,
      key: encrypted.key,
      nonce: encrypted.nonce,
      mac: encrypted.mac,
    );
    expect(clear, original);

    await expectLater(
      service.decrypt(
        ciphertext: encrypted.ciphertext,
        key: encrypted.key,
        nonce: encrypted.nonce,
        mac: encrypted.mac,
      ),
      completes,
    );

    final other = await service.encrypt(original);
    await expectLater(
      service.decrypt(
        ciphertext: encrypted.ciphertext,
        key: other.key,
        nonce: encrypted.nonce,
        mac: encrypted.mac,
      ),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('stores decrypted media in SQLCipher-backed collections', () async {
    final repository = RawMediaRepository(database: MemoryLocalDatabase());
    final media = LocalMedia(
      id: 'media-1',
      kind: MediaKind.video,
      mimeType: 'video/mp4',
      size: 3,
      data: 'AQID',
      createdAt: DateTime.utc(2026),
    );
    await repository.save(media);
    final stored = await repository.get('media-1');
    expect(stored?.kind, MediaKind.video);
    expect(stored?.bytes, <int>[1, 2, 3]);
    await repository.delete('media-1');
    expect(await repository.get('media-1'), isNull);
  });
}
