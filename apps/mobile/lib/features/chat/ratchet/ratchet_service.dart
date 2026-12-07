import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/features/chat/ratchet/ratchet_session.dart';

class RatchetHeader {
  const RatchetHeader({
    required this.dhPublicKey,
    required this.n,
    required this.pn,
  });

  final String dhPublicKey;
  final int n;
  final int pn;
}

class RatchetWrap {
  const RatchetWrap({
    required this.header,
    required this.nonce,
    required this.ciphertext,
    required this.mac,
  });

  final RatchetHeader header;
  final String nonce;
  final String ciphertext;
  final String mac;
}

class _ChainStep {
  const _ChainStep(this.messageKey, this.nextChainKey);

  final SecretKey messageKey;
  final String nextChainKey;
}

/// A per-device double ratchet for content-key wraps.
///
/// Each message advances a symmetric chain and carries the sender's current
/// X25519 ratchet public key. Receiving a new ratchet key performs a DH step
/// and rotates the local ratchet key. The content key itself never changes
/// format; only its per-device wrap is ratcheted.
class RatchetService {
  RatchetService({required this.repository});

  final RatchetRepository repository;

  Future<RatchetWrap> wrapContentKey({
    required DeviceIdentity identity,
    required String selfUserId,
    required String peerUserId,
    required String peerDeviceId,
    required String peerFingerprint,
    required String peerAgreementPublicKey,
    required String chatId,
    required List<int> contentKey,
  }) async {
    var session = await repository.get(
      _id(peerUserId, peerDeviceId, peerFingerprint),
    );
    if (session == null || session.chatId != chatId) {
      final local = await X25519().newKeyPair();
      final root = await _initialRoot(
        identity: identity,
        peerAgreementPublicKey: peerAgreementPublicKey,
        chatId: chatId,
      );
      session = RatchetSession(
        peerUserId: peerUserId,
        peerDeviceId: peerDeviceId,
        peerFingerprint: peerFingerprint,
        chatId: chatId,
        rootKey: root,
        localPrivateKey: base64Encode(await local.extractPrivateKeyBytes()),
        localPublicKey: base64Encode((await local.extractPublicKey()).bytes),
        remotePublicKey: peerAgreementPublicKey,
      );
    }

    var rootKey = session.rootKey;
    var sendChain = session.sendChainKey;
    if (sendChain == null) {
      final mixed = await _mix(
        rootKey,
        await _dh(session.localPrivateKey, session.remotePublicKey),
      );
      rootKey = mixed.rootKey;
      sendChain = mixed.chainKey;
    }

    final step = await _chainStep(sendChain);
    final header = RatchetHeader(
      dhPublicKey: session.localPublicKey,
      n: session.sendCount,
      pn: session.previousChainLength,
    );
    final aes = AesGcm.with256bits();
    final box = await aes.encrypt(
      contentKey,
      secretKey: step.messageKey,
      nonce: aes.newNonce(),
      aad: _aad(
        chatId: chatId,
        selfUserId: selfUserId,
        peerUserId: peerUserId,
        peerDeviceId: peerDeviceId,
        header: header,
      ),
    );
    await repository.save(
      session.copyWith(
        rootKey: rootKey,
        sendChainKey: step.nextChainKey,
        sendCount: session.sendCount + 1,
      ),
    );
    return RatchetWrap(
      header: header,
      nonce: base64Encode(box.nonce),
      ciphertext: base64Encode(box.cipherText),
      mac: base64Encode(box.mac.bytes),
    );
  }

