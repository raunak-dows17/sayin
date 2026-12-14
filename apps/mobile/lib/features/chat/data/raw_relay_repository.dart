import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/rawly/rawly_gateway.dart';

import 'package:sayin/features/chat/domain/relay_repository.dart';

/// Rawly-backed relay for encrypted envelopes.
class RawRelayRepository implements RelayRepository {
  RawRelayRepository({required this.rawly});

  final RawlyGateway rawly;

  @override
  Future<void> send({
    required String toUserId,
    required Map<String, dynamic> envelope,
  }) async {
    final result = await rawly.callTarget(
      'Relay:send',
      kind: IntentKind.action,
      input: <String, dynamic>{'toUserId': toUserId, 'envelope': envelope},
    );
    result.unwrap();
  }

  @override
  Future<RelayBatch> pending({int limit = 100}) async {
    final result = await rawly.callTarget(
      'Relay:pending',
      input: <String, dynamic>{'limit': limit},
    );
    final data = asJson(result.unwrap());
    List<Map<String, dynamic>> parse(Object? value) => value is List
        ? <Map<String, dynamic>>[for (final item in value) ?asJson(item)]
        : const <Map<String, dynamic>>[];
    return RelayBatch(
      envelopes: parse(data?['envelopes']),
      dead: parse(data?['dead']),
    );
  }

  @override
  Future<void> ack(List<String> envelopeIds) async {
    if (envelopeIds.isEmpty) return;
    final result = await rawly.callTarget(
      'Relay:ack',
      kind: IntentKind.action,
      input: <String, dynamic>{'envelopeIds': envelopeIds},
    );
    result.unwrap();
  }

  @override
  Future<void> sendReceipt({
    required String toUserId,
    required String envelopeId,
    required String chatId,
    required ReceiptType type,
  }) async {
    final result = await rawly.callTarget(
      'Relay:receipt',
      kind: IntentKind.action,
      input: <String, dynamic>{
        'toUserId': toUserId,
        'envelopeId': envelopeId,
        'chatId': chatId,
        'type': type.name,
        'at': DateTime.now().toUtc().toIso8601String(),
      },
    );
    result.unwrap();
  }

  @override
  Future<List<RelayReceipt>> pendingReceipts({int limit = 50}) async {
    final result = await rawly.callTarget(
      'Relay:receipts',
      input: <String, dynamic>{'limit': limit},
    );
    final data = asJson(result.unwrap());
    final receipts = data?['receipts'];
    if (receipts is! List) return const <RelayReceipt>[];
    return <RelayReceipt>[
      for (final item in receipts)
        if (asJson(item) case final json?) RelayReceipt.fromJson(json),
    ];
  }

  @override
  Future<void> ackReceipts(List<String> receiptIds) async {
    if (receiptIds.isEmpty) return;
    final result = await rawly.callTarget(
      'Relay:receiptAck',
      kind: IntentKind.action,
      input: <String, dynamic>{'receiptIds': receiptIds},
    );
    result.unwrap();
  }

  @override
  Future<void> setTyping({
    required String toUserId,
    required bool typing,
  }) async {
    final result = await rawly.callTarget(
      'Relay:typing',
      kind: IntentKind.action,
      input: <String, dynamic>{'toUserId': toUserId, 'typing': typing},
    );
    result.unwrap();
  }

  @override
  Future<bool> typingStatus(String peerUserId) async {
    final result = await rawly.callTarget(
      'Relay:typingStatus',
      input: <String, dynamic>{'peerUserId': peerUserId},
    );
    final data = asJson(result.unwrap());
    return data?['typing'] == true;
  }
}
