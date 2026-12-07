import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/rawly/rawly_gateway.dart';

import 'package:sayin/features/chat/domain/device_directory.dart';

/// Rawly-backed public device lookup for accepted contacts.
class RawDeviceDirectory implements DeviceDirectory {
  RawDeviceDirectory({required this.rawly});

  final RawlyGateway rawly;

  @override
  Future<List<PublicDevice>> devicesFor(String userId) async {
    final result = await rawly.callTarget(
      'Device:public',
      input: <String, dynamic>{'userId': userId},
    );
    final data = result.unwrap();
    if (data is! List) return const <PublicDevice>[];
    return <PublicDevice>[
      for (final item in data)
        if (asJson(item) case final json?)
          PublicDevice(
            deviceId: json['deviceId']?.toString() ?? '',
            signingPublicKey: json['signingPublicKey']?.toString() ?? '',
            agreementPublicKey: json['agreementPublicKey']?.toString() ?? '',
            keyFingerprint: json['keyFingerprint']?.toString() ?? '',
          ),
    ];
  }
}
