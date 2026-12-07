import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/storage.dart';

import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/core/security/secure_store.dart';
import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/chat/ratchet/ratchet_service.dart';
import 'package:sayin/features/chat/ratchet/raw_ratchet_repository.dart';

class MemoryKeyStore implements IdentityKeyStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<void> clear() async => values.clear();

  @override
  Future<String> ensureDeviceId() async => 'test-device';

  @override
  Future<String?> readDatabaseKey() async => null;

  @override
  Future<String?> readIdentity() async => null;

  @override
  Future<void> writeDatabaseKey(String value) async {}

  @override
  Future<void> writeIdentity(String value) async {}
}

class MemoryLocalDatabase implements LocalDatabase {
  MemoryDocumentStore? _store;

  @override
  Future<RawDocumentStore> open() async {
    return _store ??= await MemoryDocumentStore.open(name: 'ratchet-test');
  }

  @override
  Future<void> close() async {}

  @override
  Future<void> wipe() async {}
}

void main() {
  test('ratchets content-key wraps in both directions', () async {
    final identityService = IdentityService(keyStore: MemoryKeyStore());
    final alice = await identityService.create(
      platform: 'ios',
      deviceId: 'alice-device',
    );
    final bob = await identityService.create(
      platform: 'android',
      deviceId: 'bob-device',
    );
    final aliceRatchet = RatchetService(
      repository: RawRatchetRepository(database: MemoryLocalDatabase()),
    );
    final bobRatchet = RatchetService(
      repository: RawRatchetRepository(database: MemoryLocalDatabase()),
    );

    final firstKey = <int>[1, 2, 3, 4];
    final first = await aliceRatchet.wrapContentKey(
      identity: alice,
      selfUserId: 'alice',
      peerUserId: 'bob',
      peerDeviceId: bob.deviceId,
      peerFingerprint: bob.keyFingerprint,
      peerAgreementPublicKey: bob.agreementPublicKey,
      chatId: 'chat-1',
      contentKey: firstKey,
    );
    final openedFirst = await bobRatchet.unwrapContentKey(
      identity: bob,
      selfUserId: 'bob',
      peerUserId: 'alice',
      peerDeviceId: alice.deviceId,
      peerFingerprint: alice.keyFingerprint,
      peerAgreementPublicKey: alice.agreementPublicKey,
      chatId: 'chat-1',
      header: first.header,
      nonce: first.nonce,
      ciphertext: first.ciphertext,
      mac: first.mac,
    );
    expect(openedFirst, firstKey);

    final replyKey = <int>[9, 8, 7];
    final reply = await bobRatchet.wrapContentKey(
      identity: bob,
      selfUserId: 'bob',
      peerUserId: 'alice',
      peerDeviceId: alice.deviceId,
      peerFingerprint: alice.keyFingerprint,
      peerAgreementPublicKey: alice.agreementPublicKey,
      chatId: 'chat-1',
      contentKey: replyKey,
    );
    final openedReply = await aliceRatchet.unwrapContentKey(
      identity: alice,
      selfUserId: 'alice',
      peerUserId: 'bob',
      peerDeviceId: bob.deviceId,
      peerFingerprint: bob.keyFingerprint,
      peerAgreementPublicKey: bob.agreementPublicKey,
      chatId: 'chat-1',
      header: reply.header,
      nonce: reply.nonce,
      ciphertext: reply.ciphertext,
      mac: reply.mac,
    );
    expect(openedReply, replyKey);

    final thirdKey = <int>[4, 5, 6];
    final third = await aliceRatchet.wrapContentKey(
      identity: alice,
      selfUserId: 'alice',
      peerUserId: 'bob',
      peerDeviceId: bob.deviceId,
      peerFingerprint: bob.keyFingerprint,
      peerAgreementPublicKey: bob.agreementPublicKey,
      chatId: 'chat-1',
      contentKey: thirdKey,
    );
    expect(third.header.dhPublicKey, isNot(first.header.dhPublicKey));
    final openedThird = await bobRatchet.unwrapContentKey(
      identity: bob,
      selfUserId: 'bob',
      peerUserId: 'alice',
      peerDeviceId: alice.deviceId,
      peerFingerprint: alice.keyFingerprint,
      peerAgreementPublicKey: alice.agreementPublicKey,
      chatId: 'chat-1',
      header: third.header,
      nonce: third.nonce,
      ciphertext: third.ciphertext,
      mac: third.mac,
    );
    expect(openedThird, thirdKey);

    await expectLater(
      bobRatchet.unwrapContentKey(
        identity: bob,
        selfUserId: 'bob',
        peerUserId: 'alice',
        peerDeviceId: alice.deviceId,
        peerFingerprint: alice.keyFingerprint,
        peerAgreementPublicKey: alice.agreementPublicKey,
        chatId: 'chat-1',
        header: third.header,
        nonce: third.nonce,
        ciphertext: third.ciphertext,
        mac: third.mac,
      ),
      throwsA(anything),
    );
  });
}
