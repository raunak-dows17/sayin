// Factories stay beside the serialization members they mirror.
// ignore_for_file: sort_constructors_first

import 'package:raw_lib/raw_lib.dart';

/// Locally remembered identity fingerprint for a contact.
class PeerTrust {
  const PeerTrust({
    required this.peerUserId,
    required this.fingerprint,
    required this.safetyNumber,
    this.verifiedAt,
  });

  final String peerUserId;
  final String fingerprint;
  final String safetyNumber;
  final DateTime? verifiedAt;

  bool get verified => verifiedAt != null;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'peerUserId': peerUserId,
    'fingerprint': fingerprint,
    'safetyNumber': safetyNumber,
    'verifiedAt': verifiedAt?.toUtc().toIso8601String(),
  };

  factory PeerTrust.fromJson(Object? json) {
    final data = asJson(json)!;
    return PeerTrust(
      peerUserId: data['peerUserId'] as String,
      fingerprint: data['fingerprint'] as String,
      safetyNumber: data['safetyNumber'] as String,
      verifiedAt: DateTime.tryParse(data['verifiedAt']?.toString() ?? '')
          ?.toUtc(),
    );
  }
}

/// Stores the fingerprint and safety number the user has seen for a contact.
abstract interface class PeerTrustRepository {
  Future<PeerTrust?> get(String peerUserId);

  Future<void> save(PeerTrust trust);
}
