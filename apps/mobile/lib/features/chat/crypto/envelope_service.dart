// Factories stay beside the serialization members they mirror.
// ignore_for_file: sort_constructors_first

import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/features/chat/ratchet/ratchet_service.dart';

class EnvelopeSender {
  const EnvelopeSender({
    required this.userId,
    required this.deviceId,
    required this.keyFingerprint,
  });

  final String userId;
  final String deviceId;
  final String keyFingerprint;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'userId': userId,
    'deviceId': deviceId,
    'keyFingerprint': keyFingerprint,
  };

  factory EnvelopeSender.fromJson(Map<String, dynamic> json) => EnvelopeSender(
    userId: json['userId'] as String,
    deviceId: json['deviceId'] as String,
    keyFingerprint: json['keyFingerprint'] as String,
  );
}

class EnvelopePayload {
  const EnvelopePayload({
    required this.nonce,
    required this.ciphertext,
    required this.mac,
  });

  final String nonce;
  final String ciphertext;
  final String mac;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'nonce': nonce,
    'ciphertext': ciphertext,
    'mac': mac,
  };

  factory EnvelopePayload.fromJson(Map<String, dynamic> json) =>
      EnvelopePayload(
        nonce: json['nonce'] as String,
        ciphertext: json['ciphertext'] as String,
        mac: json['mac'] as String,
      );
}

class EnvelopeWrap {
  const EnvelopeWrap({
    required this.userId,
    required this.deviceId,
    required this.ephemeralPublicKey,
    required this.salt,
    required this.nonce,
    required this.ciphertext,
    required this.mac,
    this.ratchetN,
    this.ratchetPn,
  });

  final String userId;
  final String deviceId;
  final String ephemeralPublicKey;
  final String salt;
  final String nonce;
  final String ciphertext;
  final String mac;
  final int? ratchetN;
  final int? ratchetPn;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'userId': userId,
    'deviceId': deviceId,
    'ephemeralPublicKey': ephemeralPublicKey,
    'salt': salt,
    'nonce': nonce,
    'ciphertext': ciphertext,
    'mac': mac,
    if (ratchetN != null) 'n': ratchetN,
    if (ratchetPn != null) 'pn': ratchetPn,
  };

  factory EnvelopeWrap.fromJson(Map<String, dynamic> json) => EnvelopeWrap(
    userId: json['userId'] as String,
    deviceId: json['deviceId'] as String,
    ephemeralPublicKey: json['ephemeralPublicKey'] as String,
    salt: json['salt'] as String,
    nonce: json['nonce'] as String,
    ciphertext: json['ciphertext'] as String,
    mac: json['mac'] as String,
    ratchetN: (json['n'] as num?)?.toInt(),
    ratchetPn: (json['pn'] as num?)?.toInt(),
  );
}

/// One recipient device that can open the content key.
class RecipientDevice {
  const RecipientDevice({
    required this.userId,
    required this.deviceId,
    required this.agreementPublicKey,
    required this.keyFingerprint,
  });

  final String userId;
  final String deviceId;
  final String agreementPublicKey;
  final String keyFingerprint;
}

/// End-to-end encrypted message envelope.
class MessageEnvelope {
  const MessageEnvelope({
    required this.id,
    required this.chatId,
    required this.sender,
    required this.sentAt,
    required this.payload,
    required this.wraps,
    required this.signature,
  });

  final String id;
  final String chatId;
  final EnvelopeSender sender;
  final String sentAt;
  final EnvelopePayload payload;
  final List<EnvelopeWrap> wraps;
  final String signature;

  Map<String, dynamic> unsignedJson() => <String, dynamic>{
    'v': 1,
    'id': id,
    'chatId': chatId,
    'sender': sender.toJson(),
    'sentAt': sentAt,
    'payload': payload.toJson(),
    'wraps': wraps.map((wrap) => wrap.toJson()).toList(),
  };

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...unsignedJson(),
    'signature': signature,
  };

  factory MessageEnvelope.fromJson(Map<String, dynamic> json) {
    return MessageEnvelope(
      id: json['id'] as String,
      chatId: json['chatId'] as String,
      sender: EnvelopeSender.fromJson(asJson(json['sender'])!),
      sentAt: json['sentAt'] as String,
      payload: EnvelopePayload.fromJson(asJson(json['payload'])!),
      wraps: <EnvelopeWrap>[
        for (final item in json['wraps'] as List)
          EnvelopeWrap.fromJson(asJson(item)!),
      ],
      signature: json['signature'] as String,
    );
  }
}

