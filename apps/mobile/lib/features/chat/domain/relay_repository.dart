// Factories stay beside the serialization members they mirror.
// ignore_for_file: sort_constructors_first

/// Delivery or read receipt type.
enum ReceiptType {
  delivered,
  read;

  static ReceiptType parse(Object? value) => value == 'read' ? read : delivered;
}

/// One receipt routed to the original sender.
class RelayReceipt {
  const RelayReceipt({
    required this.id,
    required this.envelopeId,
    required this.chatId,
    required this.fromUserId,
    required this.toUserId,
    required this.type,
    required this.at,
  });

  final String id;
  final String envelopeId;
  final String chatId;
  final String fromUserId;
  final String toUserId;
  final ReceiptType type;
  final DateTime at;

  factory RelayReceipt.fromJson(Map<String, dynamic> json) => RelayReceipt(
    id: json['id']?.toString() ?? '',
    envelopeId: json['envelopeId']?.toString() ?? '',
    chatId: json['chatId']?.toString() ?? '',
    fromUserId: json['fromUserId']?.toString() ?? '',
    toUserId: json['toUserId']?.toString() ?? '',
    type: ReceiptType.parse(json['type']),
    at:
        DateTime.tryParse(json['at']?.toString() ?? '')?.toUtc() ??
        DateTime.now().toUtc(),
  );
}

/// One pending poll: deliverable envelopes plus ones to quarantine.
class RelayBatch {
  const RelayBatch({
    this.envelopes = const <Map<String, dynamic>>[],
    this.dead = const <Map<String, dynamic>>[],
  });

  final List<Map<String, dynamic>> envelopes;

  /// Envelopes that exceeded the server's delivery attempts. Ack and drop.
  final List<Map<String, dynamic>> dead;
}

/// Sends and acknowledges opaque message envelopes and control events.
abstract interface class RelayRepository {
  Future<void> send({
    required String toUserId,
    required Map<String, dynamic> envelope,
  });

  Future<RelayBatch> pending({int limit = 100});

  Future<void> ack(List<String> envelopeIds);

  Future<void> sendReceipt({
    required String toUserId,
    required String envelopeId,
    required String chatId,
    required ReceiptType type,
  });

  Future<List<RelayReceipt>> pendingReceipts({int limit = 50});

  Future<void> ackReceipts(List<String> receiptIds);

  Future<void> setTyping({required String toUserId, required bool typing});

  Future<bool> typingStatus(String peerUserId);
}
