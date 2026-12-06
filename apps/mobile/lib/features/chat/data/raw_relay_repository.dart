import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/chat/domain/relay_repository.dart';

/// Rawly-backed relay for encrypted envelopes.
class RawRelayRepository implements RelayRepository {
  RawRelayRepository({required this.client});

  final RawLibClient client;

  @override
  Future<void> send({
    required String toUserId,
    required Map<String, dynamic> envelope,
  }) async {
    final result = await client.rawly.callTarget(
      'Relay:send',
      kind: IntentKind.action,
      input: <String, dynamic>{'toUserId': toUserId, 'envelope': envelope},
    );
    result.unwrap();
  }

  @override
  Future<List<Map<String, dynamic>>> pending({int limit = 50}) async {
    final result = await client.rawly.callTarget(
      'Relay:pending',
      input: <String, dynamic>{'limit': limit},
    );
    final data = asJson(result.unwrap());
    final envelopes = data?['envelopes'];
    if (envelopes is! List) return const <Map<String, dynamic>>[];
    return <Map<String, dynamic>>[for (final item in envelopes) ?asJson(item)];
  }

  @override
  Future<void> ack(List<String> envelopeIds) async {
    if (envelopeIds.isEmpty) return;
    final result = await client.rawly.callTarget(
      'Relay:ack',
      kind: IntentKind.action,
      input: <String, dynamic>{'envelopeIds': envelopeIds},
    );
    result.unwrap();
  }
}
