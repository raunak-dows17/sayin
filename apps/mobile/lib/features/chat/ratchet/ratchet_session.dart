// Factories stay beside the serialization members they mirror.
// ignore_for_file: sort_constructors_first

import 'package:raw_lib/raw_lib.dart';

/// One per-device double-ratchet state.
class RatchetSession {
  const RatchetSession({
    required this.peerUserId,
    required this.peerDeviceId,
    required this.peerFingerprint,
    required this.chatId,
    required this.rootKey,
    required this.localPrivateKey,
    required this.localPublicKey,
    required this.remotePublicKey,
    this.sendChainKey,
    this.recvChainKey,
    this.sendCount = 0,
    this.recvCount = 0,
    this.previousChainLength = 0,
    this.skippedMessageKeys = const <String, String>{},
  });

  final String peerUserId;
  final String peerDeviceId;
  final String peerFingerprint;
  final String chatId;
  final String rootKey;
  final String localPrivateKey;
  final String localPublicKey;
  final String remotePublicKey;
  final String? sendChainKey;
  final String? recvChainKey;
  final int sendCount;
  final int recvCount;
  final int previousChainLength;

  /// Message keys derived for gaps that have not arrived yet.
  ///
  /// Keys are addressed as `<ratchet public key>:<message number>` so a
  /// message from an older chain can still be opened after a newer chain has
  /// started.
  final Map<String, String> skippedMessageKeys;

  String get id => '$peerUserId:$peerDeviceId:$peerFingerprint';

  RatchetSession copyWith({
    String? rootKey,
    String? localPrivateKey,
    String? localPublicKey,
    String? remotePublicKey,
    String? sendChainKey,
    String? recvChainKey,
    int? sendCount,
    int? recvCount,
    int? previousChainLength,
    Map<String, String>? skippedMessageKeys,
  }) {
    return RatchetSession(
      peerUserId: peerUserId,
      peerDeviceId: peerDeviceId,
      peerFingerprint: peerFingerprint,
      chatId: chatId,
      rootKey: rootKey ?? this.rootKey,
      localPrivateKey: localPrivateKey ?? this.localPrivateKey,
      localPublicKey: localPublicKey ?? this.localPublicKey,
      remotePublicKey: remotePublicKey ?? this.remotePublicKey,
      sendChainKey: sendChainKey ?? this.sendChainKey,
      recvChainKey: recvChainKey ?? this.recvChainKey,
      sendCount: sendCount ?? this.sendCount,
      recvCount: recvCount ?? this.recvCount,
      previousChainLength: previousChainLength ?? this.previousChainLength,
      skippedMessageKeys: skippedMessageKeys ?? this.skippedMessageKeys,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'peerUserId': peerUserId,
    'peerDeviceId': peerDeviceId,
    'peerFingerprint': peerFingerprint,
    'chatId': chatId,
    'rootKey': rootKey,
    'localPrivateKey': localPrivateKey,
    'localPublicKey': localPublicKey,
    'remotePublicKey': remotePublicKey,
    'sendChainKey': sendChainKey,
    'recvChainKey': recvChainKey,
    'sendCount': sendCount,
    'recvCount': recvCount,
    'previousChainLength': previousChainLength,
    'skippedMessageKeys': skippedMessageKeys,
  };

  factory RatchetSession.fromJson(Object? json) {
    final data = asJson(json);
    if (data == null) throw const FormatException('Ratchet state is invalid');
    return RatchetSession(
      peerUserId: data['peerUserId'] as String,
      peerDeviceId: data['peerDeviceId'] as String,
      peerFingerprint: data['peerFingerprint'] as String,
      chatId: data['chatId'] as String,
      rootKey: data['rootKey'] as String,
      localPrivateKey: data['localPrivateKey'] as String,
      localPublicKey: data['localPublicKey'] as String,
      remotePublicKey: data['remotePublicKey'] as String,
      sendChainKey: data['sendChainKey']?.toString(),
      recvChainKey: data['recvChainKey']?.toString(),
      sendCount: (data['sendCount'] as num?)?.toInt() ?? 0,
      recvCount: (data['recvCount'] as num?)?.toInt() ?? 0,
      previousChainLength: (data['previousChainLength'] as num?)?.toInt() ?? 0,
      skippedMessageKeys: <String, String>{
        for (final entry
            in (asJson(data['skippedMessageKeys']) ?? const <String, dynamic>{})
                .entries)
          entry.key: entry.value.toString(),
      },
    );
  }
}

/// Persists ratchet state per peer device.
abstract interface class RatchetRepository {
  Future<RatchetSession?> get(String id);

  Future<void> save(RatchetSession session);
}