class OpenedMessage {
  const OpenedMessage({
    required this.id,
    required this.chatId,
    required this.senderUserId,
    required this.sentAt,
    required this.payload,
  });

  final String id;
  final String chatId;
  final String senderUserId;
  final String sentAt;
  final Map<String, dynamic> payload;

  String get type => payload['type']?.toString() ?? 'text';
  String get body => payload['body']?.toString() ?? '';
}

/// Creates and opens Sayin v1 message envelopes.
class EnvelopeService {
  EnvelopeService({Random? random, this.ratchet})
    : _random = random ?? Random.secure();

  final Random _random;
  final RatchetService? ratchet;

  Future<String> chatIdFor(String firstUserId, String secondUserId) async {
    final ids = <String>[firstUserId, secondUserId]..sort();
    final digest = await Sha256().hash(
      utf8.encode('sayin-chat-v1|${ids.join('|')}'),
    );
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  Future<MessageEnvelope> seal({
    required DeviceIdentity sender,
    required String senderUserId,
    required List<RecipientDevice> recipients,
    required String plaintext,
    String? id,
    DateTime? sentAt,
  }) {
    return sealPayload(
      sender: sender,
      senderUserId: senderUserId,
      recipients: recipients,
      payload: <String, dynamic>{'type': 'text', 'body': plaintext},
      id: id,
      sentAt: sentAt,
    );
  }

  Future<MessageEnvelope> sealPayload({
    required DeviceIdentity sender,
    required String senderUserId,
    required List<RecipientDevice> recipients,
    required Map<String, dynamic> payload,
    String? id,
    DateTime? sentAt,
  }) async {
    if (recipients.isEmpty) {
      throw const RawLibException(
        code: 'VALIDATION_FAILED',
        message: 'At least one recipient device is required',
      );
    }
    final messageId = id ?? generateUuidV4();
    final recipientUserId = recipients.first.userId;
    final chatId = await chatIdFor(senderUserId, recipientUserId);
    final timestamp = (sentAt ?? DateTime.now().toUtc())
        .toUtc()
        .toIso8601String();

    final contentKey = _randomBytes(32);
    final aes = AesGcm.with256bits();
    final payloadBox = await aes.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: SecretKey(contentKey),
      nonce: aes.newNonce(),
      aad: utf8.encode(
        'sayin-payload-v1|$chatId|$senderUserId|$messageId|$timestamp',
      ),
    );

    final wraps = <EnvelopeWrap>[];
    for (final recipient in recipients) {
      if (recipient.userId != recipientUserId) {
        throw const RawLibException(
          code: 'VALIDATION_FAILED',
          message: 'All recipient devices must belong to one user',
        );
      }
      final service = ratchet;
      if (service != null) {
        final wrapped = await service.wrapContentKey(
          identity: sender,
          selfUserId: senderUserId,
          peerUserId: recipient.userId,
          peerDeviceId: recipient.deviceId,
          peerFingerprint: recipient.keyFingerprint,
          peerAgreementPublicKey: recipient.agreementPublicKey,
          chatId: chatId,
          contentKey: contentKey,
        );
        wraps.add(
          EnvelopeWrap(
            userId: recipient.userId,
            deviceId: recipient.deviceId,
            ephemeralPublicKey: wrapped.header.dhPublicKey,
            salt: base64Encode(_randomBytes(16)),
            nonce: wrapped.nonce,
            ciphertext: wrapped.ciphertext,
            mac: wrapped.mac,
            ratchetN: wrapped.header.n,
            ratchetPn: wrapped.header.pn,
          ),
        );
        continue;
      }

      final ephemeral = await X25519().newKeyPair();
      final ephemeralPublic = (await ephemeral.extractPublicKey()).bytes;
      final recipientPublic = SimplePublicKey(
        base64Decode(recipient.agreementPublicKey),
        type: KeyPairType.x25519,
      );
      final shared = await X25519().sharedSecretKey(
        keyPair: ephemeral,
        remotePublicKey: recipientPublic,
      );
      final salt = _randomBytes(16);
      final wrapKey = await _deriveWrapKey(shared, salt);
      final wrapBox = await aes.encrypt(
        contentKey,
        secretKey: SecretKey(wrapKey),
        nonce: aes.newNonce(),
        aad: utf8.encode(
          'sayin-wrap-v1|${recipient.userId}|${recipient.deviceId}|'
          '${base64Encode(ephemeralPublic)}',
        ),
      );
      wraps.add(
        EnvelopeWrap(
          userId: recipient.userId,
          deviceId: recipient.deviceId,
          ephemeralPublicKey: base64Encode(ephemeralPublic),
          salt: base64Encode(salt),
          nonce: base64Encode(wrapBox.nonce),
          ciphertext: base64Encode(wrapBox.cipherText),
          mac: base64Encode(wrapBox.mac.bytes),
        ),
      );
    }

    final unsigned = <String, dynamic>{
      'v': 1,
      'id': messageId,
      'chatId': chatId,
      'sender': EnvelopeSender(
        userId: senderUserId,
        deviceId: sender.deviceId,
        keyFingerprint: sender.keyFingerprint,
      ).toJson(),
      'sentAt': timestamp,
      'payload': EnvelopePayload(
        nonce: base64Encode(payloadBox.nonce),
        ciphertext: base64Encode(payloadBox.cipherText),
        mac: base64Encode(payloadBox.mac.bytes),
      ).toJson(),
      'wraps': wraps.map((wrap) => wrap.toJson()).toList(),
    };

    final signingKey = await Ed25519().newKeyPairFromSeed(
      base64Decode(sender.signingPrivateKey),
    );
    final signature = await Ed25519().sign(
      utf8.encode('sayin-signature-v1|${stableJsonEncode(unsigned)}'),
      keyPair: signingKey,
    );

    return MessageEnvelope(
      id: messageId,
      chatId: chatId,
      sender: EnvelopeSender(
        userId: senderUserId,
        deviceId: sender.deviceId,
        keyFingerprint: sender.keyFingerprint,
      ),
      sentAt: timestamp,
      payload: EnvelopePayload(
        nonce: base64Encode(payloadBox.nonce),
        ciphertext: base64Encode(payloadBox.cipherText),
        mac: base64Encode(payloadBox.mac.bytes),
      ),
      wraps: wraps,
      signature: base64Encode(signature.bytes),
    );
  }

