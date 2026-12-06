import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/health/domain/system_repository.dart';

/// Reactive state for the foundation screen.
class HomeStore extends RawStore {
  HomeStore(this._repository);

  final SystemRepository _repository;

  final RawValue<Duration?> latency = RawValue<Duration?>(
    null,
    debugName: 'systemLatency',
  );

  late final RawCommand<SystemPing> check = RawCommand<SystemPing>(
    debugName: 'systemPing',
  );

  /// Runs the backend health check. Errors are captured in the command state.
  Future<void> checkBackend() async {
    final started = DateTime.now();
    await check.runWith((_) async {
      try {
        return await _repository.ping();
      } finally {
        latency.value = DateTime.now().difference(started);
      }
    });
  }

  @override
  void onInit() {
    own(latency);
    own(check);
  }
}
