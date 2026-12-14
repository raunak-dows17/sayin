import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/storage.dart';

import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/core/security/secure_store.dart';
import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/chat/crypto/envelope_service.dart';
import 'package:sayin/features/chat/ratchet/ratchet_service.dart';
import 'package:sayin/features/chat/ratchet/raw_ratchet_repository.dart';

class MemoryKeyStore implements IdentityKeyStore {
  @override
  Future<void> clear() async {}
  @override
  Future<void> clearDatabaseKey() async {}
  @override
  Future<void> clearIdentity() async {}
  @override
  Future<String> ensureDeviceId() async => 'device';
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
  Future<RawDocumentStore> open() async =>
      _store ??= await MemoryDocumentStore.open(name: 'ratchet-envelope-test');

  @override
  Future<void> close() async {}
  @override
  Future<void> wipe() async {}
}

void main() {
  test('seals and opens messages through the double ratchet', () async {
    final identities = IdentityService(keyStore: MemoryKeyStore());
    final alice = await identities.create(
      platform: 'ios',
      deviceId: 'alice-device',
    );
    final bob = await identities.create(
      platform: 'android',
      deviceId: 'bob-device',
    );
    final aliceService = EnvelopeService(
      ratchet: RatchetService(
        repository: RawRatchetRepository(database: MemoryLocalDatabase()),
      ),
    );
    final bobService = EnvelopeService(
      ratchet: RatchetService(
        repository: RawRatchetRepository(database: MemoryLocalDatabase()),
      ),
    );

    final first = await aliceService.seal(
      sender: alice,
      senderUserId: 'alice',
      recipients: <RecipientDevice>[
        RecipientDevice(
          userId: 'bob',
          deviceId: bob.deviceId,
          agreementPublicKey: bob.agreementPublicKey,
          keyFingerprint: bob.keyFingerprint,
        ),
      ],
      plaintext: 'first',
      id: 'm1',
      sentAt: DateTime.utc(2026),
    );
    expect(first.wraps.single.ratchetN, 0);
    final openedFirst = await bobService.open(
      envelope: first,
      recipientUserId: 'bob',
      recipient: bob,
      senderSigningPublicKey: alice.signingPublicKey,
      senderAgreementPublicKey: alice.agreementPublicKey,
    );
    expect(openedFirst.body, 'first');

    final reply = await bobService.seal(
      sender: bob,
      senderUserId: 'bob',
      recipients: <RecipientDevice>[
        RecipientDevice(
          userId: 'alice',
          deviceId: alice.deviceId,
          agreementPublicKey: alice.agreementPublicKey,
          keyFingerprint: alice.keyFingerprint,
        ),
      ],
      plaintext: 'reply',
      id: 'm2',
      sentAt: DateTime.utc(2026).add(const Duration(minutes: 1)),
    );
    final openedReply = await aliceService.open(
      envelope: reply,
      recipientUserId: 'alice',
      recipient: alice,
      senderSigningPublicKey: bob.signingPublicKey,
      senderAgreementPublicKey: bob.agreementPublicKey,
    );
    expect(openedReply.body, 'reply');

    final third = await aliceService.seal(
      sender: alice,
      senderUserId: 'alice',
      recipients: <RecipientDevice>[
        RecipientDevice(
          userId: 'bob',
          deviceId: bob.deviceId,
          agreementPublicKey: bob.agreementPublicKey,
          keyFingerprint: bob.keyFingerprint,
        ),
      ],
      plaintext: 'third',
      id: 'm3',
      sentAt: DateTime.utc(2026).add(const Duration(minutes: 2)),
    );
    final openedThird = await bobService.open(
      envelope: third,
      recipientUserId: 'bob',
      recipient: bob,
      senderSigningPublicKey: alice.signingPublicKey,
      senderAgreementPublicKey: alice.agreementPublicKey,
    );
    expect(openedThird.body, 'third');
  });
}