  Future<OpenedMessage> open({
    required MessageEnvelope envelope,
    required String recipientUserId,
    required DeviceIdentity recipient,
    required String senderSigningPublicKey,
    String? senderAgreementPublicKey,
  }) async {
    final opened = await openPayload(
      envelope: envelope,
      recipientUserId: recipientUserId,
      recipient: recipient,
      senderSigningPublicKey: senderSigningPublicKey,
      senderAgreementPublicKey: senderAgreementPublicKey,
    );
    if (opened.payload['body'] is! String) {
      throw const RawLibException(
        code: 'DECODE_ERROR',
        message: 'Message payload is invalid',
      );
    }
    return opened;
  }

  Future<OpenedMessage> openPayload({
    required MessageEnvelope envelope,
    required String recipientUserId,
    required DeviceIdentity recipient,
    required String senderSigningPublicKey,
    String? senderAgreementPublicKey,
  }) async {
    final signingPublic = SimplePublicKey(
      base64Decode(senderSigningPublicKey),
      type: KeyPairType.ed25519,
    );
    final valid = await Ed25519().verify(
      utf8.encode(
        'sayin-signature-v1|${stableJsonEncode(envelope.unsignedJson())}',
      ),
      signature: Signature(
        base64Decode(envelope.signature),
        publicKey: signingPublic,
      ),
    );
    if (!valid) {
      throw const RawLibException(
        code: 'FORBIDDEN',
        message: 'Message signature is invalid',
      );
    }

    final expectedChatId = await chatIdFor(
      recipientUserId,
      envelope.sender.userId,
    );
    if (expectedChatId != envelope.chatId) {
      throw const RawLibException(
        code: 'VALIDATION_FAILED',
        message: 'Message chat id does not match the participants',
      );
    }

    EnvelopeWrap? wrap;
    for (final item in envelope.wraps) {
      if (item.userId == recipientUserId &&
          item.deviceId == recipient.deviceId) {
        wrap = item;
        break;
      }
    }
    if (wrap == null) {
      throw const RawLibException(
        code: 'NOT_FOUND',
        message: 'No key wrap for this device',
      );
    }

    final aes = AesGcm.with256bits();
    List<int> contentKey;
    if (wrap.ratchetN != null) {
      final service = ratchet;
      if (service == null || senderAgreementPublicKey == null) {
        throw const RawLibException(
          code: 'DECODE_ERROR',
          message: 'Ratchet state or sender key is missing',
        );
      }
      contentKey = await service.unwrapContentKey(
        identity: recipient,
        selfUserId: recipientUserId,
        peerUserId: envelope.sender.userId,
        peerDeviceId: envelope.sender.deviceId,
        peerFingerprint: envelope.sender.keyFingerprint,
        peerAgreementPublicKey: senderAgreementPublicKey,
        chatId: envelope.chatId,
        header: RatchetHeader(
          dhPublicKey: wrap.ephemeralPublicKey,
          n: wrap.ratchetN!,
          pn: wrap.ratchetPn ?? 0,
        ),
        nonce: wrap.nonce,
        ciphertext: wrap.ciphertext,
        mac: wrap.mac,
      );
    } else {
      final private = await X25519().newKeyPairFromSeed(
        base64Decode(recipient.agreementPrivateKey),
      );
      final ephemeralPublic = SimplePublicKey(
        base64Decode(wrap.ephemeralPublicKey),
        type: KeyPairType.x25519,
      );
      final shared = await X25519().sharedSecretKey(
        keyPair: private,
        remotePublicKey: ephemeralPublic,
      );
      final wrapKey = await _deriveWrapKey(shared, base64Decode(wrap.salt));
      contentKey = await aes.decrypt(
        SecretBox(
          base64Decode(wrap.ciphertext),
          nonce: base64Decode(wrap.nonce),
          mac: Mac(base64Decode(wrap.mac)),
        ),
        secretKey: SecretKey(wrapKey),
        aad: utf8.encode(
          'sayin-wrap-v1|${wrap.userId}|${wrap.deviceId}|'
          '${wrap.ephemeralPublicKey}',
        ),
      );
    }
    final payload = await aes.decrypt(
      SecretBox(
        base64Decode(envelope.payload.ciphertext),
        nonce: base64Decode(envelope.payload.nonce),
        mac: Mac(base64Decode(envelope.payload.mac)),
      ),
      secretKey: SecretKey(contentKey),
      aad: utf8.encode(
        'sayin-payload-v1|${envelope.chatId}|'
        '${envelope.sender.userId}|${envelope.id}|${envelope.sentAt}',
      ),
    );
    final json = asJson(jsonDecode(utf8.decode(payload)));
    if (json == null) {
      throw const RawLibException(
        code: 'DECODE_ERROR',
        message: 'Message payload is invalid',
      );
    }
    return OpenedMessage(
      id: envelope.id,
      chatId: envelope.chatId,
      senderUserId: envelope.sender.userId,
      sentAt: envelope.sentAt,
      payload: json,
    );
  }

  Future<List<int>> _deriveWrapKey(SecretKey shared, List<int> salt) async {
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final key = await hkdf.deriveKey(
      secretKey: shared,
      nonce: salt,
      info: utf8.encode('sayin-wrap-v1'),
    );
    return await key.extractBytes();
  }

  List<int> _randomBytes(int length) =>
      List<int>.generate(length, (_) => _random.nextInt(256));
}
