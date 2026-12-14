import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';
import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/core/security/secure_store.dart';
import 'package:sayin/features/chat/crypto/envelope_service.dart';

class MemoryIdentityKeyStore implements IdentityKeyStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<void> clear() async => values.clear();

  @override
  Future<void> clearDatabaseKey() async => values.remove('db');

  @override
  Future<void> clearIdentity() async => values.remove('identity');

  @override
  Future<String> ensureDeviceId() async =>
      values.putIfAbsent('device', () => 'test-device');

  @override
  Future<String?> readDatabaseKey() async => values['db'];

  @override
  Future<String?> readIdentity() async => values['identity'];

  @override
  Future<void> writeDatabaseKey(String value) async => values['db'] = value;

  @override
  Future<void> writeIdentity(String value) async => values['identity'] = value;
}

void main() {
  test('seals and opens a text envelope', () async {
    final identityService = IdentityService(keyStore: MemoryIdentityKeyStore());
    final sender = await identityService.create(
      platform: 'ios',
      deviceId: 'sender-device',
    );
    final recipient = await identityService.create(
      platform: 'android',
      deviceId: 'recipient-device',
    );
    final envelopes = EnvelopeService();

    final envelope = await envelopes.seal(
      sender: sender,
      senderUserId: 'user-a',
      recipients: <RecipientDevice>[
        RecipientDevice(
          userId: 'user-b',
          deviceId: recipient.deviceId,
          agreementPublicKey: recipient.agreementPublicKey,
          keyFingerprint: recipient.keyFingerprint,
        ),
      ],
      plaintext: 'hello, end-to-end world',
      id: 'message-1',
      sentAt: DateTime.utc(2026),
    );

    expect(envelope.id, 'message-1');
    expect(envelope.chatId, await envelopes.chatIdFor('user-b', 'user-a'));
    expect(envelope.wraps.single.deviceId, recipient.deviceId);

    final opened = await envelopes.open(
      envelope: envelope,
      recipientUserId: 'user-b',
      recipient: recipient,
      senderSigningPublicKey: sender.signingPublicKey,
    );
    expect(opened.body, 'hello, end-to-end world');
    expect(opened.senderUserId, 'user-a');
    expect(opened.chatId, envelope.chatId);
  });

  test('rejects a tampered signature and the wrong device', () async {
    final identityService = IdentityService(keyStore: MemoryIdentityKeyStore());
    final sender = await identityService.create(platform: 'ios');
    final recipient = await identityService.create(platform: 'android');
    final other = await identityService.create(platform: 'android');
    final envelopes = EnvelopeService();

    final envelope = await envelopes.seal(
      sender: sender,
      senderUserId: 'a',
      recipients: <RecipientDevice>[
        RecipientDevice(
          userId: 'b',
          deviceId: recipient.deviceId,
          agreementPublicKey: recipient.agreementPublicKey,
          keyFingerprint: recipient.keyFingerprint,
        ),
      ],
      plaintext: 'secret',
    );

    final tampered = MessageEnvelope(
      id: envelope.id,
      chatId: envelope.chatId,
      sender: envelope.sender,
      sentAt: envelope.sentAt,
      payload: envelope.payload,
      wraps: envelope.wraps,
      signature: base64Encode(List<int>.filled(64, 1)),
    );
    await expectLater(
      envelopes.open(
        envelope: tampered,
        recipientUserId: 'b',
        recipient: recipient,
        senderSigningPublicKey: sender.signingPublicKey,
      ),
      throwsA(isA<RawLibException>()),
    );

    await expectLater(
      envelopes.open(
        envelope: envelope,
        recipientUserId: 'b',
        recipient: other,
        senderSigningPublicKey: sender.signingPublicKey,
      ),
      throwsA(isA<RawLibException>()),
    );
  });
}