  Future<List<int>> unwrapContentKey({
    required DeviceIdentity identity,
    required String selfUserId,
    required String peerUserId,
    required String peerDeviceId,
    required String peerFingerprint,
    required String peerAgreementPublicKey,
    required String chatId,
    required RatchetHeader header,
    required String nonce,
    required String ciphertext,
    required String mac,
  }) async {
    var session = await repository.get(
      _id(peerUserId, peerDeviceId, peerFingerprint),
    );
    if (session == null || session.chatId != chatId) {
      session = RatchetSession(
        peerUserId: peerUserId,
        peerDeviceId: peerDeviceId,
        peerFingerprint: peerFingerprint,
        chatId: chatId,
        rootKey: await _initialRoot(
          identity: identity,
          peerAgreementPublicKey: peerAgreementPublicKey,
          chatId: chatId,
        ),
        localPrivateKey: identity.agreementPrivateKey,
        localPublicKey: identity.agreementPublicKey,
        remotePublicKey: peerAgreementPublicKey,
      );
    }

    var rootKey = session.rootKey;
    var recvChain = session.recvChainKey;
    var sendChain = session.sendChainKey;
    var remotePublicKey = session.remotePublicKey;
    var localPrivateKey = session.localPrivateKey;
    var localPublicKey = session.localPublicKey;
    var sendCount = session.sendCount;
    var recvCount = session.recvCount;
    var previousChainLength = session.previousChainLength;
    final skipped = Map<String, String>.of(session.skippedMessageKeys);

    // A delayed message from an older chain is opened from the skipped-key
    // cache instead of incorrectly performing another DH step.
    final skippedId = _skippedId(header.dhPublicKey, header.n);
    final cachedKey = skipped.remove(skippedId);
    if (cachedKey != null) {
      final clear = await _decrypt(
        identity: identity,
        selfUserId: selfUserId,
        peerUserId: peerUserId,
        chatId: chatId,
        header: header,
        nonce: nonce,
        ciphertext: ciphertext,
        mac: mac,
        messageKey: SecretKey(base64Decode(cachedKey)),
      );
      await repository.save(session.copyWith(skippedMessageKeys: skipped));
      return clear;
    }

    if (header.dhPublicKey != remotePublicKey) {
      // Keep the unused tail of the chain we are leaving so late messages can
      // still be decrypted after the new chain starts.
      if (recvChain != null) {
        var oldChain = recvChain;
        for (var index = recvCount; index < header.pn; index++) {
          final step = await _chainStep(oldChain);
          await _rememberSkipped(
            skipped,
            remotePublicKey,
            index,
            step.messageKey,
          );
          oldChain = step.nextChainKey;
        }
      }

      final mixed = await _mix(
        rootKey,
        await _dh(localPrivateKey, header.dhPublicKey),
      );
      rootKey = mixed.rootKey;
      recvChain = mixed.chainKey;
      remotePublicKey = header.dhPublicKey;
      recvCount = 0;

      final nextLocal = await X25519().newKeyPair();
      final nextMixed = await _mix(
        rootKey,
        await _dh(
          base64Encode(await nextLocal.extractPrivateKeyBytes()),
          remotePublicKey,
        ),
      );
      rootKey = nextMixed.rootKey;
      sendChain = nextMixed.chainKey;
      localPrivateKey = base64Encode(await nextLocal.extractPrivateKeyBytes());
      localPublicKey = base64Encode((await nextLocal.extractPublicKey()).bytes);
      // The peer needs the old sending-chain length to fill its own skip
      // cache when this header arrives.
      previousChainLength = sendCount;
      sendCount = 0;
    }

    if (recvChain == null) {
      throw const RawLibException(
        code: 'DECODE_ERROR',
        message: 'Ratchet receive chain is missing',
      );
    }
    if (header.n < recvCount) {
      throw const RawLibException(
        code: 'CONFLICT',
        message: 'Ratchet message has already been used',
      );
    }

    var chain = recvChain;
    SecretKey? messageKey;
    for (var index = recvCount; index <= header.n; index++) {
      final step = await _chainStep(chain);
      if (index == header.n) {
        messageKey = step.messageKey;
      } else {
        await _rememberSkipped(
          skipped,
          remotePublicKey,
          index,
          step.messageKey,
        );
      }
      chain = step.nextChainKey;
    }
    if (messageKey == null) {
      throw const RawLibException(
        code: 'DECODE_ERROR',
        message: 'Ratchet message key is missing',
      );
    }

    final clear = await _decrypt(
      identity: identity,
      selfUserId: selfUserId,
      peerUserId: peerUserId,
      chatId: chatId,
      header: header,
      nonce: nonce,
      ciphertext: ciphertext,
      mac: mac,
      messageKey: messageKey,
    );

    await repository.save(
      RatchetSession(
        peerUserId: peerUserId,
        peerDeviceId: peerDeviceId,
        peerFingerprint: peerFingerprint,
        chatId: chatId,
        rootKey: rootKey,
        localPrivateKey: localPrivateKey,
        localPublicKey: localPublicKey,
        remotePublicKey: remotePublicKey,
        sendChainKey: sendChain,
        recvChainKey: chain,
        sendCount: sendCount,
        recvCount: header.n + 1,
        previousChainLength: previousChainLength,
        skippedMessageKeys: skipped,
      ),
    );
    return clear;
  }

