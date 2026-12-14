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
  Future<void> clearDatabaseKey() async {}

  @override
  Future<void> clearIdentity() async {}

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

  test('keeps skipped keys for messages that arrive out of order', () async {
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

    final wraps = <RatchetWrap>[];
    for (var index = 0; index < 3; index++) {
      wraps.add(
        await aliceRatchet.wrapContentKey(
          identity: alice,
          selfUserId: 'alice',
          peerUserId: 'bob',
          peerDeviceId: bob.deviceId,
          peerFingerprint: bob.keyFingerprint,
          peerAgreementPublicKey: bob.agreementPublicKey,
          chatId: 'chat-1',
          contentKey: <int>[index + 1, index + 2, index + 3],
        ),
      );
    }

    Future<List<int>> open(RatchetWrap wrap) {
      return bobRatchet.unwrapContentKey(
        identity: bob,
        selfUserId: 'bob',
        peerUserId: 'alice',
        peerDeviceId: alice.deviceId,
        peerFingerprint: alice.keyFingerprint,
        peerAgreementPublicKey: alice.agreementPublicKey,
        chatId: 'chat-1',
        header: wrap.header,
        nonce: wrap.nonce,
        ciphertext: wrap.ciphertext,
        mac: wrap.mac,
      );
    }

    // The newest message arrives first, then the two earlier messages.
    expect(await open(wraps[2]), <int>[3, 4, 5]);
    expect(await open(wraps[0]), <int>[1, 2, 3]);
    expect(await open(wraps[1]), <int>[2, 3, 4]);

    // A consumed skipped key cannot be replayed.
    await expectLater(open(wraps[0]), throwsA(anything));
  });

  test('opens a late message from an older chain after a DH step', () async {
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

    Future<RatchetWrap> send(
      RatchetService service,
      DeviceIdentity sender,
      String selfUserId,
      DeviceIdentity recipient,
      String peerUserId,
      List<int> contentKey,
    ) {
      return service.wrapContentKey(
        identity: sender,
        selfUserId: selfUserId,
        peerUserId: peerUserId,
        peerDeviceId: recipient.deviceId,
        peerFingerprint: recipient.keyFingerprint,
        peerAgreementPublicKey: recipient.agreementPublicKey,
        chatId: 'chat-1',
        contentKey: contentKey,
      );
    }

    Future<List<int>> open(
      RatchetService service,
      DeviceIdentity recipient,
      String selfUserId,
      DeviceIdentity sender,
      String peerUserId,
      RatchetWrap wrap,
    ) {
      return service.unwrapContentKey(
        identity: recipient,
        selfUserId: selfUserId,
        peerUserId: peerUserId,
        peerDeviceId: sender.deviceId,
        peerFingerprint: sender.keyFingerprint,
        peerAgreementPublicKey: sender.agreementPublicKey,
        chatId: 'chat-1',
        header: wrap.header,
        nonce: wrap.nonce,
        ciphertext: wrap.ciphertext,
        mac: wrap.mac,
      );
    }

    final first = await send(aliceRatchet, alice, 'alice', bob, 'bob', <int>[
      1,
      1,
      1,
    ]);
    final second = await send(aliceRatchet, alice, 'alice', bob, 'bob', <int>[
      2,
      2,
      2,
    ]);

    // Bob sees the second message first, caching the first.
    expect(await open(bobRatchet, bob, 'bob', alice, 'alice', second), <int>[
      2,
      2,
      2,
    ]);

    final reply = await send(bobRatchet, bob, 'bob', alice, 'alice', <int>[
      3,
      3,
      3,
    ]);
    expect(await open(aliceRatchet, alice, 'alice', bob, 'bob', reply), <int>[
      3,
      3,
      3,
    ]);

    final third = await send(aliceRatchet, alice, 'alice', bob, 'bob', <int>[
      4,
      4,
      4,
    ]);
    expect(third.header.dhPublicKey, isNot(second.header.dhPublicKey));
    expect(await open(bobRatchet, bob, 'bob', alice, 'alice', third), <int>[
      4,
      4,
      4,
    ]);

    // The first message still opens from the cache after the new chain.
    expect(await open(bobRatchet, bob, 'bob', alice, 'alice', first), <int>[
      1,
      1,
      1,
    ]);
  });
}
