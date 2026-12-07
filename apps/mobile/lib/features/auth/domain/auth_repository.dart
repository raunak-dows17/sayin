import 'package:sayin/core/security/identity_service.dart';

/// A signed-in account as the UI needs it.
class Account {
  const Account({
    required this.id,
    required this.email,
    required this.username,
    this.displayName,
    this.avatarMediaId,
  });

  final String id;
  final String email;
  final String username;
  final String? displayName;
  final String? avatarMediaId;

  String get label {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    return username.trim().isNotEmpty ? username : 'You';
  }
}

/// Domain port for authentication and device registration.
abstract interface class AuthRepository {
  String? get accessToken;

  Future<Account?> restore();

  Future<Account> login({required String identifier, required String password});

  Future<Account> register({
    required String email,
    required String username,
    required String password,
    required DeviceIdentity identity,
    required DeviceKeyBackup backup,
    String? displayName,
  });

  Future<void> logout();

  Future<DeviceKeyBackup?> fetchKeyBackup();

  Future<void> registerDevice(DeviceIdentity identity);
}