  static const int _maxSkippedMessageKeys = 2000;

  String _skippedId(String dhPublicKey, int n) => '$dhPublicKey:$n';

  Future<void> _rememberSkipped(
    Map<String, String> skipped,
    String dhPublicKey,
    int n,
    SecretKey messageKey,
  ) async {
    if (skipped.length >= _maxSkippedMessageKeys) {
      skipped.remove(skipped.keys.first);
    }
    skipped[_skippedId(dhPublicKey, n)] = base64Encode(
      await messageKey.extractBytes(),
    );
  }

  Future<List<int>> _decrypt({
    required DeviceIdentity identity,
    required String selfUserId,
    required String peerUserId,
    required String chatId,
    required RatchetHeader header,
    required String nonce,
    required String ciphertext,
    required String mac,
    required SecretKey messageKey,
  }) {
    final aes = AesGcm.with256bits();
    return aes.decrypt(
      SecretBox(
        base64Decode(ciphertext),
        nonce: base64Decode(nonce),
        mac: Mac(base64Decode(mac)),
      ),
      secretKey: messageKey,
      aad: _aad(
        chatId: chatId,
        selfUserId: peerUserId,
        peerUserId: selfUserId,
        peerDeviceId: identity.deviceId,
        header: header,
      ),
    );
  }

  String _id(String user, String device, String fingerprint) =>
      '$user:$device:$fingerprint';

  Future<String> _initialRoot({
    required DeviceIdentity identity,
    required String peerAgreementPublicKey,
    required String chatId,
  }) async {
    final shared = await _dh(
      identity.agreementPrivateKey,
      peerAgreementPublicKey,
    );
    return await _hkdf(
      ikm: await shared.extractBytes(),
      salt: utf8.encode(chatId),
      info: 'sayin-ratchet-init',
      length: 32,
    );
  }

  Future<SecretKey> _dh(String privateKey, String publicKey) async {
    final own = await X25519().newKeyPairFromSeed(base64Decode(privateKey));
    final remote = SimplePublicKey(
      base64Decode(publicKey),
      type: KeyPairType.x25519,
    );
    return await X25519().sharedSecretKey(
      keyPair: own,
      remotePublicKey: remote,
    );
  }

  Future<({String rootKey, String chainKey})> _mix(
    String rootKey,
    SecretKey shared,
  ) async {
    final root = base64Decode(rootKey);
    final ikm = await shared.extractBytes();
    return (
      rootKey: await _hkdf(
        ikm: ikm,
        salt: root,
        info: 'sayin-ratchet-root',
        length: 32,
      ),
      chainKey: await _hkdf(
        ikm: ikm,
        salt: root,
        info: 'sayin-ratchet-chain',
        length: 32,
      ),
    );
  }

  Future<_ChainStep> _chainStep(String chainKey) async {
    final chain = base64Decode(chainKey);
    final message = await _hkdf(
      ikm: chain,
      salt: utf8.encode('sayin-ratchet-message'),
      info: 'sayin-ratchet-message',
      length: 32,
    );
    final next = await _hkdf(
      ikm: chain,
      salt: utf8.encode('sayin-ratchet-next'),
      info: 'sayin-ratchet-chain',
      length: 32,
    );
    return _ChainStep(SecretKey(base64Decode(message)), next);
  }

  Future<String> _hkdf({
    required List<int> ikm,
    required List<int> salt,
    required String info,
    required int length,
  }) async {
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: length);
    final key = await hkdf.deriveKey(
      secretKey: SecretKey(ikm),
      nonce: salt,
      info: utf8.encode(info),
    );
    return base64Encode(await key.extractBytes());
  }

  List<int> _aad({
    required String chatId,
    required String selfUserId,
    required String peerUserId,
    required String peerDeviceId,
    required RatchetHeader header,
  }) {
    return utf8.encode(
      'sayin-ratchet-wrap-v1|$chatId|$selfUserId|$peerUserId|'
      '$peerDeviceId|${header.dhPublicKey}|${header.n}|${header.pn}',
    );
  }
}
