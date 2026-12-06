import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/config/app_config.dart';
import 'package:sayin/features/health/domain/system_repository.dart';

/// Rawly-backed implementation of [SystemRepository].
class RawlySystemRepository implements SystemRepository {
  RawlySystemRepository({
    RawLibClient? client,
    this.timeout = const Duration(seconds: 8),
  }) : _client = client ?? RawLibClient(baseUrl: AppConfig.apiBaseUrl);

  final RawLibClient _client;
  final Duration timeout;

  @override
  Future<SystemPing> ping() async {
    final result = await _client.rawly
        .callTarget('System:ping')
        .timeout(timeout);
    final data = asJson(result.unwrap());
    if (data == null) {
      throw const RawLibException(
        code: 'BAD_RESPONSE',
        message: 'System:ping returned no data',
      );
    }
    final service = data['service']?.toString() ?? 'sayin-server';
    final now =
        DateTime.tryParse(data['now']?.toString() ?? '') ?? DateTime.now();
    return SystemPing(service: service, checkedAt: now.toUtc());
  }
}
