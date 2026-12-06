import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';
import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/features/chat/crypto/envelope_service.dart';

void main() {
  test('opens the shared cross-language known-answer vector', () async {
    final file = File('../../packages/contracts/test-vectors/envelope-v1.json');
    final fixture = asJson(jsonDecode(file.readAsStringSync()))!;
    final sender = asJson(fixture['sender'])!;
    final recipient = asJson(fixture['recipient'])!;
    final envelope = MessageEnvelope.fromJson(asJson(fixture['envelope'])!);

    final identity = DeviceIdentity(
      deviceId: recipient['deviceId'] as String,
      platform: 'ios',
      signingPublicKey: recipient['signingPublicKey'] as String,
      agreementPublicKey: recipient['agreementPublicKey'] as String,
      signingPrivateKey: '',
      agreementPrivateKey: recipient['agreementPrivateKey'] as String,
      keyFingerprint: recipient['keyFingerprint'] as String,
    );

    final opened = await EnvelopeService().open(
      envelope: envelope,
      recipientUserId: recipient['userId'] as String,
      recipient: identity,
      senderSigningPublicKey: sender['signingPublicKey'] as String,
    );
    expect(opened.body, fixture['plaintext']);
    expect(opened.id, 'vector-message-1');
    expect(opened.senderUserId, 'vector-sender');
    expect(
      envelope.chatId,
      await EnvelopeService().chatIdFor('vector-sender', 'vector-recipient'),
    );
  });
}
