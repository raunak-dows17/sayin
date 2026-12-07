import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/chat/domain/device_directory.dart';

/// Derives a human-comparable safety number from both sides' device keys.
class SafetyNumberService {
  String fingerprintFor(List<PublicDevice> devices) {
    final fingerprints =
        devices
            .map((device) => device.keyFingerprint)
            .where((value) => value.isNotEmpty)
            .toList()
          ..sort();
    if (fingerprints.isEmpty) {
      throw const RawLibException(
        code: 'NOT_FOUND',
        message: 'No device keys are available',
      );
    }
    return fingerprints.join(',');
  }

  Future<String> compute({
    required String selfUserId,
    required String selfFingerprint,
    required String peerUserId,
    required List<PublicDevice> peerDevices,
  }) async {
    final users = <String>[selfUserId, peerUserId]..sort();
    final fingerprints = <String>[
      selfFingerprint,
      ...peerDevices.map((device) => device.keyFingerprint),
    ]..sort();
    final digest = await Sha256().hash(
      utf8.encode(
        'sayin-safety-v1|${users.join('|')}|${fingerprints.join('|')}',
      ),
    );
    final hex = digest.bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final digits = (BigInt.parse(hex, radix: 16) % BigInt.parse('1${'0' * 60}'))
        .toString()
        .padLeft(60, '0');
    return <String>[
      for (var index = 0; index < digits.length; index += 5)
        digits.substring(index, index + 5),
    ].join(' ');
  }
}
