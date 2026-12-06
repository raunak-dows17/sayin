/// A health snapshot from the backend.
class SystemPing {
  const SystemPing({required this.service, required this.checkedAt});

  final String service;
  final DateTime checkedAt;
}

/// Domain port for the system health check.
abstract interface class SystemRepository {
  Future<SystemPing> ping();
}
