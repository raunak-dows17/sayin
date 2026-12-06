/// Sends and acknowledges opaque message envelopes.
abstract interface class RelayRepository {
  Future<void> send({
    required String toUserId,
    required Map<String, dynamic> envelope,
  });

  Future<List<Map<String, dynamic>>> pending({int limit = 50});

  Future<void> ack(List<String> envelopeIds);
}
